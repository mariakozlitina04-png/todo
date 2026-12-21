import Flutter
import UIKit
import UserNotifications
import AVFoundation
import AudioToolbox

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var settingsChannel: FlutterMethodChannel?
  private var previewPlayer: AVAudioPlayer?
  private let defaults = UserDefaults.standard
  private let iconPreferenceKey = "letsdo.confirmedIcon"
  private let builtInSounds: [[String: String]] = [
    ["id": "system", "name": "Системный"],
    ["id": "letsdo_drop.wav", "name": "Капля"],
    ["id": "letsdo_bell.wav", "name": "Стеклянный звон"],
    ["id": "letsdo_timer.wav", "name": "Таймер"]
  ]

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    UNUserNotificationCenter.current().delegate = self
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let channel = FlutterMethodChannel(
      name: "letsdo/settings",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    settingsChannel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(FlutterError(code: "UNAVAILABLE", message: "Настройки недоступны.", details: nil))
        return
      }
      self.handleSettings(call, result: result)
    }
  }

  private func soundDirectory() throws -> URL {
    let library = try FileManager.default.url(for: .libraryDirectory, in: .userDomainMask,
      appropriateFor: nil, create: true)
    let folder = library.appendingPathComponent("Sounds", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
  }

  private func soundURL(_ id: String) -> URL? {
    guard !id.isEmpty, id == URL(fileURLWithPath: id).lastPathComponent,
      id != ".", id != "..", id != "system" else { return nil }
    if builtInSounds.contains(where: { $0["id"] == id }) {
      return Bundle.main.url(forResource: id, withExtension: nil)
    }
    guard id.hasPrefix("user_"), id.hasSuffix(".wav"),
      let folder = try? soundDirectory() else { return nil }
    let url = folder.appendingPathComponent(id)
    return FileManager.default.fileExists(atPath: url.path) ? url : nil
  }

  private func sounds() -> [[String: String]] {
    let imported = defaults.dictionary(forKey: "letsdo.importedSounds") as? [String: String] ?? [:]
    return builtInSounds + imported.sorted { $0.value < $1.value }.compactMap { item in
      guard soundURL(item.key) != nil else { return nil }
      return ["id": item.key, "name": item.value]
    }
  }

  private func selection(_ key: String, fallback: String) -> String {
    let value = defaults.string(forKey: "letsdo." + key) ?? fallback
    return value == "system" || soundURL(value) != nil ? value : fallback
  }

  private func confirmedIcon() -> String {
    // UIKit can report a stale/nil icon name after a successful change.
    // Keep the last successfully confirmed choice; for existing installs with
    // no saved choice, read the current icon from UIKit.
    if let saved = defaults.string(forKey: iconPreferenceKey),
      ["default", "AppIconButterflyLight", "AppIconButterflyDark"].contains(saved) {
      return saved
    }
    let current = UIApplication.shared.alternateIconName ?? "default"
    return ["default", "AppIconButterflyLight", "AppIconButterflyDark"].contains(current)
      ? current : "default"
  }

  private func settings() -> [String: Any] {
    [
      "task": selection("task", fallback: "letsdo_drop.wav"),
      "timer": selection("timer", fallback: "letsdo_timer.wav"),
      "sounds": sounds(),
      "icon": confirmedIcon(),
      "supportsIcons": UIApplication.shared.supportsAlternateIcons,
      "version": Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.4.1"
    ]
  }

  private func invalid(_ message: String) -> NSError {
    NSError(domain: "LetsDO", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
  }

  // Convert imported files to short linear PCM WAV, supported by iOS local notifications.
  private func importSound(path: String, name: String) throws -> String {
    let sourceURL = URL(fileURLWithPath: path)
    let size = try sourceURL.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
    guard size > 0 && size <= 20 * 1024 * 1024 else {
      throw invalid("Выбери аудиофайл размером до 20 МБ.")
    }
    let source = try AVAudioFile(forReading: sourceURL)
    let format = source.processingFormat
    let seconds = Double(source.length) / format.sampleRate
    guard seconds.isFinite, seconds > 0, seconds < 30,
      format.channelCount >= 1, format.channelCount <= 2,
      format.sampleRate >= 8000, format.sampleRate <= 48000 else {
      throw invalid("Нужен звуковой файл короче 30 секунд, моно или стерео, 8–48 кГц.")
    }
    let id = "user_" + UUID().uuidString + ".wav"
    let outputURL = try soundDirectory().appendingPathComponent(id)
    do {
      let output = try AVAudioFile(forWriting: outputURL, settings: [
        AVFormatIDKey: kAudioFormatLinearPCM,
        AVSampleRateKey: format.sampleRate,
        AVNumberOfChannelsKey: Int(format.channelCount),
        AVLinearPCMBitDepthKey: 16,
        AVLinearPCMIsFloatKey: false,
        AVLinearPCMIsBigEndianKey: false
      ], commonFormat: format.commonFormat, interleaved: format.isInterleaved)
      guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4096) else {
        throw invalid("Не удалось прочитать звук.")
      }
      while source.framePosition < source.length {
        try source.read(into: buffer)
        if buffer.frameLength == 0 { break }
        try output.write(from: buffer)
      }
      guard output.length > 0 else { throw invalid("Аудиофайл пуст.") }
    } catch {
      try? FileManager.default.removeItem(at: outputURL)
      throw error
    }
    var imported = defaults.dictionary(forKey: "letsdo.importedSounds") as? [String: String] ?? [:]
    let title = URL(fileURLWithPath: name).deletingPathExtension().lastPathComponent
    imported[id] = title.isEmpty ? "Мой звук" : String(title.prefix(80))
    defaults.set(imported, forKey: "letsdo.importedSounds")
    return id
  }

  private func handleSettings(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    do {
      switch call.method {
      case "get":
        result(settings())
      case "setIcon":
        guard let id = args["id"] as? String,
          ["default", "AppIconButterflyLight", "AppIconButterflyDark"].contains(id),
          UIApplication.shared.supportsAlternateIcons else {
          throw invalid("Смена иконок недоступна на этом устройстве.")
        }
        let name: String? = id == "default" ? nil : id
        UIApplication.shared.setAlternateIconName(name) { error in
          DispatchQueue.main.async {
            if let error = error {
              result(FlutterError(code: "ICON", message: error.localizedDescription, details: nil))
            } else {
              self.defaults.set(id, forKey: self.iconPreferenceKey)
              result(id)
            }
          }
        }
      case "setSound":
        guard let kind = args["kind"] as? String, ["task", "timer"].contains(kind),
          let id = args["id"] as? String, id == "system" || soundURL(id) != nil else {
          throw invalid("Этот звук недоступен.")
        }
        defaults.set(id, forKey: "letsdo." + kind)
        result(settings())
      case "importSound":
        guard let path = args["path"] as? String, let name = args["name"] as? String else {
          throw invalid("Не удалось открыть выбранный файл.")
        }
        result(try importSound(path: path, name: name))
      case "preview":
        guard let id = args["id"] as? String, let url = soundURL(id) else {
          throw invalid("Для системного звука используй тестовое уведомление.")
        }
        previewPlayer?.stop()
        try AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default)
        let player = try AVAudioPlayer(contentsOf: url)
        previewPlayer = player
        guard player.play() else { throw invalid("Не удалось воспроизвести звук.") }
        result(nil)
      case "stopPreview":
        previewPlayer?.stop()
        previewPlayer = nil
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    } catch {
      result(FlutterError(code: "SETTINGS", message: error.localizedDescription, details: nil))
    }
  }
}

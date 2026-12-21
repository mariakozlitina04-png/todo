import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../services/backup_service.dart';

class BackupScreen extends StatefulWidget {
  const BackupScreen({super.key});
  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  bool _busy = false;
  final _service = BackupService.instance;
  List<File> _local = [];

  @override
  void initState() { super.initState(); _reload(); }

  Future<void> _reload() async {
    final files = await _service.localBackups();
    if (mounted) setState(() => _local = files);
  }

  Future<void> _share(BuildContext buttonContext) async {
    setState(() => _busy = true);
    try {
      final bytes = await _service.exportBytes();
      final now = DateTime.now();
      final name = 'todoo_marii_${now.year}-${now.month.toString().padLeft(2, '0')}'
          '-${now.day.toString().padLeft(2, '0')}.json';
      if (!mounted || !buttonContext.mounted) return;
      // iOS 26 can require a non-empty popover anchor even on iPhones.
      // Calculate it after the asynchronous export, in logical screen points.
      final box = buttonContext.findRenderObject();
      final screen = Offset.zero & MediaQuery.sizeOf(buttonContext);
      var origin = const Rect.fromLTWH(0, 0, 1, 1);
      if (box is RenderBox && box.attached && box.hasSize) {
        final rect = (box.localToGlobal(Offset.zero) & box.size).intersect(screen);
        if (rect.isFinite && !rect.isEmpty) origin = rect;
      }
      await Share.shareXFiles([
        XFile.fromData(bytes, mimeType: 'application/json'),
      ], fileNameOverrides: [name],
      text: 'Резервная копия To-doo Марии',
      sharePositionOrigin: origin);
    } catch (e) {
      _message('Не удалось создать копию: $e');
    } finally { if (mounted) setState(() => _busy = false); }
  }

  Future<void> _pickBackup() async {
    setState(() => _busy = true);
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom, allowedExtensions: ['json'],
        withData: true,
      );
      if (result == null || result.files.isEmpty) return;
      final selected = result.files.first;
      final bytes = selected.bytes ??
          (selected.path == null ? null : await File(selected.path!).readAsBytes());
      if (bytes == null) throw const FormatException('Не удалось прочитать файл.');
      await _confirmAndRestore(bytes);
    } catch (e) { _message('Не удалось прочитать копию: $e'); }
    finally { if (mounted) setState(() => _busy = false); }
  }

  Future<void> _confirmAndRestore(Uint8List bytes) async {
    final records = _service.inspect(bytes);
    if (!mounted) return;
    final confirmed = await showDialog<bool>(context: context,
      builder: (context) => AlertDialog(
        title: const Text('Восстановить данные?'),
        content: Text('В копии: ${records['tasks']!.length} задач, '
          '${records['journal_entries']!.length} записей дневника. '
          'Текущая база будет заменена копией. Перед заменой приложение '
          'создаст внутреннюю страховочную копию. Сохрани внешнюю копию '
          'отдельно, если эти данные важны.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false),
            child: const Text('Отмена')),
          FilledButton(onPressed: () => Navigator.pop(context, true),
            child: const Text('Восстановить')),
        ],
      ));
    if (confirmed != true) return;
    await _service.restore(bytes);
    await _reload();
    _message('Данные восстановлены. Открой разделы заново для обновления.');
  }

  Future<void> _restoreLocal(File file) async {
    setState(() => _busy = true);
    try { await _confirmAndRestore(await file.readAsBytes()); }
    catch (e) { _message('Восстановление не удалось: $e'); }
    finally { if (mounted) setState(() => _busy = false); }
  }

  void _message(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Резервные копии')),
    body: ListView(padding: const EdgeInsets.all(20), children: [
      const Text('Сохранение данных',
        style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
      const SizedBox(height: 8),
      const Text('Экспорт содержит задачи, дневник, оценки, ориентиры и '
        'время таймеров. Сохрани файл вне телефона — например на '
        'компьютере или в облачном хранилище.'),
      const SizedBox(height: 22),
      Builder(builder: (buttonContext) => FilledButton.icon(
        onPressed: _busy ? null : () => _share(buttonContext),
        icon: const Icon(Icons.ios_share),
        label: const Text('Создать и сохранить копию'))),
      const SizedBox(height: 12),
      OutlinedButton.icon(
        onPressed: _busy ? null : _pickBackup,
        icon: const Icon(Icons.restore),
        label: const Text('Восстановить из файла')),
      const SizedBox(height: 28),
      const Text('Страховочные копии перед восстановлением',
        style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
      const SizedBox(height: 8),
      Text(_local.isEmpty ? 'Пока нет внутренних копий.' :
          'Приложение создаёт их автоматически перед импортом.',
        style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
      for (final file in _local) ListTile(
        leading: const Icon(Icons.history),
        title: Text(file.path.split(Platform.pathSeparator).last),
        subtitle: const Text('Вернуть это состояние'),
        onTap: _busy ? null : () => _restoreLocal(file)),
      const SizedBox(height: 20),
      const Text('Удаление приложения может уничтожить внутренние копии. '
          'Для надёжного хранения используй экспорт во внешний файл.',
        style: TextStyle(fontSize: 12)),
    ]),
  );
}

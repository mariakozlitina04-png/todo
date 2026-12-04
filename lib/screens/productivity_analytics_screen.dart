import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../data/productivity_repository.dart';
import '../models/productivity.dart';

class ProductivityAnalyticsScreen extends StatefulWidget {
  const ProductivityAnalyticsScreen({super.key});

  @override
  State<ProductivityAnalyticsScreen> createState() => _ProductivityAnalyticsScreenState();
}

class _ProductivityAnalyticsScreenState extends State<ProductivityAnalyticsScreen> {
  final _repo = ProductivityRepository.instance;
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month, 1);
  int _tab = 0;
  int _range = 6;
  int? _selectedIndex;
  MonthQuality? _quality;
  List<MonthQuality> _trend = [];
  Map<String, int> _time = {};
  int _loggedDays = 0;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final results = await Future.wait<Object>([
      _repo.readMonthQuality(_month),
      _repo.readTrend(_month, _range),
      _repo.readMonthTime(_month),
      _repo.readMonthLoggedDays(_month),
    ]);
    if (!mounted) return;
    setState(() {
      _quality = results[0] as MonthQuality;
      _trend = results[1] as List<MonthQuality>;
      _time = results[2] as Map<String, int>;
      _loggedDays = results[3] as int;
      _loading = false;
      _selectedIndex = null;
    });
  }

  Future<void> _shiftMonth(int difference) async {
    final next = DateTime(_month.year, _month.month + difference, 1);
    final now = DateTime.now();
    if (next.isAfter(DateTime(now.year, now.month, 1))) return;
    setState(() {
      _month = next;
      _loading = true;
    });
    await _load();
  }

  Future<void> _changeRange(int range) async {
    setState(() {
      _range = range;
      _loading = true;
    });
    await _load();
  }

  int get _elapsedDays {
    final now = DateTime.now();
    final lastDay = DateTime(_month.year, _month.month + 1, 0).day;
    final current = DateTime(now.year, now.month, 1);
    if (_month.isAfter(current)) return 0;
    if (_month.year == current.year && _month.month == current.month) {
      return now.day;
    }
    return lastDay;
  }

  Widget _monthSwitcher() => Row(children: [
    IconButton(onPressed: () => _shiftMonth(-1),
      icon: const Icon(Icons.chevron_left)),
    Expanded(child: Center(child: Text('${monthNamesRu[_month.month - 1]} ${_month.year}',
      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18)))),
    IconButton(
      onPressed: DateTime(_month.year, _month.month + 1, 1)
          .isAfter(DateTime(DateTime.now().year, DateTime.now().month, 1))
          ? null : () => _shiftMonth(1),
      icon: const Icon(Icons.chevron_right)),
  ]);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Продуктивность')),
      body: _loading ? const Center(child: CircularProgressIndicator()) :
      ListView(padding: const EdgeInsets.fromLTRB(18, 8, 18, 32), children: [
        _monthSwitcher(),
        const SizedBox(height: 12),
        SegmentedButton<int>(
          segments: const [
            ButtonSegment(value: 0, label: Text('Распределение времени')),
            ButtonSegment(value: 1, label: Text('Качество жизни')),
          ],
          showSelectedIcon: false,
          selected: {_tab},
          onSelectionChanged: (value) => setState(() => _tab = value.first),
        ),
        const SizedBox(height: 22),
        if (_tab == 0) _timeReport() else _qualityReport(),
      ]),
    );
  }

  Widget _timeReport() {
    final scheme = Theme.of(context).colorScheme;
    final categories = <_TimeSection>[
      for (final sphere in LifeSphere.values)
        _TimeSection(sphere.title, sphere.color, _time[sphere.id] ?? 0),
      _TimeSection('Свободный отдых', const Color(0xFF9F90C6), _time[restCategoryId] ?? 0),
      _TimeSection('Простой', const Color(0xFF7D7D83), _time[idleCategoryId] ?? 0),
      _TimeSection('Не учтено', const Color(0xFFD8D8DD), _time['untracked'] ?? 0),
    ];
    final total = categories.fold<int>(0, (s, c) => s + c.minutes);
    final idle = _time[idleCategoryId] ?? 0;
    final untracked = _time['untracked'] ?? 0;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('Куда ушло время', style: TextStyle(
        fontSize: 18, fontWeight: FontWeight.bold)),
      const SizedBox(height: 5),
      Text('Распределение 24 часов за каждый прошедший день месяца.',
        style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12)),
      const SizedBox(height: 18),
      Center(child: SizedBox(width: 215, height: 215,
        child: CustomPaint(
          painter: _TimeDonutPainter(categories),
          child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('${_elapsedDays * 24} ч', style: const TextStyle(
              fontWeight: FontWeight.bold, fontSize: 25)),
            Text('за $_elapsedDays дн.', style: TextStyle(
              color: scheme.onSurfaceVariant, fontSize: 12)),
          ])),
        ),
      )),
      const SizedBox(height: 14),
      for (final item in categories)
        if (item.minutes > 0) Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(children: [
            Container(width: 11, height: 11, decoration: BoxDecoration(
              color: item.color, borderRadius: BorderRadius.circular(3),
              border: item.label == 'Не учтено'
                ? Border.all(color: scheme.outlineVariant) : null)),
            const SizedBox(width: 10),
            Expanded(child: Text(item.label,
              style: const TextStyle(fontSize: 14))),
            Text('${total == 0 ? 0 : (item.minutes / total * 100).round()}%',
              style: TextStyle(color: scheme.onSurfaceVariant)),
            const SizedBox(width: 12),
            SizedBox(width: 100, child: Text(readableDuration(item.minutes),
              textAlign: TextAlign.end,
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13))),
          ]),
        ),
      const SizedBox(height: 15),
      Text('Дневник затронут: $_loggedDays из $_elapsedDays дней',
        style: const TextStyle(fontWeight: FontWeight.w600)),
      const SizedBox(height: 6),
      Text('Простой: ${readableDuration(idle)} · Не учтено: ${readableDuration(untracked)}',
        style: TextStyle(color: scheme.onSurfaceVariant)),
      const SizedBox(height: 12),
      Text('«Не учтено» — не то же самое, что простой. '
           'Незаполненные дни также остаются неучтёнными.',
        style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
    ]);
  }

  Widget _qualityReport() {
    final q = _quality!;
    final scheme = Theme.of(context).colorScheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('Удовлетворённость жизнью', style: TextStyle(
        fontSize: 18, fontWeight: FontWeight.bold)),
      const SizedBox(height: 8),
      Center(child: SizedBox(width: 185, height: 185,
        child: CustomPaint(
          painter: _QualityRingPainter(q.percent, scheme.primary, scheme.surfaceContainerHighest),
          child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(q.percent == null ? '—' : '${q.percent!.round()}%',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 32)),
            const Text('качество жизни', style: TextStyle(fontSize: 12)),
          ])),
        ),
      )),
      const SizedBox(height: 8),
      Center(child: Text('Оценено ${q.ratedDays} из $_elapsedDays дней · '
          '${q.ratedMarks} оценок сфер',
          style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant))),
      const SizedBox(height: 24),
      const Text('Средняя оценка сфер', style: TextStyle(
        fontSize: 16, fontWeight: FontWeight.bold)),
      const SizedBox(height: 12),
      for (final sphere in LifeSphere.values) _sphereBar(sphere, q.averageFor(sphere.id)),
      const SizedBox(height: 26),
      Row(children: [
        const Expanded(child: Text('Изменения по месяцам', style: TextStyle(
          fontWeight: FontWeight.bold, fontSize: 16))),
        SegmentedButton<int>(
          showSelectedIcon: false,
          style: const ButtonStyle(visualDensity: VisualDensity.compact),
          segments: const [
            ButtonSegment(value: 6, label: Text('6 мес.')),
            ButtonSegment(value: 12, label: Text('12 мес.')),
          ],
          selected: {_range},
          onSelectionChanged: (value) => _changeRange(value.first),
        ),
      ]),
      const SizedBox(height: 12),
      _trendGraph(),
      const SizedBox(height: 9),
      Text('Пропуски означают отсутствие записей, а не 0%. '
          'Показатель каждого месяца — среднее дневных оценок.',
        style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12)),
      const SizedBox(height: 18),
      if (_trend.any((q) => q.percent != null))
        Column(children: [
          for (final item in _trend)
            if (item.percent != null) Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(children: [
                Expanded(child: Text('${monthNamesRu[item.month.month - 1]} ${item.month.year}')),
                Text('${item.percent!.round()}%',
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(width: 12),
                Text('${item.ratedDays} дн.',
                    style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12)),
              ]),
            ),
        ]),
    ]);
  }

  Widget _sphereBar(LifeSphere sphere, double? value) {
    final scheme = Theme.of(context).colorScheme;
    final color = sphere == LifeSphere.mind
        ? const Color(0xFFCAB47F) : sphere.color;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(children: [
        SizedBox(width: 136, child: Text(sphere.title,
            maxLines: 2, style: const TextStyle(fontSize: 12))),
        const SizedBox(width: 7),
        Expanded(child: ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: Stack(children: [
            Container(height: 9, color: scheme.surfaceContainerHighest),
            FractionallySizedBox(widthFactor: value == null ? 0 : value / 6,
              child: Container(height: 9, color: color)),
          ]),
        )),
        const SizedBox(width: 9),
        SizedBox(width: 47, child: Text(value == null ? '—' : '${value.toStringAsFixed(1)}/6',
          style: const TextStyle(fontSize: 12), textAlign: TextAlign.end)),
      ]),
    );
  }

  Widget _trendGraph() {
    final scheme = Theme.of(context).colorScheme;
    if (_trend.every((q) => q.percent == null)) {
      return Container(
        height: 175, alignment: Alignment.center,
        decoration: BoxDecoration(border: Border.all(color: scheme.outlineVariant),
            borderRadius: BorderRadius.circular(12)),
        child: const Text('Пока нет оценок за выбранные месяцы.'),
      );
    }
    final selected = _selectedIndex == null ? null : _trend[_selectedIndex!];
    final selectedScore = selected?.percent == null
        ? 'нет данных' : '${selected!.percent!.round()}%';
    return Column(children: [
      LayoutBuilder(builder: (context, constraints) => GestureDetector(
        onTapDown: (details) {
          // Plot extends from x=39 to its width minus 14.
          final available = math.max(1.0, constraints.maxWidth - 39 - 14);
          final i = ((details.localPosition.dx - 39) / available * (_trend.length - 1))
              .round().clamp(0, _trend.length - 1).toInt();
          setState(() => _selectedIndex = i);
        },
        child: SizedBox(height: 210, width: double.infinity,
          child: CustomPaint(painter: _MonthLinePainter(
            _trend, scheme.primary, scheme.outlineVariant, scheme.onSurfaceVariant,
            selectedIndex: _selectedIndex))),
      )),
      if (selected != null)
        Padding(padding: const EdgeInsets.only(top: 6),
          child: Text('${monthNamesRu[selected.month.month - 1]} ${selected.month.year}: '
            '$selectedScore · ${selected.ratedDays} дн.',
            style: const TextStyle(fontSize: 13))),
    ]);
  }
}

class _TimeSection {
  const _TimeSection(this.label, this.color, this.minutes);
  final String label;
  final Color color;
  final int minutes;
}

class _TimeDonutPainter extends CustomPainter {
  const _TimeDonutPainter(this.categories);
  final List<_TimeSection> categories;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = math.min(size.width, size.height) / 2 - 20;
    final rect = Rect.fromCircle(center: c, radius: r);
    final total = categories.fold<int>(0, (s, item) => s + item.minutes);
    if (total == 0) return;
    var start = -math.pi / 2;
    final paint = Paint()..style = PaintingStyle.stroke..strokeWidth = 28;
    for (final item in categories) {
      if (item.minutes <= 0) continue;
      final sweep = item.minutes / total * math.pi * 2;
      paint.color = item.color;
      canvas.drawArc(rect, start, sweep, false, paint);
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _TimeDonutPainter old) => old.categories != categories;
}

class _QualityRingPainter extends CustomPainter {
  const _QualityRingPainter(this.percent, this.color, this.background);
  final double? percent;
  final Color color;
  final Color background;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final rect = Rect.fromCircle(center: center, radius: size.width / 2 - 16);
    final brush = Paint()..style = PaintingStyle.stroke
        ..strokeWidth = 16..strokeCap = StrokeCap.round;
    brush.color = background;
    canvas.drawArc(rect, -math.pi / 2, math.pi * 2, false, brush);
    if (percent == null) return;
    brush.color = color;
    canvas.drawArc(rect, -math.pi / 2,
        math.pi * 2 * (percent! / 100).clamp(0.0, 1.0), false, brush);
  }

  @override
  bool shouldRepaint(covariant _QualityRingPainter old) =>
      old.percent != percent || old.color != color || old.background != background;
}

class _MonthLinePainter extends CustomPainter {
  const _MonthLinePainter(this.months, this.lineColor, this.gridColor,
      this.labelColor, {this.selectedIndex});
  final List<MonthQuality> months;
  final Color lineColor;
  final Color gridColor;
  final Color labelColor;
  final int? selectedIndex;

  void _text(Canvas canvas, String text, Offset at,
      {double size = 10, TextAlign alignment = TextAlign.center}) {
    final p = TextPainter(
      text: TextSpan(text: text, style: TextStyle(color: labelColor, fontSize: size)),
      textDirection: TextDirection.ltr,
      textAlign: alignment,
    )..layout();
    p.paint(canvas, Offset(at.dx - p.width / 2, at.dy));
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (months.isEmpty) return;
    const left = 39.0;
    const right = 14.0;
    const top = 14.0;
    final bottom = size.height - 27;
    final width = size.width - left - right;
    final height = bottom - top;
    final grid = Paint()..color = gridColor..strokeWidth = 0.7;
    for (final tick in [0, 25, 50, 75, 100]) {
      final y = bottom - tick / 100 * height;
      canvas.drawLine(Offset(left, y), Offset(size.width - right, y), grid);
      _text(canvas, '$tick%', Offset(17, y - 6), size: 10);
    }
    double x(int index) => left + width * index / math.max(1, months.length - 1);
    double y(double value) => bottom - value / 100 * height;
    final path = Path();
    var previousExists = false;
    final dot = Paint()..color = lineColor;
    for (var i = 0; i < months.length; i++) {
      final item = months[i];
      final percent = item.percent;
      if (percent == null) {
        previousExists = false;
      } else {
        if (previousExists) {
          path.lineTo(x(i), y(percent));
        } else {
          path.moveTo(x(i), y(percent));
        }
        previousExists = true;
        canvas.drawCircle(Offset(x(i), y(percent)),
          selectedIndex == i ? 5.5 : 3.5, dot);
      }
      if (months.length <= 6 || i % 2 == 0 || i == months.length - 1) {
        _text(canvas, shortMonthNamesRu[item.month.month - 1],
            Offset(x(i), bottom + 7));
      }
    }
    canvas.drawPath(path, Paint()..color = lineColor
      ..style = PaintingStyle.stroke..strokeWidth = 2.5
      ..strokeJoin = StrokeJoin.round);
    if (selectedIndex != null && months[selectedIndex!].percent != null) {
      final px = x(selectedIndex!);
      final py = y(months[selectedIndex!].percent!);
      canvas.drawCircle(Offset(px, py), 7,
        Paint()..color = lineColor.withValues(alpha: 0.25));
    }
  }

  @override
  bool shouldRepaint(covariant _MonthLinePainter old) =>
    old.months != months || old.selectedIndex != selectedIndex ||
    old.lineColor != lineColor || old.gridColor != gridColor;
}

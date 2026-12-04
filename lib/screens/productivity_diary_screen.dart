import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../data/productivity_repository.dart';
import '../models/productivity.dart';

class ProductivityDiaryScreen extends StatefulWidget {
  const ProductivityDiaryScreen({super.key});

  @override
  State<ProductivityDiaryScreen> createState() => _ProductivityDiaryScreenState();
}

class _ProductivityDiaryScreenState extends State<ProductivityDiaryScreen> {
  final _repo = ProductivityRepository.instance;
  DateTime _date = DateTime.now();
  Map<String, DailySphereEntry> _entries = {};
  JournalPreferences _prefs = JournalPreferences.defaults();
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final entries = await _repo.readDay(_date);
    final prefs = await _repo.getPreferences(_date);
    if (!mounted) return;
    setState(() {
      _entries = entries;
      _prefs = prefs;
      _loading = false;
    });
  }

  DailySphereEntry _entry(String id) =>
      _entries[id] ?? DailySphereEntry(categoryId: id);

  int _loggedMinutes(Map<String, DailySphereEntry> values) =>
      values.entries
          .where((entry) => LifeSphere.byId(entry.key) != null ||
              entry.key == restCategoryId || entry.key == idleCategoryId)
          .fold<int>(0, (sum, entry) => sum + entry.value.minutes);

  DailySphereEntry _calculateHome(Map<String, DailySphereEntry> data) {
    var total = 0;
    final scores = <int>[];
    for (final key in homeSubcategories.keys) {
      final value = data[key];
      if (value == null) continue;
      total += value.minutes;
      if (value.rating != null) scores.add(value.rating!);
    }
    final existingChildren = homeSubcategories.keys.fold<int>(0,
        (sum, id) => sum + (_entries[id]?.minutes ?? 0));
    final otherHomeMinutes = (_entries[LifeSphere.home.id]?.minutes ?? 0) -
        existingChildren;
    return DailySphereEntry(
      categoryId: LifeSphere.home.id,
      rating: scores.isEmpty ? null :
          (scores.reduce((a, b) => a + b) / scores.length).round(),
      minutes: total + (otherHomeMinutes > 0 ? otherHomeMinutes : 0),
    );
  }

  Future<void> _saveEntry(String id, DailySphereEntry updated) async {
    final proposed = Map<String, DailySphereEntry>.from(_entries);
    proposed[id] = updated;
    if (homeSubcategories.containsKey(id)) {
      proposed[LifeSphere.home.id] = _calculateHome(proposed);
    }
    if (_loggedMinutes(proposed) > 1440) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('За сутки нельзя учесть более 24 часов. Проверь время других сфер.'),
      ));
      return;
    }
    setState(() => _entries = proposed);
    await _repo.putDayEntry(_date, updated);
    final refreshed = await _repo.readDay(_date);
    if (mounted) setState(() => _entries = refreshed);
  }

  Future<void> _changeDay(int offset) async {
    final newDate = DateTime(_date.year, _date.month, _date.day + offset);
    final today = DateTime.now();
    if (newDate.isAfter(DateTime(today.year, today.month, today.day))) return;
    setState(() {
      _date = newDate;
      _loading = true;
    });
    await _load();
  }

  Future<int?> _chooseMinutes(String title, int initial) async {
    var selected = Duration(minutes: initial.clamp(0, 1439).toInt());
    return showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
            const SizedBox(height: 14),
            SizedBox(
              height: 190,
              child: CupertinoTimerPicker(
                mode: CupertinoTimerPickerMode.hm,
                minuteInterval: 1,
                initialTimerDuration: selected,
                onTimerDurationChanged: (value) => selected = value,
              ),
            ),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: OutlinedButton(
                onPressed: () => Navigator.pop(context), child: const Text('Отмена'))),
              const SizedBox(width: 12),
              Expanded(child: FilledButton(
                onPressed: () => Navigator.pop(context, selected.inMinutes),
                child: const Text('Сохранить'))),
            ]),
          ]),
        ),
      ),
    );
  }

  Future<void> _editDuration(String id, String label) async {
    final value = await _chooseMinutes(label, _entry(id).minutes);
    if (!mounted || value == null) return;
    await _saveEntry(id, _entry(id).copyWith(minutes: value));
  }

  Future<void> _editGoal(String field, String label, int current) async {
    final value = await _chooseMinutes(label, current);
    if (!mounted || value == null) return;
    if (field == 'sleepMin' && value > _prefs.sleepGoal) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Минимум сна не может быть выше желаемой цели.'),
      ));
      return;
    }
    if (field == 'sleepGoal' && value < _prefs.sleepMin) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Цель сна не может быть ниже минимума.'),
      ));
      return;
    }
    final updated = switch (field) {
      'workGoal' => _prefs.copyWith(workGoal: value),
      'sleepMin' => _prefs.copyWith(sleepMin: value),
      'sleepGoal' => _prefs.copyWith(sleepGoal: value),
      'learningGoal' => _prefs.copyWith(learningGoal: value),
      'restGoal' => _prefs.copyWith(restGoal: value),
      _ => _prefs,
    };
    setState(() => _prefs = updated);
    await _repo.savePreferences(_date, updated);
  }

  Future<void> _onReorder(int oldIndex, int newIndex) async {
    final ordered = [..._prefs.order];
    final all = [...ordered.take(_prefs.focusCount), dividerId,
      ...ordered.skip(_prefs.focusCount)];
    if (newIndex > oldIndex) newIndex -= 1;
    final moving = all.removeAt(oldIndex);
    all.insert(newIndex.clamp(0, all.length).toInt(), moving);
    final newFocus = all.indexOf(dividerId);
    final newOrder = all.where((s) => s != dividerId).toList();
    final updated = _prefs.copyWith(order: newOrder, focusCount: newFocus);
    setState(() => _prefs = updated);
    await _repo.savePreferences(_date, updated);
  }

  Widget _homeRow(int index) {
    final sphere = LifeSphere.home;
    final home = _entry(sphere.id);
    final scheme = Theme.of(context).colorScheme;
    return Material(key: ValueKey(sphere.id), color: scheme.surface,
      child: ReorderableDelayedDragStartListener(
        index: index,
        child: ExpansionTile(
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(left: 14, bottom: 8),
          leading: Container(width: 7, height: 28,
            decoration: BoxDecoration(color: sphere.color,
              borderRadius: BorderRadius.circular(4))),
          title: Text(sphere.title,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
          subtitle: Row(children: [
            _staticStars(home.rating, sphere.color),
            const Spacer(),
            Text(readableDuration(home.minutes),
              style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
            const SizedBox(width: 4),
            Icon(Icons.drag_indicator, color: scheme.outline, size: 15),
          ]),
          children: [
            for (final child in homeSubcategories.entries)
              _homeSubcategoryRow(child.key, child.value),
          ],
        ),
      ),
    );
  }

  Widget _staticStars(int? value, Color color) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      for (var n = 1; n <= 6; n++)
        Icon(n <= (value ?? 0) ? Icons.star_rounded : Icons.star_border_rounded,
          color: color, size: 17),
    ]);
  }

  Widget _homeSubcategoryRow(String id, String label) {
    final value = _entry(id);
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(label, style: const TextStyle(fontSize: 13))),
          TextButton(
            onPressed: () => _editDuration(id, 'Время: $label'),
            child: Text(value.minutes == 0 ? '+ время' : readableDuration(value.minutes),
              style: const TextStyle(fontSize: 12))),
        ]),
        _StarRating(value: value.rating, color: LifeSphere.home.color,
          onChanged: (v) => _saveEntry(id, _entry(id).copyWith(rating: v)),
          onClear: () => _saveEntry(id, _entry(id).copyWith(clearRating: true))),
        Divider(height: 1, color: scheme.outlineVariant),
      ]),
    );
  }

  Widget _sphereRow(String id, int index) {
    final sphere = LifeSphere.byId(id)!;
    final value = _entry(id);
    final scheme = Theme.of(context).colorScheme;
    return Material(
      key: ValueKey(id), color: scheme.surface,
      child: ReorderableDelayedDragStartListener(
        index: index,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(width: 7, height: 28,
                decoration: BoxDecoration(color: sphere.color,
                  borderRadius: BorderRadius.circular(4),
                  border: sphere == LifeSphere.mind
                      ? Border.all(color: scheme.outlineVariant) : null)),
              const SizedBox(width: 10),
              Expanded(child: Text(sphere.title,
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600))),
              TextButton(
                onPressed: () => _editDuration(id, 'Время: ${sphere.title}'),
                style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                child: Text(value.minutes == 0 ? '+ время' : readableDuration(value.minutes),
                    style: const TextStyle(fontSize: 12)),
              ),
              Icon(Icons.drag_indicator, color: scheme.outline, size: 19),
            ]),
            Padding(
              padding: const EdgeInsets.only(left: 14, top: 2),
              child: _StarRating(
                value: value.rating,
                color: sphere.color == const Color(0xFFF4E9D1)
                    ? const Color(0xFFBFA36C) : sphere.color,
                onChanged: (rating) => _saveEntry(id,
                    _entry(id).copyWith(rating: rating)),
                onClear: () => _saveEntry(id,
                    _entry(id).copyWith(clearRating: true)),
              ),
            ),
            const SizedBox(height: 3),
            Divider(height: 1, color: scheme.outlineVariant.withValues(alpha: 0.45)),
          ]),
        ),
      ),
    );
  }

  Widget _dividerRow(int index) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      key: const ValueKey(dividerId), color: scheme.surface,
      child: ReorderableDelayedDragStartListener(
        index: index,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Row(children: [
            Expanded(child: Divider(thickness: 1.5, color: scheme.outline)),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Icon(Icons.drag_handle, size: 20, color: scheme.outline)),
            Expanded(child: Divider(thickness: 1.5, color: scheme.outline)),
          ]),
        ),
      ),
    );
  }

  Widget _timeOnlyRow(String id, String label, Color color) {
    final scheme = Theme.of(context).colorScheme;
    final value = _entry(id);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(children: [
        Container(width: 8, height: 24, decoration: BoxDecoration(
            color: color, borderRadius: BorderRadius.circular(4))),
        const SizedBox(width: 12),
        Expanded(child: Text(label)),
        TextButton(onPressed: () => _editDuration(id, label),
          child: Text(value.minutes == 0 ? '+ время' : readableDuration(value.minutes))),
        Icon(Icons.timer_outlined, size: 17, color: scheme.outline),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final all = [..._prefs.order.take(_prefs.focusCount), dividerId,
      ..._prefs.order.skip(_prefs.focusCount)];
    final loggedMinutes = _loggedMinutes(_entries);
    final rated = LifeSphere.values.where((s) => _entry(s.id).rating != null).toList();
    final percent = rated.isEmpty ? null : rated
        .fold<int>(0, (sum, s) => sum + _entry(s.id).rating!) / (rated.length * 6) * 100;
    final today = DateTime.now();
    final isToday = dayKey(_date) == dayKey(today);

    return Scaffold(
      appBar: AppBar(title: const Text('Дневник продуктивности')),
      body: _loading ? const Center(child: CircularProgressIndicator()) :
      ListView(padding: const EdgeInsets.fromLTRB(18, 8, 18, 32), children: [
        Row(children: [
          IconButton(onPressed: () => _changeDay(-1),
            icon: const Icon(Icons.chevron_left)),
          Expanded(child: Center(child: Text(
            '${_date.day} ${monthNamesRu[_date.month - 1].toLowerCase()} ${_date.year}',
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17)))),
          IconButton(onPressed: isToday ? null : () => _changeDay(1),
            icon: const Icon(Icons.chevron_right)),
        ]),
        const SizedBox(height: 12),
        Text('Повышенный фокус на:',
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
        const SizedBox(height: 3),
        Text('Удерживай и перетаскивай сферы или разделительную линию.',
          style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
        const SizedBox(height: 9),
        ReorderableListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          itemCount: all.length,
          onReorder: _onReorder,
          itemBuilder: (_, index) => all[index] == dividerId
              ? _dividerRow(index)
              : all[index] == LifeSphere.home.id
                  ? _homeRow(index)
                  : _sphereRow(all[index], index),
        ),
        const SizedBox(height: 14),
        Text('Время вне сфер', style: const TextStyle(
          fontWeight: FontWeight.bold, fontSize: 17)),
        const SizedBox(height: 5),
        _timeOnlyRow(restCategoryId, 'Свободный отдых', const Color(0xFF9F90C6)),
        _timeOnlyRow(idleCategoryId, 'Простой: отлынивание от задач',
            const Color(0xFF7D7D83)),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: scheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(14)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Учтено: ${readableDuration(loggedMinutes)} из 24 ч',
                style: const TextStyle(fontWeight: FontWeight.w600)),
            Text('Не учтено: ${readableDuration(1440 - loggedMinutes)}',
                style: TextStyle(color: scheme.onSurfaceVariant)),
            const SizedBox(height: 7),
            Text(percent == null
                ? 'Качество жизни: оценки пока не выставлены'
                : 'Качество жизни: ${percent.round()}% · оценено ${rated.length} из 10',
              style: const TextStyle(fontSize: 13)),
          ]),
        ),
        const SizedBox(height: 12),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: const Text('Мои ориентиры',
            style: TextStyle(fontWeight: FontWeight.bold)),
          subtitle: const Text('Можно изменять. Прошлые дни сохраняют свои настройки.',
            style: TextStyle(fontSize: 12)),
          children: [
            _goalRow('Работа/учёба', 'workGoal', _prefs.workGoal),
            _goalRow('Сон: минимум', 'sleepMin', _prefs.sleepMin),
            _goalRow('Сон: цель', 'sleepGoal', _prefs.sleepGoal),
            _goalRow('Умный досуг', 'learningGoal', _prefs.learningGoal),
            _goalRow('Свободный отдых', 'restGoal', _prefs.restGoal),
          ],
        ),
        const SizedBox(height: 20),
        Text('Оценки субъективные: звёзды не зависят от часов. '
             'Чтобы убрать оценку, нажми крестик после звёзд.',
            style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
      ]),
    );
  }

  Widget _goalRow(String title, String field, int minutes) => ListTile(
    contentPadding: const EdgeInsets.symmetric(horizontal: 4),
    dense: true,
    title: Text(title),
    trailing: Text(readableDuration(minutes)),
    onTap: () => _editGoal(field, title, minutes),
  );
}

class _StarRating extends StatefulWidget {
  const _StarRating({required this.value, required this.color,
    required this.onChanged, required this.onClear});
  final int? value;
  final Color color;
  final ValueChanged<int> onChanged;
  final VoidCallback onClear;

  @override
  State<_StarRating> createState() => _StarRatingState();
}

class _StarRatingState extends State<_StarRating> {
  int? _dragValue;

  int _getStar(double dx) => ((dx / 30).ceil()).clamp(1, 6).toInt();

  @override
  Widget build(BuildContext context) {
    final current = _dragValue ?? widget.value ?? 0;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragStart: (details) {
        _dragValue = widget.value;
      },
      onHorizontalDragUpdate: (details) {
        if (details.delta.dx <= 0) return; // Leftward dragging never erases stars.
        final next = _getStar(details.localPosition.dx);
        if (next > (_dragValue ?? 0)) {
          setState(() => _dragValue = next);
          widget.onChanged(next);
        }
      },
      onHorizontalDragEnd: (_) => setState(() => _dragValue = null),
      onHorizontalDragCancel: () => setState(() => _dragValue = null),
      child: SizedBox(
        width: 210, height: 29,
        child: Row(children: [
          for (var n = 1; n <= 6; n++)
            InkWell(
              onTap: () => widget.onChanged(n),
              child: SizedBox(width: 30, height: 29,
                child: Icon(n <= current ? Icons.star_rounded : Icons.star_border_rounded,
                  size: 27, color: widget.color)),
            ),
          SizedBox(width: 24, height: 29, child: InkWell(
            onTap: widget.onClear,
            child: const Icon(Icons.close, size: 15, color: Colors.grey),
          )),
        ]),
      ),
    );
  }
}

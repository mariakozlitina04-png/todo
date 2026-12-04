import 'package:flutter_test/flutter_test.dart';
import 'package:todoo_marii/models/task.dart';
import 'package:todoo_marii/services/task_timer_service.dart';

void main() {
  test('Duration is calculated from persisted start time', () {
    final begin = DateTime(2026, 12, 1, 8, 0, 0);
    final now = DateTime(2026, 12, 1, 8, 1, 30);
    final state = TaskTimerSnapshot(elapsedSeconds: 70, runningSince: begin);
    expect(state.at(now), 160);
  });

  test('Timer settings survive conversion to and from SQLite map', () {
    final now = DateTime(2026, 12, 1);
    final task = Task(
      id: 'example', title: 'Пробный таймер', scheduledAt: now,
      character: TaskCharacter.green, createdAt: now, updatedAt: now,
      plannedDurationMinutes: 45, sphereId: 'growth',
    );
    final restored = Task.fromMap(task.toMap());
    expect(restored.plannedDurationMinutes, 45);
    expect(restored.sphereId, 'growth');
  });
}

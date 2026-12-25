import 'package:test/test.dart';
import 'package:timelapse_core/timelapse_core.dart';

void main() {
  final start = DateTime.utc(2026, 1, 1, 12);
  final schedule =
      CaptureSchedule(start: start, interval: const Duration(seconds: 2));
  DateTime at(int ms) => start.add(Duration(milliseconds: ms));

  test('counts shot times from the start', () {
    expect(schedule.timeOf(1000), at(2000000));
    expect(schedule.dueIndex(at(-1)), -1);
    expect(schedule.dueIndex(at(3999)), 1);
  });

  test('takes a late shot once and records the skipped ones', () {
    var progress = CaptureProgress().advance(schedule, at(0))!;
    expect((progress.nextIndex, progress.skipped), (1, 0));
    expect(progress.advance(schedule, at(1999)), isNull);
    // Shots 1, 2 and 3 are due; one is taken and two are skipped.
    progress = progress.advance(schedule, at(6500))!;
    expect((progress.nextIndex, progress.skipped, progress.taken), (4, 2, 2));
    expect(schedule.timeOf(progress.nextIndex), at(8000));
  });

  test('round trips and rejects broken data', () {
    final read = CaptureSchedule.fromJson(schedule.toJson());
    expect((read.start, read.interval), (start, schedule.interval));
    final progress = CaptureProgress(nextIndex: 4, skipped: 2);
    expect(CaptureProgress.fromJson(progress.toJson()).toJson(),
        progress.toJson());
    expect(progress.copyWith(skipped: 0).taken, 4);
    expect(() => schedule.timeOf(-1), throwsRangeError);
    expect(
        () => CaptureSchedule.fromJson(
            schedule.toJson()..['start'] = 'yesterday'),
        throwsFormatException);
    expect(() => CaptureProgress.fromJson(progress.toJson()..['skipped'] = 5),
        throwsFormatException);
  });
}

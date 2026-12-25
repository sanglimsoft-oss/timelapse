import 'json.dart';
import 'plan.dart';

/// Shot times counted from the start, so that delays never add up.
class CaptureSchedule {
  /// Creates a schedule whose shot 0 is at [start].
  CaptureSchedule({required DateTime start, required this.interval})
      : start = start.toUtc() {
    checkInterval(interval);
  }

  /// Reads the output of [toJson]. Unknown keys are ignored.
  factory CaptureSchedule.fromJson(Map<String, Object?> json) {
    checkVersion(json);
    return decoding(() => CaptureSchedule(
          start: readTime(json, 'start'),
          interval: Duration(milliseconds: readField<int>(json, 'intervalMs')),
        ));
  }

  /// Time of the first shot, in UTC.
  final DateTime start;

  /// Time between two shots.
  final Duration interval;

  /// When shot [index] is due.
  DateTime timeOf(int index) {
    RangeError.checkNotNegative(index, 'index');
    return start.add(interval * index);
  }

  /// Latest shot that is due at [now], or -1 before the start.
  int dueIndex(DateTime now) {
    final elapsed = now.difference(start);
    if (elapsed.isNegative) return -1;
    return elapsed.inMicroseconds ~/ interval.inMicroseconds;
  }

  /// Returns a copy with the given fields replaced.
  CaptureSchedule copyWith({DateTime? start, Duration? interval}) =>
      CaptureSchedule(
        start: start ?? this.start,
        interval: interval ?? this.interval,
      );

  /// A JSON map.
  Map<String, Object?> toJson() => {
        'version': 1,
        'start': start.toIso8601String(),
        'intervalMs': interval.inMilliseconds,
      };
}

/// How far a schedule has been worked off.
class CaptureProgress {
  /// Creates progress; the default is a fresh session.
  CaptureProgress({this.nextIndex = 0, this.skipped = 0}) {
    RangeError.checkNotNegative(nextIndex, 'nextIndex');
    RangeError.checkValueInInterval(skipped, 0, nextIndex, 'skipped');
  }

  /// Reads the output of [toJson]. Unknown keys are ignored.
  factory CaptureProgress.fromJson(Map<String, Object?> json) {
    checkVersion(json);
    return decoding(() => CaptureProgress(
          nextIndex: readField<int>(json, 'nextIndex'),
          skipped: readField<int>(json, 'skipped'),
        ));
  }

  /// First shot that has been neither taken nor skipped.
  final int nextIndex;

  /// Shots missed because the app was late.
  final int skipped;

  /// Shots taken.
  int get taken => nextIndex - skipped;

  /// The progress after taking a picture at [now], or null if none is due.
  ///
  /// Only one picture is taken however late it is; the other due shots are
  /// counted as skipped.
  CaptureProgress? advance(CaptureSchedule schedule, DateTime now) {
    final due = schedule.dueIndex(now);
    if (due < nextIndex) return null;
    return CaptureProgress(
      nextIndex: due + 1,
      skipped: skipped + due - nextIndex,
    );
  }

  /// Returns a copy with the given fields replaced.
  CaptureProgress copyWith({int? nextIndex, int? skipped}) => CaptureProgress(
        nextIndex: nextIndex ?? this.nextIndex,
        skipped: skipped ?? this.skipped,
      );

  /// A JSON map.
  Map<String, Object?> toJson() =>
      {'version': 1, 'nextIndex': nextIndex, 'skipped': skipped};
}

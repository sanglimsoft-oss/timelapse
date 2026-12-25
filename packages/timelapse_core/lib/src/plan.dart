import 'json.dart';

/// Shortest supported time between two shots.
const Duration minInterval = Duration(milliseconds: 500);

/// Longest supported time between two shots.
const Duration maxInterval = Duration(minutes: 10);

/// Throws unless [interval] is within the supported range.
void checkInterval(Duration interval) {
  if (interval < minInterval || interval > maxInterval) {
    throw ArgumentError.value(
        interval, 'interval', 'Use $minInterval to $maxInterval');
  }
}

/// How often to shoot, how many shots, and how fast to play them.
class CapturePlan {
  /// Creates a plan of [shots] pictures.
  CapturePlan(
      {required this.interval, required this.shots, this.playbackFps = 30}) {
    checkInterval(interval);
    RangeError.checkValueInInterval(shots, 1, 1 << 31, 'shots');
    RangeError.checkValueInInterval(playbackFps, 1, 120, 'playbackFps');
  }

  /// A plan that shoots for [shootingTime], including a shot at the start.
  factory CapturePlan.forDuration({
    required Duration interval,
    required Duration shootingTime,
    int playbackFps = 30,
  }) {
    checkInterval(interval);
    if (shootingTime.isNegative) {
      throw ArgumentError.value(shootingTime, 'shootingTime', 'Negative');
    }
    return CapturePlan(
      interval: interval,
      shots: shootingTime.inMicroseconds ~/ interval.inMicroseconds + 1,
      playbackFps: playbackFps,
    );
  }

  /// Reads the output of [toJson]. Unknown keys are ignored.
  factory CapturePlan.fromJson(Map<String, Object?> json) {
    checkVersion(json);
    return decoding(() => CapturePlan(
          interval: Duration(milliseconds: readField<int>(json, 'intervalMs')),
          shots: readField<int>(json, 'shots'),
          playbackFps: readField<int>(json, 'playbackFps'),
        ));
  }

  /// Time between two shots.
  final Duration interval;

  /// Number of pictures.
  final int shots;

  /// Frames per second of the finished video.
  final int playbackFps;

  /// Time from the first shot to the last.
  Duration get shootingTime => interval * (shots - 1);

  /// Length of the finished video.
  Duration get videoLength =>
      Duration(microseconds: (shots * 1e6 / playbackFps).round());

  /// Returns a copy with the given fields replaced.
  CapturePlan copyWith({Duration? interval, int? shots, int? playbackFps}) =>
      CapturePlan(
        interval: interval ?? this.interval,
        shots: shots ?? this.shots,
        playbackFps: playbackFps ?? this.playbackFps,
      );

  /// A JSON map with millisecond precision.
  Map<String, Object?> toJson() => {
        'version': 1,
        'intervalMs': interval.inMilliseconds,
        'shots': shots,
        'playbackFps': playbackFps,
      };
}

/// The interval that turns [shootingTime] into a video of [videoLength].
///
/// The result is rounded to milliseconds and kept within [minInterval] and
/// [maxInterval], so check it with [CapturePlan.forDuration].
Duration recommendInterval({
  required Duration shootingTime,
  required Duration videoLength,
  int playbackFps = 30,
}) {
  RangeError.checkValueInInterval(playbackFps, 1, 120, 'playbackFps');
  final shots = (videoLength.inMicroseconds * playbackFps / 1e6).round();
  if (shootingTime <= Duration.zero || shots < 2) {
    throw ArgumentError('Need a positive shooting time and at least 2 frames.');
  }
  final interval = Duration(
      milliseconds: (shootingTime.inMicroseconds / (shots - 1) / 1000).round());
  if (interval < minInterval) return minInterval;
  if (interval > maxInterval) return maxInterval;
  return interval;
}

/// Expected video size in bytes.
///
/// [bitrates] maps a resolution name to bits per second of video.
int estimateVideoBytes({
  required Duration videoLength,
  required String resolution,
  required Map<String, int> bitrates,
}) {
  final bitrate = bitrates[resolution];
  if (bitrate == null || bitrate <= 0) {
    throw ArgumentError.value(resolution, 'resolution', 'No bitrate for it');
  }
  if (videoLength.isNegative) {
    throw ArgumentError.value(videoLength, 'videoLength', 'Negative');
  }
  return (videoLength.inMicroseconds / 1e6 * bitrate / 8).ceil();
}

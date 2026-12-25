import 'dart:io';

import 'package:timelapse_core/timelapse_core.dart';

enum Resolution {
  hd720(720, 8000000, '720p'),
  hd1080(1080, 16000000, '1080p');

  const Resolution(this.shortSide, this.bitrate, this.label);

  final int shortSide;
  final int bitrate;
  final String label;
}

enum StopMode { manual, duration, shots }

/// What the user chose before shooting.
class CaptureSettings {
  const CaptureSettings({
    this.interval = const Duration(seconds: 5),
    this.resolution = Resolution.hd1080,
    this.fps = 30,
    this.stopMode = StopMode.duration,
    this.duration = const Duration(hours: 1),
    this.shots = 900,
  });

  /// Throws when [json] is damaged or out of range.
  factory CaptureSettings.fromJson(Map<String, Object?> json) {
    final settings = CaptureSettings(
      interval: Duration(milliseconds: json['intervalMs'] as int),
      resolution: Resolution.values.byName(json['resolution'] as String),
      fps: json['fps'] as int,
      stopMode: StopMode.values.byName(json['stopMode'] as String),
      duration: Duration(seconds: json['durationS'] as int),
      shots: json['shots'] as int,
    );
    checkInterval(settings.interval);
    if (settings.fps < 1 ||
        settings.fps > 120 ||
        settings.shots < 1 ||
        settings.duration.isNegative) {
      throw const FormatException('Invalid settings.');
    }
    return settings;
  }

  final Duration interval;
  final Resolution resolution;
  final int fps;
  final StopMode stopMode;
  final Duration duration;
  final int shots;

  /// The planned session, or null when the user stops it by hand.
  CapturePlan? get plan => switch (stopMode) {
    StopMode.manual => null,
    StopMode.duration => CapturePlan.forDuration(
      interval: interval,
      shootingTime: duration,
      playbackFps: fps,
    ),
    StopMode.shots => CapturePlan(
      interval: interval,
      shots: shots,
      playbackFps: fps,
    ),
  };

  CaptureSettings copyWith({
    Duration? interval,
    Resolution? resolution,
    int? fps,
    StopMode? stopMode,
    Duration? duration,
    int? shots,
  }) => CaptureSettings(
    interval: interval ?? this.interval,
    resolution: resolution ?? this.resolution,
    fps: fps ?? this.fps,
    stopMode: stopMode ?? this.stopMode,
    duration: duration ?? this.duration,
    shots: shots ?? this.shots,
  );

  Map<String, Object?> toJson() => {
    'intervalMs': interval.inMilliseconds,
    'resolution': resolution.name,
    'fps': fps,
    'stopMode': stopMode.name,
    'durationS': duration.inSeconds,
    'shots': shots,
  };
}

/// A session and its folder.
class Session {
  Session({
    required this.dir,
    required this.manifest,
    required this.settings,
    this.width = 0,
    this.height = 0,
    this.active = Duration.zero,
    this.shots = 0,
    this.lens,
  });

  factory Session.fromJson(Directory dir, Map<String, Object?> json) => Session(
    dir: dir,
    manifest: SessionManifest.fromJson(
      (json['manifest'] as Map).cast<String, Object?>(),
    ),
    settings: CaptureSettings.fromJson(
      (json['settings'] as Map).cast<String, Object?>(),
    ),
    width: json['width'] as int,
    height: json['height'] as int,
    active: Duration(seconds: json['activeS'] as int),
    shots: json['shots'] as int,
    lens: json['lens'] as String?,
  );

  final Directory dir;
  SessionManifest manifest;
  final CaptureSettings settings;
  int width;
  int height;

  /// Time spent shooting.
  Duration active;

  /// Pictures taken.
  int shots;

  /// Id of the camera used last.
  String? lens;

  String get id => manifest.id;
  bool get finished => manifest.state == SessionState.finished;
  File get video => File('${dir.path}/final.mp4');
  Duration get videoLength =>
      Duration(microseconds: (shots * 1e6 / settings.fps).round());

  Map<String, Object?> toJson() => {
    'manifest': manifest.toJson(),
    'settings': settings.toJson(),
    'width': width,
    'height': height,
    'activeS': active.inSeconds,
    'shots': shots,
    'lens': lens,
  };
}

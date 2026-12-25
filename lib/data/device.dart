import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:share_plus/share_plus.dart';
import 'package:timelapse_core/timelapse_core.dart';

/// Free space, battery and temperature.
class DeviceStatus {
  const DeviceStatus({
    required this.freeBytes,
    required this.batteryPercent,
    this.charging = false,
    this.thermal = ThermalStatus.nominal,
  });

  final int freeBytes;
  final int batteryPercent;
  final bool charging;
  final ThermalStatus thermal;
}

/// Everything that needs the platform, apart from the camera.
abstract class Device {
  Future<DeviceStatus> status();

  /// Writes [frames] (JPEG paths) as a video. A [width] of 0 lets the platform
  /// choose the orientation from the first picture. Returns the size used.
  Future<(int, int)> encode({
    required List<String> frames,
    required String output,
    required int width,
    required int height,
    required int shortSide,
    required int fps,
    required int bitrate,
  });

  /// Joins videos made by [encode] without re-encoding.
  Future<void> join(List<String> inputs, String output);

  Future<void> keepAwake(bool on);

  Future<void> dim(bool on);

  Future<void> saveToGallery(String path);

  Future<void> share(String path, {Rect? origin});
}

class PlatformDevice implements Device {
  static const _channel = MethodChannel('timelapse/device');

  @override
  Future<DeviceStatus> status() async {
    final map = (await _channel.invokeMapMethod<String, Object?>('status'))!;
    final thermal = (map['thermal'] as int).clamp(0, 3);
    return DeviceStatus(
      freeBytes: (map['freeBytes'] as num).toInt(),
      batteryPercent: (map['battery'] as int).clamp(0, 100),
      charging: map['charging'] as bool,
      thermal: ThermalStatus.values[thermal],
    );
  }

  @override
  Future<(int, int)> encode({
    required List<String> frames,
    required String output,
    required int width,
    required int height,
    required int shortSide,
    required int fps,
    required int bitrate,
  }) async {
    final map = (await _channel.invokeMapMethod<String, Object?>('encode', {
      'frames': frames,
      'output': output,
      'width': width,
      'height': height,
      'shortSide': shortSide,
      'fps': fps,
      'bitrate': bitrate,
    }))!;
    return (map['width'] as int, map['height'] as int);
  }

  @override
  Future<void> join(List<String> inputs, String output) =>
      _channel.invokeMethod('join', {'inputs': inputs, 'output': output});

  @override
  Future<void> keepAwake(bool on) =>
      _channel.invokeMethod('keepAwake', {'on': on});

  @override
  Future<void> dim(bool on) => _channel.invokeMethod('dim', {'on': on});

  @override
  Future<void> saveToGallery(String path) async {
    // Android 10 and older need the permission asked first.
    if (!await Gal.hasPermission() && !await Gal.requestPermission()) {
      throw StateError('No gallery access.');
    }
    await Gal.putVideo(path);
  }

  @override
  Future<void> share(String path, {Rect? origin}) async {
    await SharePlus.instance.share(
      ShareParams(files: [XFile(path)], sharePositionOrigin: origin),
    );
  }
}

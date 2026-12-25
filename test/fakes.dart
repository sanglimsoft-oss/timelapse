import 'dart:io';

import 'package:flutter/material.dart';
import 'package:timelapse/data/camera.dart';
import 'package:timelapse/data/device.dart';
import 'package:timelapse/data/session.dart';

class FakeCamera implements CameraDevice {
  @override
  Future<List<Lens>> lenses() async => const [
    Lens(id: '0', front: false, type: LensType.wide),
    Lens(id: '1', front: true),
  ];

  @override
  Future<void> open(Lens lens, Resolution resolution) async {}

  @override
  Widget preview() => const SizedBox.expand();

  @override
  Future<void> capture(String path) =>
      File(path).writeAsBytes([0xFF, 0xD8, 0xFF]);

  @override
  Future<void> close() async {}
}

class FakeDevice implements Device {
  int freeBytes = 64000000000;

  @override
  Future<DeviceStatus> status() async =>
      DeviceStatus(freeBytes: freeBytes, batteryPercent: 80);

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
    await File(output).writeAsBytes(List.filled(frames.length, 1));
    return (1920, 1080);
  }

  @override
  Future<void> join(List<String> inputs, String output) async {
    final bytes = <int>[];
    for (final input in inputs) {
      bytes.addAll(await File(input).readAsBytes());
    }
    await File(output).writeAsBytes(bytes);
  }

  @override
  Future<void> keepAwake(bool on) async {}

  @override
  Future<void> dim(bool on) async {}

  @override
  Future<void> saveToGallery(String path) async {}

  @override
  Future<void> share(String path, {Rect? origin}) async {}
}

import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/widgets.dart';

import 'session.dart';

/// One camera the device reports.
class Lens {
  const Lens({
    required this.id,
    required this.front,
    this.type = LensType.unknown,
  });

  final String id;
  final bool front;
  final LensType type;
}

enum LensType { wide, ultraWide, telephoto, unknown }

/// The camera, replaceable in tests.
abstract class CameraDevice {
  Future<List<Lens>> lenses();
  Future<void> open(Lens lens, Resolution resolution);
  Widget preview();
  Future<void> capture(String path);
  Future<void> close();
}

class PluginCamera implements CameraDevice {
  CameraController? _controller;
  List<CameraDescription> _found = const [];
  Future<void> _queue = Future.value();

  // Opening and closing must never overlap.
  Future<void> _serial(Future<void> Function() action) {
    final next = _queue.then((_) => action());
    _queue = next.catchError((Object _) {});
    return next;
  }

  @override
  Future<List<Lens>> lenses() async {
    _found = await availableCameras();
    return [
      for (final camera in _found)
        Lens(
          id: camera.name,
          front: camera.lensDirection == CameraLensDirection.front,
          type: switch (camera.lensType) {
            CameraLensType.wide => LensType.wide,
            CameraLensType.ultraWide => LensType.ultraWide,
            CameraLensType.telephoto => LensType.telephoto,
            CameraLensType.unknown => LensType.unknown,
          },
        ),
    ];
  }

  @override
  Future<void> open(Lens lens, Resolution resolution) => _serial(() async {
    await _dispose();
    final controller = CameraController(
      _found.firstWhere((camera) => camera.name == lens.id),
      resolution == Resolution.hd720
          ? ResolutionPreset.high
          : ResolutionPreset.veryHigh,
      enableAudio: false,
    );
    try {
      await controller.initialize();
    } on Object {
      await controller.dispose();
      rethrow;
    }
    try {
      await controller.lockCaptureOrientation();
      await controller.setFlashMode(FlashMode.off);
    } on CameraException {
      // Not every camera has these.
    }
    _controller = controller;
  });

  @override
  Widget preview() {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      return const SizedBox.shrink();
    }
    return Center(child: CameraPreview(controller));
  }

  @override
  Future<void> capture(String path) async {
    final controller = _controller;
    if (controller == null) throw StateError('Camera is closed.');
    final shot = await controller.takePicture();
    // A rename is atomic, so a killed app leaves no half written frame.
    final file = File(shot.path);
    try {
      await file.rename(path);
    } on FileSystemException {
      await file.copy('$path.tmp');
      await File('$path.tmp').rename(path);
      await file.delete();
    }
  }

  @override
  Future<void> close() => _serial(_dispose);

  Future<void> _dispose() async {
    final old = _controller;
    _controller = null;
    await old?.dispose();
  }
}

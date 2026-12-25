import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timelapse/data/camera.dart';
import 'package:timelapse/data/providers.dart';
import 'package:timelapse/data/recorder.dart';
import 'package:timelapse/data/session.dart';
import 'package:timelapse/data/session_store.dart';

import 'fakes.dart';

void main() {
  late Directory root;
  late FakeDevice device;
  late SessionStore store;
  late ProviderContainer container;
  var time = DateTime.utc(2026);
  const lens = Lens(id: '0', front: false);
  const settings = CaptureSettings(
    interval: Duration(seconds: 1),
    stopMode: StopMode.shots,
    shots: 3,
  );

  setUp(() async {
    root = await Directory.systemTemp.createTemp('timelapse');
    device = FakeDevice();
    store = SessionStore(root, device);
    time = DateTime.utc(2026);
    container = ProviderContainer(
      overrides: [
        deviceProvider.overrideWithValue(device),
        cameraProvider.overrideWithValue(FakeCamera()),
        storeProvider.overrideWith((ref) async => store),
      ],
    );
    container.read(recorderProvider.notifier).now = () => time;
  });

  tearDown(() async {
    container.dispose();
    await root.delete(recursive: true);
  });

  test('no picture is taken before the start delay ends', () async {
    final recorder = container.read(recorderProvider.notifier);
    await recorder.start(
      settings,
      lens,
      timer: false,
      delay: const Duration(seconds: 3),
    );
    expect(container.read(recorderProvider).startsIn, 3);
    time = time.add(const Duration(seconds: 3));
    await recorder.tick();
    expect(container.read(recorderProvider).shots, 0);
    expect(container.read(recorderProvider).elapsed, Duration.zero);
    time = time.add(const Duration(seconds: 1));
    await recorder.tick();
    expect(container.read(recorderProvider).shots, 1);
    expect(container.read(recorderProvider).startsIn, 0);
  });
}

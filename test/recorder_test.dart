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

  test('stops after the planned shots and keeps the video', () async {
    final recorder = container.read(recorderProvider.notifier);
    expect(await recorder.start(settings, lens, timer: false), isNull);
    for (var i = 0; i < 3; i++) {
      time = time.add(const Duration(seconds: 1));
      await recorder.tick();
    }
    final state = container.read(recorderProvider);
    expect(state.phase, Phase.done);
    expect(state.saved, isTrue);
    expect(state.shots, 3);
    final session = (await store.list()).single;
    expect(session.finished, isTrue);
    expect(await session.video.exists(), isTrue);
  });

  test('a cut off session is recovered from its pictures', () async {
    final session = await store.create(settings, time);
    final frames = store.framesDir(session, 0);
    await frames.create();
    await File('${frames.path}/000000.jpg').writeAsBytes([1]);

    final found = (await store.list()).single;
    expect(found.finished, isFalse);
    expect(await store.finish(found), isTrue);
    expect(found.shots, 1);
  });

  test('refuses to start without free space', () async {
    device.freeBytes = 1000;
    final recorder = container.read(recorderProvider.notifier);
    expect(
      await recorder.start(settings, lens, timer: false),
      StartError.storage,
    );
  });
}

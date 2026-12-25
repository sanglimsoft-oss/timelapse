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
    await File('${frames.path}/000000.jpg').writeAsBytes([0xFF, 0xD8]);
    await File('${frames.path}/000001.jpg').writeAsBytes([]);

    final found = (await store.list()).single;
    expect(found.finished, isFalse);
    expect(await store.finish(found), isTrue);
    expect(found.shots, 1);
  });

  test('a damaged picture folder does not block saving', () async {
    final session = await store.create(settings, time);
    final frames = store.framesDir(session, 0);
    await frames.create();
    await File('${frames.path}/000000.jpg').writeAsBytes([]);

    expect(await store.finish(session), isFalse);
    expect(await store.list(), isEmpty);
  });

  test('keeps the chosen settings and ignores a damaged file', () async {
    await store.saveSettings(settings);
    expect((await store.settings())?.interval, settings.interval);
    await File('${root.path}/settings.json').writeAsString('{"fps":0');
    expect(await store.settings(), isNull);
  });

  test('takes the last picture of a timed session', () async {
    final recorder = container.read(recorderProvider.notifier);
    const timed = CaptureSettings(
      interval: Duration(seconds: 1),
      duration: Duration(seconds: 2),
    );
    await recorder.start(timed, lens, timer: false);
    for (var i = 0; i < 3; i++) {
      time = time.add(const Duration(milliseconds: 1001));
      await recorder.tick();
    }
    expect(container.read(recorderProvider).shots, 3);
    expect(container.read(recorderProvider).phase, Phase.done);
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

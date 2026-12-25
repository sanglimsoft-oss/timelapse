import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:timelapse_core/timelapse_core.dart';

import 'camera.dart';
import 'device.dart';
import 'recorder.dart';
import 'session.dart';
import 'session_store.dart';

final deviceProvider = Provider<Device>((ref) => PlatformDevice());

final cameraProvider = Provider<CameraDevice>((ref) => PluginCamera());

final storeProvider = FutureProvider<SessionStore>(
  (ref) async => SessionStore(
    await getApplicationSupportDirectory(),
    ref.watch(deviceProvider),
  ),
);

final sessionsProvider = FutureProvider<List<Session>>((ref) async {
  final store = await ref.watch(storeProvider.future);
  return store.list(activeId: ref.read(recorderProvider.notifier).activeId);
});

final batteryProvider = FutureProvider<BatteryModel>(
  (ref) async => (await ref.watch(storeProvider.future)).battery(),
);

final statusProvider = FutureProvider.autoDispose<DeviceStatus>(
  (ref) => ref.watch(deviceProvider).status(),
);

class SettingsNotifier extends Notifier<CaptureSettings> {
  bool _changed = false;

  @override
  CaptureSettings build() {
    unawaited(_load());
    return const CaptureSettings();
  }

  Future<void> _load() async {
    try {
      final store = await ref.read(storeProvider.future);
      final saved = await store.settings();
      if (saved != null && !_changed) state = saved;
    } on Object {
      // The defaults stay.
    }
  }

  void set(CaptureSettings value) {
    _changed = true;
    state = value;
    unawaited(_save(value));
  }

  Future<void> _save(CaptureSettings value) async {
    try {
      await (await ref.read(storeProvider.future)).saveSettings(value);
    } on Object {
      // Only the next launch is affected.
    }
  }
}

final settingsProvider = NotifierProvider<SettingsNotifier, CaptureSettings>(
  SettingsNotifier.new,
);

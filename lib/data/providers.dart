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
  @override
  CaptureSettings build() => const CaptureSettings();

  void set(CaptureSettings value) => state = value;
}

final settingsProvider = NotifierProvider<SettingsNotifier, CaptureSettings>(
  SettingsNotifier.new,
);

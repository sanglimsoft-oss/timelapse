import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timelapse_core/timelapse_core.dart';

import 'camera.dart';
import 'device.dart';
import 'providers.dart';
import 'session.dart';

enum Phase { idle, starting, recording, saving, done }

enum StopReason { user, planned, storage, battery, heat, camera }

enum StartError { storage, camera, busy }

class RecorderState {
  const RecorderState({
    this.phase = Phase.idle,
    this.shots = 0,
    this.skipped = 0,
    this.elapsed = Duration.zero,
    this.status,
    this.warnings = const WarningState(),
    this.paused = false,
    this.interrupted = false,
    this.cameraTrouble = false,
    this.reason,
    this.saved = false,
    this.saveFailed = false,
    this.startsIn = 0,
  });

  final Phase phase;
  final int shots;
  final int skipped;
  final Duration elapsed;
  final DeviceStatus? status;
  final WarningState warnings;

  /// The app is in the background and nothing is being shot.
  final bool paused;

  /// Shooting was paused at least once.
  final bool interrupted;
  final bool cameraTrouble;
  final StopReason? reason;
  final bool saved;

  /// Joining failed; the pictures are kept for another try.
  final bool saveFailed;

  /// Seconds left of the start delay.
  final int startsIn;
}

/// Runs one shooting session.
class Recorder extends Notifier<RecorderState> {
  Session? _session;
  CaptureSchedule? _schedule;
  CaptureProgress _progress = CaptureProgress();
  final _policy = SegmentPolicy(maxShots: 150);
  Timer? _timer;
  Lens? _lens;
  late DateTime _runStart;
  DateTime? _segmentStart;
  Duration _activeBefore = Duration.zero;
  int _shotsBefore = 0;
  int _shots = 0;
  int _missed = 0;
  int _segment = 0;
  int _segmentShots = 0;
  int _failures = 0;
  Future<void> _encoding = Future.value();
  Future<void>? _ticking;
  DateTime? _lastStatus;
  DeviceStatus? _status;
  DeviceStatus? _startStatus;
  bool _charged = false;
  WarningState _warnings = const WarningState();
  bool _paused = false;
  bool _interrupted = false;

  /// Replaceable in tests.
  DateTime Function() now = DateTime.now;

  @override
  RecorderState build() {
    ref.onDispose(() => _timer?.cancel());
    return const RecorderState();
  }

  String? get activeId => state.phase == Phase.idle || state.phase == Phase.done
      ? null
      : _session?.id;

  /// Starts a session, or continues [resume]. Returns null on success.
  Future<StartError?> start(
    CaptureSettings settings,
    Lens lens, {
    Session? resume,
    bool timer = true,
    Duration delay = Duration.zero,
  }) async {
    if (state.phase != Phase.idle && state.phase != Phase.done) {
      return StartError.busy;
    }
    state = const RecorderState(phase: Phase.starting);
    final device = ref.read(deviceProvider);
    final camera = ref.read(cameraProvider);
    try {
      final store = await ref.read(storeProvider.future);
      final status = await device.status();
      final rules = _rules(resume?.manifest.segments ?? const []);
      if (rules.storage.evaluate(status.freeBytes, WarningLevel.normal) ==
          WarningLevel.stop) {
        state = const RecorderState();
        return StartError.storage;
      }
      await camera.open(lens, (resume?.settings ?? settings).resolution);
      final Session session;
      if (resume == null) {
        session = await store.create(settings, now());
      } else {
        session = resume;
        await store.repair(session);
        session.manifest = session.manifest.resume();
      }
      session.lens = lens.id;
      await store.save(session);
      _session = session;
      _lens = lens;
      _status = _startStatus = status;
      _charged = status.charging;
      _warnings = const WarningState();
      _activeBefore = session.active;
      _shotsBefore = _shots = session.shots;
      _missed = 0;
      _progress = CaptureProgress();
      _segment = await store.nextIndex(session);
      _segmentShots = 0;
      _segmentStart = null;
      _failures = 0;
      _encoding = Future.value();
      _paused = false;
      _interrupted = false;
      _lastStatus = now();
      // The delay keeps a tripod from shaking the first pictures.
      _runStart = now().add(delay);
      _schedule = CaptureSchedule(
        // Give the camera a moment to set exposure.
        start: _runStart.add(const Duration(seconds: 1)),
        interval: session.settings.interval,
      );
      await device.keepAwake(true);
      _publish(Phase.recording);
      if (timer) _startTimer();
      return null;
    } on Object {
      await camera.close();
      state = const RecorderState();
      return StartError.camera;
    }
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(milliseconds: 100), (_) => tick());
  }

  WarningRules _rules(List<Segment> segments) {
    // Joining needs room for a second copy of the video.
    final video = segments.fold(0, (n, s) => n + (s.bytes ?? 0));
    final stop = 300000000 + video;
    return WarningRules(
      storage: LowLimit(
        caution: stop + 700000000,
        stop: stop,
        margin: 100000000,
      ),
    );
  }

  Duration get _elapsed {
    final run = now().difference(_runStart);
    return run.isNegative ? _activeBefore : _activeBefore + run;
  }

  /// Takes the due picture and watches the device. Never runs twice at once.
  Future<void> tick() {
    if (_ticking != null || _paused || state.phase != Phase.recording) {
      return Future.value();
    }
    final done = Completer<void>();
    _ticking = done.future;
    Future(() async {
      try {
        final reason = await _step();
        _ticking = null;
        if (reason != null) await stop(reason);
      } on Object {
        _ticking = null;
        await stop(StopReason.storage);
      }
      done.complete();
    });
    return done.future;
  }

  Future<StopReason?> _step() async {
    final session = _session!;
    final settings = session.settings;
    if (now().difference(_lastStatus!) >= const Duration(seconds: 10)) {
      final reason = await _checkDevice();
      if (reason != null) return reason;
    }
    final next = _progress.advance(_schedule!, now());
    if (next != null) {
      _progress = next;
      await _shoot();
      if (_failures >= 5) return StopReason.camera;
    }
    // Checked after shooting so that the last planned picture is taken.
    if (settings.stopMode == StopMode.shots && _shots >= settings.shots ||
        settings.stopMode == StopMode.duration &&
            _elapsed > settings.duration + const Duration(seconds: 1)) {
      return StopReason.planned;
    }
    if (_segmentStart != null &&
        _policy.shouldClose(_segmentShots, now().difference(_segmentStart!))) {
      _closeSegment();
    }
    if (state.phase == Phase.recording) _publish(Phase.recording);
    return null;
  }

  Future<void> _shoot() async {
    final session = _session!;
    final store = await ref.read(storeProvider.future);
    final dir = store.framesDir(session, _segment);
    await dir.create();
    final name = _segmentShots.toString().padLeft(6, '0');
    try {
      await ref.read(cameraProvider).capture('${dir.path}/$name.jpg');
    } on Object {
      _missed++;
      _failures++;
      // Another app may have taken the camera; open it again.
      try {
        await ref.read(cameraProvider).open(_lens!, settings.resolution);
      } on Object {
        // Tried again at the next shot.
      }
      return;
    }
    _failures = 0;
    _segmentStart ??= now();
    _segmentShots++;
    _shots++;
  }

  CaptureSettings get settings => _session!.settings;

  Future<StopReason?> _checkDevice() async {
    _lastStatus = now();
    final session = _session!;
    session.active = _elapsed;
    session.shots = _shots;
    final store = await ref.read(storeProvider.future);
    await store.save(session);
    final DeviceStatus status;
    try {
      status = await ref.read(deviceProvider).status();
    } on Object {
      return null;
    }
    _status = status;
    _charged = _charged || status.charging;
    _warnings = _rules(session.manifest.segments).evaluate(
      freeBytes: status.freeBytes,
      batteryPercent: status.batteryPercent,
      thermal: status.thermal,
      charging: status.charging,
      previous: _warnings,
    );
    if (_warnings.storage == WarningLevel.stop) return StopReason.storage;
    if (_warnings.battery == WarningLevel.stop) return StopReason.battery;
    if (_warnings.thermal == WarningLevel.stop) return StopReason.heat;
    return null;
  }

  void _closeSegment() {
    if (_segmentShots == 0) return;
    final session = _session!;
    final index = _segment++;
    _segmentShots = 0;
    _segmentStart = null;
    _encoding = _encoding.then((_) async {
      try {
        final store = await ref.read(storeProvider.future);
        await store.encodeSegment(session, index);
      } on Object {
        // The pictures stay on disk and are encoded when the session ends.
      }
    });
  }

  void _publish(Phase phase, {StopReason? reason}) {
    final wait = _runStart.difference(now());
    state = RecorderState(
      phase: phase,
      shots: _shots,
      skipped: _progress.skipped + _missed,
      elapsed: phase == Phase.recording ? _elapsed : state.elapsed,
      status: _status,
      warnings: _warnings,
      paused: _paused,
      interrupted: _interrupted,
      cameraTrouble: _failures > 0,
      reason: reason,
      startsIn: phase == Phase.recording && wait > Duration.zero
          ? (wait.inMilliseconds / 1000).ceil()
          : 0,
    );
  }

  /// The app left the screen: close the camera and save what was shot.
  Future<void> suspend() async {
    if (state.phase != Phase.recording || _paused) return;
    _paused = true;
    _interrupted = true;
    _timer?.cancel();
    await _ticking;
    // The app may have come back while the last picture was being taken.
    if (state.phase != Phase.recording || !_paused) return;
    _closeSegment();
    _publish(Phase.recording);
    await ref.read(cameraProvider).close();
  }

  /// The app is back: continue the same session.
  Future<void> unsuspend({bool timer = true}) async {
    if (state.phase != Phase.recording || !_paused) return;
    try {
      await ref.read(cameraProvider).open(_lens!, settings.resolution);
    } on Object {
      _failures++;
    }
    if (state.phase != Phase.recording) return;
    _paused = false;
    _publish(Phase.recording);
    if (timer) _startTimer();
  }

  /// Ends the session and builds the video.
  Future<void> stop([StopReason reason = StopReason.user]) async {
    if (state.phase != Phase.recording) return;
    _timer?.cancel();
    final elapsed = _elapsed;
    _publish(Phase.saving, reason: reason);
    await _ticking;
    final session = _session!;
    final device = ref.read(deviceProvider);
    var saved = false;
    var failed = false;
    try {
      await device.dim(false);
      await ref.read(cameraProvider).close();
      final store = await ref.read(storeProvider.future);
      _closeSegment();
      await _encoding;
      session.active = elapsed;
      session.shots = _shots;
      await _learnBattery(elapsed - _activeBefore);
      saved = await store.finish(session);
    } on Object {
      failed = true;
      try {
        session.manifest = session.manifest.interrupt();
        await (await ref.read(storeProvider.future)).save(session);
      } on Object {
        // The next launch marks it as interrupted.
      }
    }
    try {
      await device.keepAwake(false);
    } on Object {
      // The result must be shown either way.
    }
    state = RecorderState(
      phase: Phase.done,
      shots: saved ? session.shots : _shots - _shotsBefore,
      skipped: _progress.skipped + _missed,
      elapsed: elapsed,
      interrupted: _interrupted,
      reason: reason,
      saved: saved,
      saveFailed: failed,
    );
    ref.invalidate(sessionsProvider);
  }

  Future<void> _learnBattery(Duration time) async {
    if (_charged || time < const Duration(minutes: 10)) return;
    try {
      final end = await ref.read(deviceProvider).status();
      final used = _startStatus!.batteryPercent - end.batteryPercent;
      if (end.charging || used < 0) return;
      final store = await ref.read(storeProvider.future);
      await store.saveBattery(
        (await store.battery()).measured(
          percentUsed: used.toDouble(),
          elapsed: time,
        ),
      );
      ref.invalidate(batteryProvider);
    } on Exception {
      // The estimate stays as it was.
    }
  }

  void reset() {
    if (state.phase == Phase.done) state = const RecorderState();
  }
}

final recorderProvider = NotifierProvider<Recorder, RecorderState>(
  Recorder.new,
);

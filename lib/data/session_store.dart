import 'dart:convert';
import 'dart:io';

import 'package:timelapse_core/timelapse_core.dart';

import 'device.dart';
import 'session.dart';

/// Sessions on disk.
///
/// `frames_N` holds pictures not yet encoded, `seg_N.mp4` the closed segments
/// listed in the manifest, and `final.mp4` the finished video.
class SessionStore {
  SessionStore(this.root, this.device);

  final Directory root;
  final Device device;

  Directory get _sessions => Directory('${root.path}/sessions');

  Future<Session> create(CaptureSettings settings, DateTime now) async {
    final id = now.toUtc().microsecondsSinceEpoch.toString();
    final dir = Directory('${_sessions.path}/$id');
    await dir.create(recursive: true);
    final session = Session(
      dir: dir,
      manifest: SessionManifest(id: id, createdAt: now),
      settings: settings,
    );
    await save(session);
    return session;
  }

  Future<void> save(Session session) =>
      _write(File('${session.dir.path}/session.json'), session.toJson());

  Future<void> _write(File file, Object json) async {
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode(json), flush: true);
    await tmp.rename(file.path);
  }

  /// All sessions, newest first. A session still marked as recording that is
  /// not [activeId] was cut off.
  Future<List<Session>> list({String? activeId}) async {
    if (!await _sessions.exists()) return [];
    final result = <Session>[];
    await for (final entry in _sessions.list()) {
      if (entry is! Directory) continue;
      try {
        final text = await File('${entry.path}/session.json').readAsString();
        final session = Session.fromJson(
          entry,
          (jsonDecode(text) as Map).cast<String, Object?>(),
        );
        if (session.manifest.state == SessionState.recording &&
            session.id != activeId) {
          session.manifest = session.manifest.interrupt();
          await save(session);
        }
        result.add(session);
      } on Object {
        // Leave unreadable folders alone.
      }
    }
    result.sort((a, b) => b.manifest.createdAt.compareTo(a.manifest.createdAt));
    return result;
  }

  Directory framesDir(Session session, int index) =>
      Directory('${session.dir.path}/frames_$index');

  /// Indexes of the frame folders on disk, in order.
  Future<List<int>> pending(Session session) async {
    final result = <int>[];
    await for (final entry in session.dir.list()) {
      final name = entry.uri.pathSegments.where((s) => s.isNotEmpty).last;
      if (entry is Directory && name.startsWith('frames_')) {
        final index = int.tryParse(name.substring(7));
        if (index != null) result.add(index);
      }
    }
    return result..sort();
  }

  /// The index for the next frame folder.
  Future<int> nextIndex(Session session) async {
    var next = session.manifest.segments.length;
    for (final index in await pending(session)) {
      if (index >= next) next = index + 1;
    }
    return next;
  }

  /// Turns one frame folder into a segment and removes the pictures.
  Future<void> encodeSegment(Session session, int index) async {
    final dir = framesDir(session, index);
    if (!await dir.exists()) return;
    final name = 'seg_$index.mp4';
    final listed = session.manifest.segments.any((s) => s.name == name);
    final frames = [
      await for (final entry in dir.list())
        if (entry is File && entry.path.endsWith('.jpg')) entry.path,
    ]..sort();
    if (!listed && frames.isNotEmpty) {
      final output = File('${session.dir.path}/$name');
      final tmp = '${output.path}.tmp.mp4';
      final (width, height) = await device.encode(
        frames: frames,
        output: tmp,
        width: session.width,
        height: session.height,
        shortSide: session.settings.resolution.shortSide,
        fps: session.settings.fps,
        bitrate: session.settings.resolution.bitrate,
      );
      await File(tmp).rename(output.path);
      session.width = width;
      session.height = height;
      final first = session.manifest.segments.fold(0, (n, s) => n + s.shots);
      session.manifest = session.manifest.copyWith(
        segments: [
          ...session.manifest.segments,
          Segment(
            name: name,
            firstShot: first,
            shots: frames.length,
            bytes: await output.length(),
          ),
        ],
      );
      await save(session);
    }
    await dir.delete(recursive: true);
  }

  /// Encodes every remaining picture and drops damaged segments.
  Future<void> repair(Session session) async {
    for (final index in await pending(session)) {
      await encodeSegment(session, index);
    }
    final files = <String, int>{
      await for (final entry in session.dir.list())
        if (entry is File && entry.uri.pathSegments.last.startsWith('seg_'))
          entry.uri.pathSegments.last: await entry.length(),
    };
    final plan = planRecovery(session.manifest, files);
    for (final name in plan.discard.keys) {
      await File('${session.dir.path}/$name').delete();
    }
    session.manifest = plan.manifest;
    session.shots = plan.usableShots;
    await save(session);
  }

  /// Joins the segments into the final video. Returns false, and removes the
  /// session, when it holds no picture at all.
  Future<bool> finish(Session session) async {
    await repair(session);
    final segments = session.manifest.segments;
    if (segments.isEmpty) {
      await delete(session);
      return false;
    }
    final inputs = [for (final s in segments) '${session.dir.path}/${s.name}'];
    final tmp = '${session.video.path}.tmp.mp4';
    if (inputs.length == 1) {
      await File(inputs.single).copy(tmp);
    } else {
      await device.join(inputs, tmp);
    }
    await File(tmp).rename(session.video.path);
    session.manifest = session.manifest.finish();
    await save(session);
    for (final input in inputs) {
      await File(input).delete();
    }
    return true;
  }

  Future<void> delete(Session session) => session.dir.delete(recursive: true);

  Future<BatteryModel> battery() async {
    try {
      final text = await File('${root.path}/battery.json').readAsString();
      return BatteryModel.fromJson(
        (jsonDecode(text) as Map).cast<String, Object?>(),
      );
    } on Object {
      return BatteryModel();
    }
  }

  Future<void> saveBattery(BatteryModel model) =>
      _write(File('${root.path}/battery.json'), model.toJson());
}

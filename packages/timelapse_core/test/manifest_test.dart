import 'dart:convert';

import 'package:test/test.dart';
import 'package:timelapse_core/timelapse_core.dart';

void main() {
  SessionManifest fresh() =>
      SessionManifest(id: 'a', createdAt: DateTime.utc(2026));
  SessionManifest open() => fresh().startSegment('0.mp4', firstShot: 0);

  test('closes files by count or time', () {
    final policy =
        SegmentPolicy(maxShots: 3, maxDuration: const Duration(seconds: 10));
    expect(policy.shouldClose(2, const Duration(seconds: 9)), isFalse);
    expect(policy.shouldClose(3, Duration.zero), isTrue);
    expect(policy.shouldClose(1, const Duration(seconds: 10)), isTrue);
    expect(policy.shouldClose(0, const Duration(hours: 1)), isFalse);
    expect(() => SegmentPolicy(maxShots: 0), throwsArgumentError);
  });

  test('moves through the states', () {
    final done = open().closeSegment(shots: 3, bytes: 9).finish();
    expect(done.state, SessionState.finished);
    expect(done.segments.single.shots, 3);
    expect(() => done.interrupt(), throwsStateError);
    expect(() => done.finish(), throwsStateError);
    expect(() => done.startSegment('1.mp4', firstShot: 3), throwsStateError);

    final cut = open().interrupt();
    expect(() => cut.finish(), throwsStateError);
    expect(() => cut.closeSegment(shots: 1, bytes: 1), throwsStateError);
    final resumed = cut.resume();
    expect(resumed.state, SessionState.recording);
    expect(resumed.segments, isEmpty);
    expect(() => fresh().resume(), throwsStateError);
    expect(() => open().startSegment('1.mp4', firstShot: 1), throwsStateError);
  });

  test('survives JSON and ignores unknown keys', () {
    final manifest = open()
        .closeSegment(shots: 3, bytes: 9)
        .startSegment('1.mp4', firstShot: 3);
    final json =
        jsonDecode(jsonEncode(manifest.toJson())) as Map<String, Object?>;
    final read = SessionManifest.fromJson(json..['later'] = 1);
    expect(read.toJson(), manifest.toJson());
    expect(read.openSegment!.name, '1.mp4');
  });

  test('rejects broken data', () {
    Map<String, Object?> segment(String name, {int? bytes = 1}) =>
        {'name': name, 'firstShot': 0, 'shots': 1, 'bytes': bytes};
    for (final entry in <String, Object?>{
      'version': 0,
      'id': 1,
      'createdAt': '2026-01-01T00:00:00',
      'state': 'paused',
      'segments': [1],
    }.entries) {
      expect(
        () => SessionManifest.fromJson(
            fresh().toJson()..[entry.key] = entry.value),
        throwsFormatException,
        reason: entry.key,
      );
    }
    for (final segments in [
      [segment('../x')],
      [segment('a'), segment('a')],
      [segment('a', bytes: null), segment('b')],
      [segment('a', bytes: -1)],
    ]) {
      expect(
        () =>
            SessionManifest.fromJson(fresh().toJson()..['segments'] = segments),
        throwsFormatException,
      );
    }
  });
}

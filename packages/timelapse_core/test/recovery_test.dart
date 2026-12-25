import 'package:test/test.dart';
import 'package:timelapse_core/timelapse_core.dart';

void main() {
  final manifest = SessionManifest(
    id: 'a',
    createdAt: DateTime.utc(2026),
    segments: [
      Segment(name: 'c', firstShot: 6, shots: 3, bytes: 30),
      Segment(name: 'a', firstShot: 0, shots: 3, bytes: 10),
      Segment(name: 'b', firstShot: 3, shots: 3, bytes: 20),
      Segment(name: 'd', firstShot: 9, shots: 3, bytes: 40),
      Segment(name: 'e', firstShot: 12, shots: 3, bytes: 50),
      Segment(name: 'f', firstShot: 15),
    ],
  );

  test('sorts files into usable, damaged, missing and unknown', () {
    final plan = planRecovery(manifest,
        {'a': 10, 'b': 19, 'c': 30, 'e': 0, 'f': 7, 'z': 1, 'm.json': 2});
    expect(plan.usable.map((s) => s.name), ['a', 'c']);
    expect(plan.usableShots, 6);
    expect(plan.discard, {
      'b': DiscardReason.sizeMismatch,
      'e': DiscardReason.empty,
      'f': DiscardReason.unclosed,
    });
    expect(plan.missing, ['d']);
    expect(plan.unlisted, ['m.json', 'z']);
    expect(plan.manifest.state, SessionState.interrupted);
    expect(plan.manifest.finish().state, SessionState.finished);
  });

  test('handles an empty folder and keeps a finished state', () {
    expect(planRecovery(manifest, {}).usable, isEmpty);
    final done = SessionManifest(
        id: 'b', createdAt: DateTime.utc(2026), state: SessionState.finished);
    expect(planRecovery(done, {}).manifest.state, SessionState.finished);
  });
}

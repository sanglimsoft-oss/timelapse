import 'package:test/test.dart';
import 'package:timelapse_core/timelapse_core.dart';

const second = Duration(seconds: 1);

void main() {
  test('computes shots and video length from the shooting time', () {
    final plan = CapturePlan.forDuration(
        interval: second * 2, shootingTime: const Duration(minutes: 10));
    // 600 / 2 + 1 = 301 shots, 301 / 30 s of video.
    expect(plan.shots, 301);
    expect(plan.shootingTime, const Duration(minutes: 10));
    expect(plan.videoLength, const Duration(microseconds: 10033333));
  });

  test('recommends an interval and keeps it in range', () {
    // 10 s at 30 fps is 300 frames with 299 gaps: 598 s / 299 = 2 s.
    expect(
        recommendInterval(shootingTime: second * 598, videoLength: second * 10),
        second * 2);
    expect(recommendInterval(shootingTime: second, videoLength: second * 10),
        minInterval);
    expect(
        recommendInterval(
            shootingTime: const Duration(days: 30), videoLength: second),
        maxInterval);
  });

  test('estimates storage from the bitrate table', () {
    expect(
        estimateVideoBytes(
            videoLength: second * 10,
            resolution: '1080p',
            bitrates: {'1080p': 8000000}),
        10000000);
  });

  test('survives JSON and ignores unknown keys', () {
    final plan = CapturePlan(interval: minInterval, shots: 5);
    final read = CapturePlan.fromJson({...plan.toJson(), 'later': 1});
    expect(read.toJson(), plan.toJson());
    expect(read.copyWith(shots: 9).shots, 9);
  });

  test('rejects bad input', () {
    expect(
        () =>
            CapturePlan(interval: const Duration(milliseconds: 499), shots: 1),
        throwsArgumentError);
    expect(() => CapturePlan(interval: second, shots: 0), throwsRangeError);
    expect(
        () =>
            recommendInterval(shootingTime: second, videoLength: Duration.zero),
        throwsArgumentError);
    expect(
        () => estimateVideoBytes(
            videoLength: second, resolution: '4k', bitrates: {}),
        throwsArgumentError);
    expect(() => CapturePlan.fromJson({'version': 2}), throwsFormatException);
    expect(
        () => CapturePlan.fromJson(
            {'version': 1, 'intervalMs': 1, 'shots': 1, 'playbackFps': 30}),
        throwsFormatException);
  });
}

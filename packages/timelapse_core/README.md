# timelapse_core

Core logic of the SanglimSoft Time Lapse Camera app, in pure Dart with no dependencies.

- Planning: interval, shot count, video length, interval recommendation, storage estimate
- A battery estimate that learns from measured drain
- A shot schedule that does not drift and counts skipped shots
- A manifest of video segments with recording, finished and interrupted states
- Crash recovery from the manifest and the files actually present
- Storage, battery and temperature warnings with hysteresis

```dart
import 'package:timelapse_core/timelapse_core.dart';

void main() {
  final plan = CapturePlan.forDuration(
    interval: const Duration(seconds: 2),
    shootingTime: const Duration(minutes: 10),
  );
  print('${plan.shots} shots, ${plan.videoLength} of video');

  final schedule =
      CaptureSchedule(start: DateTime.now(), interval: plan.interval);
  final next = CaptureProgress().advance(schedule, DateTime.now());
  if (next != null) {
    // Take one picture and save `next`.
  }
}
```

## Limits

- The package does not drive the camera, encode video or touch files.
- Storage and battery figures are estimates; real encoders and devices differ.
- A segment that was open during a crash is treated as unusable.
- Recovery compares names and sizes only; it does not inspect file contents.
- Shot times follow the wall clock, so changing the device clock affects them.

## License

Apache-2.0. The SanglimSoft name, app names and icons are not included; see `NOTICE`.

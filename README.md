# Time Lapse Camera

Open-source time lapse app by SanglimSoft for iOS and Android. 한국어 이름: 타임랩스 카메라

No ads, no account, no network. Videos stay on your device.

| Set up | My videos |
|---|---|
| <img src="docs/home.png" width="240" alt="Camera preview with interval and stop settings"> | <img src="docs/videos.png" width="240" alt="List of finished and cut off recordings"> |

## Features

- Interval from 0.5 s to 10 min, 720p or 1080p, 15 to 60 frames per second
- Stop by hand, after a time or after a number of shots
- Video length, storage and battery estimate before you start (battery only after it was measured on your device)
- Dimmed screen while shooting
- Pictures are turned into small video segments as you shoot, so a crash keeps what was taken. Cut off recordings can be continued or saved
- Low storage, low battery and heat warnings, with automatic stop and save
- Play, save to the gallery, share and delete your videos
- English and Korean

The app has to stay on screen while shooting. Shooting pauses when it goes to the background or the screen is turned off, and continues when you return.

## Layout

- `lib/` — the Flutter app; video encoding is native (`android/`, `ios/`)
- `packages/timelapse_core/` — the logic, in pure Dart

## Build

```sh
flutter pub get
flutter run
```

## License

Apache-2.0. The SanglimSoft name, the app name and the icons are not included; see `NOTICE`.

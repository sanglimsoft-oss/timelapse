import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timelapse/data/providers.dart';
import 'package:timelapse/data/recorder.dart';
import 'package:timelapse/data/session.dart';
import 'package:timelapse/data/session_store.dart';
import 'package:timelapse/features/capture/capture_page.dart';
import 'package:timelapse/features/home/home_page.dart';
import 'package:timelapse/features/videos/videos_page.dart';
import 'package:timelapse_core/timelapse_core.dart';

import 'fakes.dart';

class StubRecorder extends Recorder {
  StubRecorder(this.value);

  final RecorderState value;

  @override
  RecorderState build() => value;
}

Session session({required bool finished}) {
  final manifest = SessionManifest(id: '1', createdAt: DateTime.utc(2026));
  return Session(
    dir: Directory('unused'),
    manifest: finished ? manifest.finish() : manifest.interrupt(),
    settings: const CaptureSettings(),
    shots: 43200,
  );
}

Widget app(
  Widget home,
  String language, {
  List<Session> sessions = const [],
  RecorderState recorder = const RecorderState(),
}) => ProviderScope(
  key: UniqueKey(),
  overrides: [
    storeProvider.overrideWith(
      (ref) async => SessionStore(Directory('unused'), FakeDevice()),
    ),
    recorderProvider.overrideWith(() => StubRecorder(recorder)),
    deviceProvider.overrideWithValue(FakeDevice()),
    cameraProvider.overrideWithValue(FakeCamera()),
    sessionsProvider.overrideWith((ref) async => sessions),
    batteryProvider.overrideWith((ref) async => BatteryModel()),
  ],
  child: MaterialApp(
    locale: Locale(language),
    supportedLocales: const [Locale('en'), Locale('ko')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: home,
  ),
);

void main() {
  for (final language in ['en', 'ko']) {
    testWidgets('screens fit 360x640 ($language)', (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(app(const HomePage(), language));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView), const Offset(0, -2000));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(app(const VideosPage(), language));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  for (final language in ['en', 'ko']) {
    testWidgets('shooting and video cards fit 360x640 ($language)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        app(
          const VideosPage(),
          language,
          sessions: [session(finished: true), session(finished: false)],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(Card), findsNWidgets(2));
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(
        app(
          const CapturePage(),
          language,
          recorder: const RecorderState(
            phase: Phase.recording,
            shots: 43200,
            skipped: 100,
            elapsed: Duration(hours: 12),
            interrupted: true,
            cameraTrouble: true,
            warnings: WarningState(
              storage: WarningLevel.caution,
              battery: WarningLevel.caution,
              thermal: WarningLevel.caution,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.stop), findsOneWidget);
      expect(find.textContaining('43200'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}

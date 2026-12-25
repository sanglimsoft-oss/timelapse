import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timelapse/data/providers.dart';
import 'package:timelapse/features/home/home_page.dart';
import 'package:timelapse/features/videos/videos_page.dart';
import 'package:timelapse_core/timelapse_core.dart';

import 'fakes.dart';

Widget app(Widget home, String language) => ProviderScope(
  overrides: [
    deviceProvider.overrideWithValue(FakeDevice()),
    cameraProvider.overrideWithValue(FakeCamera()),
    sessionsProvider.overrideWith((ref) async => []),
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
}

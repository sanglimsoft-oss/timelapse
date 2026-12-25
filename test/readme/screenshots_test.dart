// Walks through the main screens with made-up data. To save them for the README:
// SHOTS=1 flutter test test/readme
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timelapse/app.dart';
import 'package:timelapse/data/providers.dart';
import 'package:timelapse/data/recorder.dart';
import 'package:timelapse/data/session.dart';
import 'package:timelapse/data/session_store.dart';
import 'package:timelapse_core/timelapse_core.dart';

import '../fakes.dart';
import 'shot.dart';

/// Hills and a sun, standing in for what the camera would see.
class _Scene extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    canvas.drawRect(Offset.zero & size, paint..color = const Color(0xff6d93b8));
    canvas.drawCircle(
      Offset(size.width * 0.7, size.height * 0.3),
      size.shortestSide * 0.09,
      paint..color = const Color(0xffffe08a),
    );
    void hill(double top, double peak, Color color) => canvas.drawPath(
      Path()
        ..moveTo(0, size.height * top)
        ..quadraticBezierTo(
          size.width * peak,
          size.height * (top - 0.3),
          size.width,
          size.height * (top + 0.05),
        )
        ..lineTo(size.width, size.height)
        ..lineTo(0, size.height),
      paint..color = color,
    );
    hill(0.65, 0.3, const Color(0xff4f7d6a));
    hill(0.8, 0.75, const Color(0xff2e5a4b));
  }

  @override
  bool shouldRepaint(_Scene oldDelegate) => false;
}

class _Camera extends FakeCamera {
  @override
  Widget preview() =>
      CustomPaint(painter: _Scene(), child: const SizedBox.expand());
}

class _Recorder extends Recorder {
  _Recorder(this.value);

  final RecorderState value;

  @override
  RecorderState build() => value;
}

Session _session(String id, int day, int shots, {bool finished = true}) {
  final manifest = SessionManifest(
    id: id,
    createdAt: DateTime(2026, 12, day, 7, 30),
  );
  return Session(
    dir: Directory('unused'),
    manifest: finished ? manifest.finish() : manifest.interrupt(),
    settings: const CaptureSettings(),
    shots: shots,
  );
}

void main() {
  setUpAll(loadShotFonts);

  testWidgets('screenshots', (tester) async {
    usePhone(tester);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          storeProvider.overrideWith(
            (ref) async => SessionStore(Directory('unused'), FakeDevice()),
          ),
          recorderProvider.overrideWith(() => _Recorder(const RecorderState())),
          deviceProvider.overrideWithValue(FakeDevice()),
          cameraProvider.overrideWithValue(_Camera()),
          sessionsProvider.overrideWith(
            (ref) async => [
              _session('3', 19, 1800),
              _session('2', 12, 900),
              _session('1', 5, 420, finished: false),
            ],
          ),
          batteryProvider.overrideWith((ref) async => BatteryModel()),
        ],
        child: const App(),
      ),
    );
    await tester.pumpAndSettle();
    await saveShot(tester, 'home');

    await tester.tap(find.byTooltip('My videos'));
    await tester.pumpAndSettle();
    await saveShot(tester, 'videos');
  });
}

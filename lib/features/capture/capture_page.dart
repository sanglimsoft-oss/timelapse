import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timelapse_core/timelapse_core.dart';
import 'package:sanglimsoft_design/sanglimsoft_design.dart';

import '../../core/strings.dart';
import '../../data/device.dart';
import '../../data/providers.dart';
import '../../data/recorder.dart';

/// Shown while shooting.
class CapturePage extends ConsumerStatefulWidget {
  const CapturePage({super.key});

  @override
  ConsumerState<CapturePage> createState() => _CapturePageState();
}

class _CapturePageState extends ConsumerState<CapturePage>
    with WidgetsBindingObserver {
  bool _dim = false;
  late final Device _device = ref.read(deviceProvider);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_dim) unawaited(_device.dim(false));
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final recorder = ref.read(recorderProvider.notifier);
    // iOS keeps the lowered brightness for other apps, so give it back.
    if (state != AppLifecycleState.resumed && _dim) _setDim(false);
    if (state == AppLifecycleState.paused) {
      unawaited(recorder.suspend());
    } else if (state == AppLifecycleState.resumed) {
      unawaited(recorder.unsuspend());
    }
  }

  void _setDim(bool on) {
    setState(() => _dim = on);
    unawaited(_device.dim(on));
  }

  Future<void> _confirmStop() async {
    final stop = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.t('Stop shooting?', '촬영을 끝낼까요?')),
        content: Text(
          context.t(
            'The pictures taken so far become a video.',
            '지금까지 찍은 사진으로 영상을 만들어요.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.t('Keep shooting', '계속 찍기')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.t('Stop', '종료')),
          ),
        ],
      ),
    );
    if (stop == true) await ref.read(recorderProvider.notifier).stop();
  }

  @override
  Widget build(BuildContext context) {
    // The recorder publishes ten times a second; the clock shows seconds, and
    // the camera preview must not rebuild in between.
    ref.watch(
      recorderProvider.select(
        (s) => (
          s.phase,
          s.shots,
          s.skipped,
          s.elapsed.inSeconds,
          s.status,
          s.warnings,
          s.paused,
          s.interrupted,
          s.cameraTrouble,
          s.reason,
          s.saved,
          s.saveFailed,
          s.startsIn,
        ),
      ),
    );
    final state = ref.read(recorderProvider);
    final done = state.phase == Phase.done;
    if (state.phase != Phase.recording) _dim = false;
    return PopScope(
      canPop: done || state.phase == Phase.idle,
      child: Theme(
        data: sanglimTheme(Brightness.dark),
        child: Scaffold(
          // Truly black while dimmed, to spare the screen and battery.
          backgroundColor: _dim ? Colors.black : null,
          body: SafeArea(
            child: _dim
                ? _dimmed(state)
                : done
                ? _result(state)
                : state.phase == Phase.saving
                ? _saving()
                : _running(state),
          ),
        ),
      ),
    );
  }

  Widget _dimmed(RecorderState state) => Semantics(
    button: true,
    label: context.t('Brighten screen', '화면 밝게'),
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _setDim(false),
      child: Center(
        child: Text(
          '● ${context.t('Recording', '촬영 중')} · ${state.shots}\n'
          '${clock(state.elapsed)}\n'
          '${context.t('Tap to brighten', '눌러서 밝게')}',
          textAlign: TextAlign.center,
          style: TextStyle(color: SlTone.dark.muted.withValues(alpha: 0.6)),
        ),
      ),
    ),
  );

  Widget _saving() => Center(
    child: Padding(
      padding: const EdgeInsets.all(SlGap.l),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CircularProgressIndicator(),
          const SizedBox(height: SlGap.m),
          Text(
            context.t(
              'Making the video. Keep the app open.',
              '영상을 만드는 중이에요. 앱을 닫지 마세요.',
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    ),
  );

  Widget _running(RecorderState state) {
    final status = state.status;
    final warnings = [
      if (state.paused)
        context.t('Paused: the app is not on screen.', '일시 중지: 앱이 화면에 없어요.'),
      if (state.interrupted && !state.paused)
        context.t(
          'Shooting was interrupted and has resumed.',
          '촬영이 잠시 중단됐다가 다시 시작됐어요.',
        ),
      if (state.cameraTrouble)
        context.t('The camera is not responding.', '카메라가 응답하지 않아요.'),
      if (state.warnings.storage != WarningLevel.normal)
        context.t('Storage is running low.', '저장공간이 얼마 남지 않았어요.'),
      if (state.warnings.battery != WarningLevel.normal)
        context.t('Battery is low. Plug in.', '배터리가 부족해요. 충전하세요.'),
      if (state.warnings.thermal != WarningLevel.normal)
        context.t('The device is getting hot.', '기기가 뜨거워지고 있어요.'),
    ];
    return Column(
      children: [
        Expanded(child: ref.watch(cameraProvider).preview()),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(SlGap.m),
            child: Column(
              children: [
                if (state.startsIn > 0)
                  HeroNumber(
                    '${state.startsIn}',
                    unit: context.t('s', '초'),
                    caption: context.t('Starting soon', '곧 촬영을 시작해요'),
                  )
                else
                  HeroNumber(
                    clock(state.elapsed),
                    caption: '● ${context.t('Shots', '찍은 장수')}: ${state.shots}',
                  ),
                if (state.skipped > 0)
                  Text('${context.t('Missed', '놓친 장수')}: ${state.skipped}'),
                if (status != null)
                  Text(
                    '${context.t('Free space', '남은 공간')}: ${size(status.freeBytes)} · ${status.batteryPercent}%',
                    textAlign: TextAlign.center,
                  ),
                for (final warning in warnings)
                  Text(
                    warning,
                    textAlign: TextAlign.center,
                    // This context is above the dark theme of this page.
                    style: TextStyle(
                      color: sanglimScheme(Brightness.dark).error,
                    ),
                  ),
              ],
            ),
          ),
        ),
        ActionDock(
          action: ActionDot(
            icon: Icons.stop,
            tooltip: context.t('Stop', '종료'),
            onPressed: _confirmStop,
          ),
          title: context.t('Stop', '종료'),
          onTap: _confirmStop,
          trailing: IconButton(
            tooltip: context.t('Dim screen', '화면 어둡게'),
            icon: const Icon(Icons.brightness_low),
            onPressed: () => _setDim(true),
          ),
        ),
      ],
    );
  }

  Widget _result(RecorderState state) {
    final reason = switch (state.reason) {
      StopReason.planned => context.t('Planned end reached.', '계획한 만큼 다 찍었어요.'),
      StopReason.storage => context.t(
        'Stopped: not enough storage.',
        '저장공간이 부족해 멈췄어요.',
      ),
      StopReason.battery => context.t(
        'Stopped: battery almost empty.',
        '배터리가 거의 없어 멈췄어요.',
      ),
      StopReason.heat => context.t(
        'Stopped: the device was too hot.',
        '기기가 너무 뜨거워 멈췄어요.',
      ),
      StopReason.camera => context.t(
        'Stopped: the camera was unavailable.',
        '카메라를 쓸 수 없어 멈췄어요.',
      ),
      _ => context.t('Stopped.', '촬영을 끝냈어요.'),
    };
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(SlGap.l),
        child: Column(
          children: [
            Text(reason, textAlign: TextAlign.center),
            const SizedBox(height: SlGap.s),
            Text(
              state.saveFailed
                  ? context.t(
                      'The video could not be made. Your pictures are kept; try again in My videos.',
                      '영상을 만들지 못했어요. 찍은 사진은 남아 있으니 내 영상에서 다시 시도하세요.',
                    )
                  : state.saved
                  ? context.t(
                      'Saved to My videos (${state.shots} shots).',
                      '내 영상에 저장했어요(${state.shots}장).',
                    )
                  : context.t('No pictures were taken.', '찍힌 사진이 없어요.'),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: SlGap.m),
            FilledButton(
              onPressed: () {
                ref.read(recorderProvider.notifier).reset();
                Navigator.of(context).pop();
              },
              child: Text(context.t('Done', '확인')),
            ),
          ],
        ),
      ),
    );
  }
}

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timelapse_core/timelapse_core.dart';
import 'package:sanglimsoft_design/sanglimsoft_design.dart';

import '../../core/app_info.dart';
import '../../core/strings.dart';
import '../../data/camera.dart';
import '../../data/providers.dart';
import '../../data/recorder.dart';
import '../../data/session.dart';
import '../capture/capture_page.dart';
import '../settings/settings_page.dart';
import '../videos/videos_page.dart';

const _intervals = [
  500, 1000, 2000, 3000, 5000, 10000, //
  15000, 30000, 60000, 120000, 300000, 600000,
];
const _minutes = [1, 5, 10, 30, 60, 120, 180, 360, 720];
const _shots = [90, 300, 900, 1800, 3600, 7200];

String lensName(BuildContext context, Lens lens, int index) {
  final side = lens.front ? context.t('Front', '전면') : context.t('Back', '후면');
  final type = switch (lens.type) {
    LensType.wide => context.t('wide', '광각'),
    LensType.ultraWide => context.t('ultra wide', '초광각'),
    LensType.telephoto => context.t('telephoto', '망원'),
    LensType.unknown => '${index + 1}',
  };
  return '$side $type';
}

String intervalName(BuildContext context, int ms) => ms < 60000
    ? '${ms == 500 ? '0.5' : ms ~/ 1000}${context.t(' s', '초')}'
    : '${ms ~/ 60000}${context.t(' min', '분')}';

/// Settings and preview before shooting.
class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage>
    with WidgetsBindingObserver {
  List<Lens> _lenses = const [];
  Lens? _lens;
  bool _ready = false;
  bool _failed = false;
  bool _away = false;
  bool _starting = false;
  int _delay = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_openPreview());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // While another page is on top, that page owns the camera.
    if (_away) return;
    if (state == AppLifecycleState.paused) {
      unawaited(ref.read(cameraProvider).close());
      setState(() => _ready = false);
    } else if (state == AppLifecycleState.resumed && !_ready) {
      unawaited(_openPreview());
      ref.invalidate(statusProvider);
    }
  }

  Future<void> _openPreview() async {
    final camera = ref.read(cameraProvider);
    try {
      if (_lenses.isEmpty) _lenses = await camera.lenses();
      _lens ??= _lenses.firstWhere(
        (l) => !l.front,
        orElse: () => _lenses.first,
      );
      await camera.open(_lens!, ref.read(settingsProvider).resolution);
      if (mounted) {
        setState(() {
          _ready = true;
          _failed = false;
        });
      }
    } on Object {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _open(Widget page) async {
    _away = true;
    await ref.read(cameraProvider).close();
    if (!mounted) return;
    setState(() => _ready = false);
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => page));
    await _returned();
  }

  Future<void> _returned() async {
    _away = false;
    if (!mounted) return;
    ref.invalidate(statusProvider);
    await _openPreview();
  }

  Future<void> _start() async {
    final lens = _lens;
    if (lens == null || _starting) return;
    // The recorder reopens the camera, so drop the old preview first.
    setState(() {
      _starting = true;
      _ready = false;
    });
    _away = true;
    final error = await ref
        .read(recorderProvider.notifier)
        .start(
          ref.read(settingsProvider),
          lens,
          delay: Duration(seconds: _delay),
        );
    if (!mounted) return;
    setState(() => _starting = false);
    if (error == null) {
      // The recorder owns the open camera now; do not close it.
      await Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => const CapturePage()));
      await _returned();
      return;
    }
    _away = false;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          error == StartError.storage
              ? context.t(
                  'Not enough free space to start.',
                  '저장공간이 부족해 시작할 수 없어요.',
                )
              : context.t('The camera could not be opened.', '카메라를 열 수 없어요.'),
        ),
      ),
    );
    await _openPreview();
  }

  void _change(CaptureSettings value) =>
      ref.read(settingsProvider.notifier).set(value);

  @override
  Widget build(BuildContext context) {
    // Also covers the saved settings arriving after the first preview.
    ref.listen(settingsProvider.select((s) => s.resolution), (_, _) {
      if (!_away) unawaited(_openPreview());
    });
    final settings = ref.watch(settingsProvider);
    final interrupted =
        ref.watch(sessionsProvider).value?.where((s) => !s.finished).length ??
        0;
    return Scaffold(
      appBar: AppBar(
        title: Text(context.t(AppInfo.nameEn, AppInfo.nameKo)),
        actions: [
          IconButton(
            tooltip: context.t('My videos', '내 영상'),
            icon: const Icon(Icons.video_library_outlined),
            onPressed: () => _open(const VideosPage()),
          ),
          IconButton(
            tooltip: context.t('Settings', '설정'),
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => _open(const SettingsPage()),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(SlGap.m),
        children: [
          if (interrupted > 0)
            Card(
              child: ListTile(
                leading: const Icon(Icons.restore),
                title: Text(
                  context.t('A recording was cut off', '중단된 촬영이 있어요'),
                ),
                subtitle: Text(
                  context.t(
                    'Continue it or save what was shot.',
                    '이어 찍거나 지금까지 분량을 저장하세요.',
                  ),
                ),
                onTap: () => _open(const VideosPage()),
              ),
            ),
          ClipRRect(
            borderRadius: slCorners,
            child: SizedBox(
              height: 240,
              child: ColoredBox(
                color: Theme.of(context).colorScheme.surfaceContainer,
                child: _failed
                    ? Center(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.all(SlGap.m),
                          child: Column(
                            children: [
                              Text(
                                context.t(
                                  'Camera unavailable. Allow camera access in system settings.',
                                  '카메라를 쓸 수 없어요. 시스템 설정에서 카메라 권한을 허용하세요.',
                                ),
                                textAlign: TextAlign.center,
                              ),
                              TextButton(
                                onPressed: _openPreview,
                                child: Text(context.t('Try again', '다시 시도')),
                              ),
                            ],
                          ),
                        ),
                      )
                    : _ready
                    ? ref.watch(cameraProvider).preview()
                    : null,
              ),
            ),
          ),
          const SizedBox(height: SlGap.m),
          _Summary(settings),
          const SizedBox(height: SlGap.m),
          if (_lenses.length > 1) ...[
            _Choices<Lens>(
              label: context.t('Camera', '카메라'),
              values: _lenses,
              selected: _lens,
              name: (l) => lensName(context, l, _lenses.indexOf(l)),
              onSelected: (l) {
                setState(() => _lens = l);
                unawaited(_openPreview());
              },
            ),
          ],
          Text(
            '${context.t('Interval', '촬영 간격')}  '
            '${intervalName(context, settings.interval.inMilliseconds)}',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          Slider(
            max: _intervals.length - 1,
            divisions: _intervals.length - 1,
            value: math
                .max(0, _intervals.indexOf(settings.interval.inMilliseconds))
                .toDouble(),
            label: intervalName(context, settings.interval.inMilliseconds),
            onChanged: (i) => _change(
              settings.copyWith(
                interval: Duration(milliseconds: _intervals[i.round()]),
              ),
            ),
          ),
          _Choices<Resolution>(
            label: context.t('Resolution', '해상도'),
            values: Resolution.values,
            selected: settings.resolution,
            name: (r) => r.label,
            onSelected: (r) => _change(settings.copyWith(resolution: r)),
          ),
          _Choices<int>(
            label: context.t(
              'Playback speed (frames per second)',
              '재생 속도(초당 장수)',
            ),
            values: const [15, 24, 30, 60],
            selected: settings.fps,
            name: (f) => '$f',
            onSelected: (f) => _change(settings.copyWith(fps: f)),
          ),
          _Choices<StopMode>(
            label: context.t('Stop', '종료 방식'),
            values: StopMode.values,
            selected: settings.stopMode,
            name: (m) => switch (m) {
              StopMode.manual => context.t('By hand', '직접'),
              StopMode.duration => context.t('After a time', '시간'),
              StopMode.shots => context.t('After shots', '장수'),
            },
            onSelected: (m) => _change(settings.copyWith(stopMode: m)),
          ),
          if (settings.stopMode == StopMode.duration)
            _Choices<int>(
              label: context.t('Shooting time', '촬영 시간'),
              values: _minutes,
              selected: settings.duration.inMinutes,
              name: (m) => _minutesName(context, m),
              onSelected: (m) =>
                  _change(settings.copyWith(duration: Duration(minutes: m))),
            ),
          if (settings.stopMode == StopMode.shots)
            _Choices<int>(
              label: context.t('Number of shots', '촬영 장수'),
              values: _shots,
              selected: settings.shots,
              name: (n) => '$n',
              onSelected: (n) => _change(settings.copyWith(shots: n)),
            ),
          _Choices<int>(
            label: context.t('Start delay', '촬영 시작 지연'),
            values: const [0, 3, 10],
            selected: _delay,
            name: (s) =>
                s == 0 ? context.t('None', '없음') : '$s${context.t(' s', '초')}',
            onSelected: (s) => setState(() => _delay = s),
          ),
          const _Estimate(),
          const SizedBox(height: SlGap.s),
          Text(
            context.t(
              'Keep this app open while shooting. The screen stays on and can be dimmed. Plug in for long sessions, and tell people who may be filmed.',
              '촬영 중에는 앱을 켜 두세요. 화면은 켜진 채 어둡게 할 수 있어요. 오래 찍을 때는 충전기를 연결하고, 찍히는 사람에게 알려 주세요.',
            ),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.all(SlGap.s),
        child: Center(
          heightFactor: 1,
          child: ActionDot(
            size: 72,
            icon: Icons.fiber_manual_record,
            tooltip: context.t('Start', '촬영 시작'),
            onPressed: _ready && !_starting ? _start : null,
          ),
        ),
      ),
    );
  }
}

String _minutesName(BuildContext context, int m) => m < 60
    ? '$m${context.t(' min', '분')}'
    : '${m ~/ 60}${context.t(' h', '시간')}';

/// The interval, and how much shooting turns into how much video.
class _Summary extends StatelessWidget {
  const _Summary(this.settings);

  final CaptureSettings settings;

  @override
  Widget build(BuildContext context) {
    final ms = settings.interval.inMilliseconds;
    final plan =
        settings.plan ??
        CapturePlan.forDuration(
          interval: settings.interval,
          shootingTime: const Duration(hours: 1),
          playbackFps: settings.fps,
        );
    final from = switch (settings.stopMode) {
      StopMode.manual => _minutesName(context, 60),
      StopMode.duration => _minutesName(context, settings.duration.inMinutes),
      StopMode.shots => '${settings.shots}${context.t(' shots', '장')}',
    };
    final seconds = (plan.videoLength.inMilliseconds / 1000).toStringAsFixed(1);
    return HeroNumber(
      ms < 60000 ? (ms == 500 ? '0.5' : '${ms ~/ 1000}') : '${ms ~/ 60000}',
      unit: ms < 60000 ? context.t('s', '초') : context.t('min', '분'),
      caption: context.t('$from → $seconds s video', '$from → $seconds초 영상'),
    );
  }
}

class _Choices<T> extends StatelessWidget {
  const _Choices({
    required this.label,
    required this.values,
    required this.selected,
    required this.name,
    required this.onSelected,
  });

  final String label;
  final List<T> values;
  final T? selected;
  final String Function(T) name;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: SlGap.s),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.titleSmall),
        Wrap(
          spacing: SlGap.s,
          children: [
            for (final value in values)
              ChoiceChip(
                label: Text(name(value)),
                selected: value == selected,
                onSelected: (_) => onSelected(value),
              ),
          ],
        ),
      ],
    ),
  );
}

/// Video length, space and battery before starting.
class _Estimate extends ConsumerWidget {
  const _Estimate();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final plan = settings.plan;
    // Without an end time the numbers are for one hour.
    final basis =
        plan ??
        CapturePlan.forDuration(
          interval: settings.interval,
          shootingTime: const Duration(hours: 1),
          playbackFps: settings.fps,
        );
    final video = estimateVideoBytes(
      videoLength: basis.videoLength,
      resolution: settings.resolution.name,
      bitrates: {for (final r in Resolution.values) r.name: r.bitrate},
    );
    // Two copies while joining, plus the pictures of one open segment.
    final frame = settings.resolution == Resolution.hd720 ? 300000 : 600000;
    final needed = video * 2 + frame * (basis.shots < 150 ? basis.shots : 150);
    final free = ref.watch(statusProvider).value?.freeBytes;
    final battery = ref
        .watch(batteryProvider)
        .value
        ?.percentFor(plan?.shootingTime ?? const Duration(hours: 1));
    Widget row(String name, String value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: SlGap.xs / 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Text(name)),
          const SizedBox(width: SlGap.s),
          Expanded(child: Text(value, textAlign: TextAlign.end)),
        ],
      ),
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(SlGap.m),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              plan == null
                  ? context.t('Estimate per hour', '1시간 기준 예상')
                  : context.t('Estimate', '예상'),
              style: Theme.of(context).textTheme.titleSmall,
            ),
            row(
              context.t('Video length', '결과 길이'),
              '${(basis.videoLength.inMilliseconds / 1000).toStringAsFixed(1)}${context.t(' s', '초')}',
            ),
            row(context.t('Shots', '장수'), '${basis.shots}'),
            row(context.t('Space needed', '필요 저장공간'), size(needed)),
            if (free != null) row(context.t('Free space', '남은 공간'), size(free)),
            row(
              context.t('Battery', '배터리'),
              battery == null
                  ? context.t('Not measured yet', '아직 측정 전')
                  : '${battery.ceil()}%',
            ),
            if (free != null && needed > free)
              Text(
                context.t(
                  'This may not fit. Shooting stops early and saves what it has.',
                  '공간이 모자랄 수 있어요. 그 전에 멈추고 찍은 분량을 저장해요.',
                ),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sanglimsoft_design/sanglimsoft_design.dart';

import '../../core/strings.dart';
import '../../data/camera.dart';
import '../../data/providers.dart';
import '../../data/recorder.dart';
import '../../data/session.dart';
import '../capture/capture_page.dart';
import 'player_page.dart';

/// Finished videos and recordings that were cut off.
class VideosPage extends ConsumerStatefulWidget {
  const VideosPage({super.key});

  @override
  ConsumerState<VideosPage> createState() => _VideosPageState();
}

class _VideosPageState extends ConsumerState<VideosPage> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() action, String? success) async {
    if (_busy) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    final container = ProviderScope.containerOf(context);
    final failure = context.t(
      'That did not work. Check free space and permissions.',
      '실패했어요. 저장공간과 권한을 확인하세요.',
    );
    var message = success;
    try {
      await action();
    } on Object {
      message = failure;
    }
    if (message != null) {
      messenger.showSnackBar(SnackBar(content: Text(message)));
    }
    container.invalidate(sessionsProvider);
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _resume(Session session) => _run(() async {
    final camera = ref.read(cameraProvider);
    final lenses = await camera.lenses();
    final Lens lens = lenses.firstWhere(
      (l) => l.id == session.lens,
      orElse: () =>
          lenses.firstWhere((l) => !l.front, orElse: () => lenses.first),
    );
    final error = await ref
        .read(recorderProvider.notifier)
        .start(session.settings, lens, resume: session);
    if (error != null) throw StateError(error.name);
    if (!mounted) return;
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const CapturePage()));
  }, null);

  Future<void> _delete(Session session) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.t('Delete this recording?', '이 촬영을 지울까요?')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.t('Cancel', '취소')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.t('Delete', '삭제')),
          ),
        ],
      ),
    );
    if (yes != true) return;
    await _run(() async {
      await (await ref.read(storeProvider.future)).delete(session);
    }, null);
  }

  @override
  Widget build(BuildContext context) {
    final sessions = ref.watch(sessionsProvider);
    // Leaving while a video is being made would allow a second run on it.
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(title: Text(context.t('My videos', '내 영상'))),
        body: Column(
          children: [
            if (_busy) const LinearProgressIndicator(),
            Expanded(
              child: sessions.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (_, _) => Center(
                  child: Text(
                    context.t('Could not read your videos.', '영상 목록을 읽지 못했어요.'),
                  ),
                ),
                data: (list) => list.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(SlGap.l),
                          child: Text(
                            context.t(
                              'No videos yet. Start a time lapse to see it here.',
                              '아직 영상이 없어요. 타임랩스를 찍으면 여기에 모여요.',
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.all(SlGap.m),
                        itemCount: list.length,
                        separatorBuilder: (_, _) =>
                            const SizedBox(height: SlGap.s),
                        itemBuilder: (_, i) => _card(list[i]),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _card(Session session) {
    final date = MaterialLocalizations.of(context)
        .formatMediumDate(session.manifest.createdAt.toLocal());
    final time = TimeOfDay.fromDateTime(session.manifest.createdAt.toLocal())
        .format(context);
    final seconds = (session.videoLength.inMilliseconds / 1000).toStringAsFixed(
      1,
    );
    Widget button(IconData icon, String label, VoidCallback onPressed) =>
        TextButton.icon(
          onPressed: _busy ? null : onPressed,
          icon: Icon(icon),
          label: Text(label),
        );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(SlGap.m),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('$date $time', style: Theme.of(context).textTheme.titleMedium),
            Text(
              session.finished
                  ? '$seconds${context.t(' s', '초')} · ${session.shots}${context.t(' shots', '장')} · ${session.settings.resolution.label}'
                  : context.t(
                      'Cut off. The pictures are kept.',
                      '중단된 촬영이에요. 찍은 사진은 남아 있어요.',
                    ),
            ),
            Wrap(
              children: [
                if (session.finished) ...[
                  button(Icons.play_arrow, context.t('Play', '재생'), () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => PlayerPage(file: session.video),
                      ),
                    );
                  }),
                  button(
                    Icons.download,
                    context.t('Save to gallery', '갤러리에 저장'),
                    () => _run(
                      () => ref
                          .read(deviceProvider)
                          .saveToGallery(session.video.path),
                      context.t('Saved to the gallery.', '갤러리에 저장했어요.'),
                    ),
                  ),
                  button(Icons.share, context.t('Share', '공유'), () {
                    final box = context.findRenderObject() as RenderBox?;
                    _run(
                      () => ref
                          .read(deviceProvider)
                          .share(
                            session.video.path,
                            origin: box == null
                                ? null
                                : box.localToGlobal(Offset.zero) & box.size,
                          ),
                      null,
                    );
                  }),
                ] else ...[
                  button(
                    Icons.fiber_manual_record,
                    context.t('Continue', '이어 찍기'),
                    () => _resume(session),
                  ),
                  button(
                    Icons.check,
                    context.t('Save what was shot', '지금까지 저장'),
                    () => _run(() async {
                      final store = await ref.read(storeProvider.future);
                      await store.finish(session);
                    }, null),
                  ),
                ],
                button(
                  Icons.delete_outline,
                  context.t('Delete', '삭제'),
                  () => _delete(session),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../../core/strings.dart';

/// Plays one finished video.
class PlayerPage extends StatefulWidget {
  const PlayerPage({super.key, required this.file});

  final File file;

  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage> {
  late final VideoPlayerController _controller = VideoPlayerController.file(
    widget.file,
  );
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      await _controller.initialize();
      await _controller.setLooping(true);
      await _controller.play();
    } on Object {
      _failed = true;
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    unawaited(_controller.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.t('Play', '재생'))),
    body: Center(
      child: _failed
          ? Text(context.t('This video cannot be played.', '재생할 수 없는 영상이에요.'))
          : !_controller.value.isInitialized
          ? const CircularProgressIndicator()
          : GestureDetector(
              onTap: () => setState(() {
                unawaited(
                  _controller.value.isPlaying
                      ? _controller.pause()
                      : _controller.play(),
                );
              }),
              child: AspectRatio(
                aspectRatio: _controller.value.aspectRatio,
                child: VideoPlayer(_controller),
              ),
            ),
    ),
  );
}

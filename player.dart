// Video and music player.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'settings.dart';

class Clip {
  Clip(this.name, this.path);
  final String name;
  final Future<String?> Function() path;
}

void play(BuildContext context, List<Clip> clips, [int index = 0]) {
  Navigator.push(context,
      MaterialPageRoute<void>(builder: (_) => PlayerPage(clips: clips, index: index)));
}

class PlayerPage extends StatefulWidget {
  const PlayerPage({super.key, required this.clips, required this.index});
  final List<Clip> clips;
  final int index;
  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage> {
  final player = Player();
  late final controller = VideoController(player);
  final subs = <StreamSubscription<dynamic>>[];
  late int index = widget.index;
  String? path;
  String? error;

  @override
  void initState() {
    super.initState();
    subs.add(player.stream.position.listen((p) {
      final current = path;
      if (current != null && p.inSeconds > 0) {
        settings.positions[current] = p.inMilliseconds;
      }
    }));
    subs.add(player.stream.completed.listen((done) {
      if (!done) return;
      settings.positions.remove(path);
      path = null;
      if (settings.autoNext && index < widget.clips.length - 1) open(index + 1);
    }));
    open(index);
  }

  Future<void> open(int i) async {
    path = null;
    setState(() {
      index = i;
      error = null;
    });
    final found = await widget.clips[i].path();
    if (!mounted || i != index) return;
    if (found == null) {
      setState(() => error = 'Cannot open this file');
      return;
    }
    final saved = settings.resume ? settings.positions[found] : null;
    await player.open(Media(found,
        start: saved == null ? null : Duration(milliseconds: saved)));
    await player.setRate(settings.speed);
    path = found;
    settings.lastPath = found;
  }

  @override
  void dispose() {
    for (final sub in subs) {
      sub.cancel();
    }
    player.dispose();
    settings.save();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const controls = MaterialVideoControlsThemeData(
      volumeGesture: true,
      brightnessGesture: true,
      seekGesture: true,
    );
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: Text(widget.clips[index].name),
        actions: [
          IconButton(
            icon: const Icon(Icons.skip_previous),
            onPressed: index > 0 ? () => open(index - 1) : null,
          ),
          IconButton(
            icon: const Icon(Icons.skip_next),
            onPressed: index < widget.clips.length - 1 ? () => open(index + 1) : null,
          ),
          PopupMenuButton<double>(
            icon: const Icon(Icons.speed),
            initialValue: settings.speed,
            onSelected: (value) {
              setState(() => settings.speed = value);
              player.setRate(value);
            },
            itemBuilder: (_) => [
              for (final s in [0.5, 0.75, 1.0, 1.25, 1.5, 2.0])
                PopupMenuItem(value: s, child: Text('${s}x')),
            ],
          ),
        ],
      ),
      body: error != null
          ? Center(child: Text(error!, style: const TextStyle(color: Colors.white)))
          : MaterialVideoControlsTheme(
              normal: controls,
              fullscreen: controls,
              child: Center(child: Video(controller: controller)),
            ),
    );
  }
}

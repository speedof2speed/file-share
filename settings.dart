// Saved settings: theme, player options and where each video stopped.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

const themeColors = [Colors.teal, Colors.blue, Colors.deepPurple, Colors.orange, Colors.pink];

class Settings extends ChangeNotifier {
  int color = 0;
  bool dark = true;
  bool resume = true;
  bool autoNext = true;
  double speed = 1.0;
  final positions = <String, int>{}; // path -> milliseconds
  String? lastPath;

  Future<File> file() async => File(
      '${(await getApplicationSupportDirectory()).path}${Platform.pathSeparator}settings.json');

  Future<void> load() async {
    try {
      final j = jsonDecode(await (await file()).readAsString()) as Map<String, dynamic>;
      color = (j['color'] as int? ?? 0).clamp(0, themeColors.length - 1);
      dark = j['dark'] as bool? ?? true;
      resume = j['resume'] as bool? ?? true;
      autoNext = j['autoNext'] as bool? ?? true;
      speed = (j['speed'] as num? ?? 1).toDouble();
      lastPath = j['lastPath'] as String?;
      (j['positions'] as Map<String, dynamic>? ?? {})
          .forEach((key, value) => positions[key] = value as int);
    } catch (_) {
      // First start
    }
    notifyListeners();
  }

  Future<void> save() async {
    notifyListeners();
    try {
      await (await file()).writeAsString(jsonEncode({
        'color': color,
        'dark': dark,
        'resume': resume,
        'autoNext': autoNext,
        'speed': speed,
        'lastPath': lastPath,
        'positions': positions,
      }));
    } catch (_) {}
  }
}

final settings = Settings();

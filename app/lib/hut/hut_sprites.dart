// 立绘与表情：按「说话人 + 情绪」取图，界面不用自己判断。
//
// 包内约定：
//   assets/hut/sprites/<npc>/manifest.json
//   assets/hut/sprites/<npc>/*.png
// 缺图不报错：回退到 default，再缺就返回 null（舞台留空）。

import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

class HutMood {
  const HutMood({required this.file, this.track = 0});
  final String file;
  final int track;
}

class HutSpriteBook {
  HutSpriteBook({
    required this.npc,
    required this.baseDir,
    required this.defaultMood,
    required this.moods,
    this.scale = 1.0,
  });

  final String npc;
  final String baseDir;
  final String defaultMood;
  final Map<String, HutMood> moods;
  final double scale;

  /// 情绪名 → 资源路径；缺就回退 default，再缺返回 null。
  String? assetFor(String? mood) {
    final m = (mood == null || mood.isEmpty) ? defaultMood : mood;
    final hit = moods[m] ?? moods[defaultMood];
    if (hit == null) return null;
    return '$baseDir/${hit.file}';
  }

  bool has(String mood) => moods.containsKey(mood);

  static Future<HutSpriteBook?> load(String npc) async {
    final dir = 'assets/hut/sprites/$npc';
    try {
      final raw = await rootBundle.loadString('$dir/manifest.json');
      final m = jsonDecode(raw) as Map<String, Object?>;
      final moods = <String, HutMood>{};
      (m['moods'] as Map?)?.forEach((k, v) {
        if (v is Map) {
          moods['$k'] = HutMood(
            file: '${v['file']}',
            track: (v['track'] as int?) ?? 0,
          );
        }
      });
      return HutSpriteBook(
        npc: npc,
        baseDir: dir,
        defaultMood: '${m['default'] ?? '平静'}',
        moods: moods,
        scale: ((m['scale'] as num?) ?? 1.0).toDouble(),
      );
    } catch (_) {
      // 没有立绘的角色包：返回 null，舞台自己留白。
      return null;
    }
  }
}

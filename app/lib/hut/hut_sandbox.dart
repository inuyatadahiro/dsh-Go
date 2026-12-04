// 每个 NPC 一个沙盒：独立的状态、独立的上下文、独立的存档键。
//
// 目的：多个 NPC 的故事不串味。引擎只把「这一轮该给谁、给他什么」交给 AI，
// 别的 NPC 说过什么、好感多少、到了第几天，AI 一概拿不到。

import 'dart:collection';

import 'hut_engine.dart';

/// 一条上下文：谁说的、说了什么。只保留最近 [capacity] 条。
class HutLine {
  const HutLine({required this.speaker, required this.text, required this.day});
  final String speaker; // 'npc' | 'player' | 'stage'
  final String text;
  final int day;

  Map<String, Object?> toJson() => {'s': speaker, 't': text, 'd': day};
  static HutLine fromJson(Map<String, Object?> m) =>
      HutLine(speaker: '${m['s']}', text: '${m['t']}', day: m['d'] as int);
}

class HutSandbox {
  HutSandbox({
    required this.npcId,
    required this.persona,
    required this.engine,
    List<HutLine>? lines,
    this.location = '社宅',
    this.time = 'morning',
  }) : _lines = ListQueue<HutLine>.from(lines ?? const []);

  static const capacity = 24;

  final String npcId;
  final String persona;
  final HutEngine engine;

  String location;
  String time;

  final ListQueue<HutLine> _lines;

  List<HutLine> get lines => List.unmodifiable(_lines);

  /// 只有这一份会被交给模型：本沙盒自己的最近几轮。
  void push(HutLine line) {
    _lines.addLast(line);
    while (_lines.length > capacity) {
      _lines.removeFirst();
    }
  }

  void clear() => _lines.clear();

  /// 关系档位（由引擎数值推出，AI 只看到档位，看不到数值）。
  String get tier {
    final v = engine.state.resources['好感'] ?? 0;
    if (v >= 80) return 'close';
    if (v >= 50) return 'warm';
    if (v >= 20) return 'polite';
    return 'distant';
  }

  Map<String, Object?> toJson() => {
        'npc': npcId,
        'location': location,
        'time': time,
        'lines': [for (final l in _lines) l.toJson()],
      };
}

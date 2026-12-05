// 每个 NPC 一个沙盒：独立的状态、独立的上下文、独立的存档键。
//
// 目的：多个 NPC 的故事不串味。引擎只把「这一轮该给谁、给他什么」交给 AI，
// 别的 NPC 说过什么、好感多少、到了第几天，AI 一概拿不到。

import 'dart:collection';

import 'hut_engine.dart';
import 'hut_line.dart';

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
    HutChatThread? chat,
  })  : _lines = ListQueue<HutLine>.from(lines ?? const []),
        chat = chat ?? HutChatThread();

  static const capacity = 24;

  final String npcId;
  final String persona;
  final HutEngine engine;

  /// 他的 LINE 会话：只属于这个沙盒，别的 NPC 看不到。
  final HutChatThread chat;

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

  void clear() {
    _lines.clear();
    chat.clear();
  }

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
        'chat': chat.toJson(),
      };
}

/// 公共场景：在场者共享的那一层。
/// 引擎持有，所有 NPC 都能看到；但里面不含任何人的私有数值。
class HutPublicScene {
  HutPublicScene({
    required this.location,
    required this.time,
    List<String>? cast,
  }) : cast = List<String>.from(cast ?? const []);

  static const recentCap = 16;

  String location;
  String time;
  List<String> cast;

  final ListQueue<HutLine> _recent = ListQueue<HutLine>();

  /// 当前该谁说话。由引擎轮转，不由模型决定。
  String? speaker;

  List<HutLine> get recent => List.unmodifiable(_recent);

  void push(HutLine line) {
    _recent.addLast(line);
    while (_recent.length > recentCap) {
      _recent.removeFirst();
    }
  }

  /// 把发言权交给下一位在场者。
  void rotate() {
    if (cast.isEmpty) {
      speaker = null;
      return;
    }
    final i = speaker == null ? -1 : cast.indexOf(speaker!);
    speaker = cast[(i + 1) % cast.length];
  }

  void setCast(List<String> next) {
    cast = List<String>.from(next);
    if (speaker != null && !cast.contains(speaker)) {
      speaker = cast.isEmpty ? null : cast.first;
    }
  }

  void clear() => _recent.clear();

  Map<String, Object?> toJson() => {
        'location': location,
        'time': time,
        'cast': cast,
        'speaker': speaker,
        'recent': [for (final l in _recent) l.toJson()],
      };
}

/// 输出校验：模型偶尔会替别人说话。出现别的角色名开头的句子就截断。
String sanitizeNpcLine(String raw, List<String> others) {
  var text = raw.trim();
  for (final name in others) {
    if (name.isEmpty) continue;
    for (final sep in const [':', '：', '「']) {
      final idx = text.indexOf('$name$sep');
      if (idx == 0) return '';
      if (idx > 0) {
        text = text.substring(0, idx).trim();
      }
    }
  }
  return text;
}

// 小屋的引擎包装：持有 HutEngine、读写存档、把一帧状态交给界面。
//
// 界面只读这里给出的 HutSnapshot；推进剧情的只有 pick / timeout 两个入口，
// 玩家自由对话走 insertTalk，不推进、不改数值。


import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'engine/model.dart';
import 'hut_engine.dart';

class HutSnapshot {
  const HutSnapshot({
    required this.day,
    required this.totalDays,
    required this.phase,
    this.speaker,
    this.line,
    this.stage,
    this.mood,
    this.choices = const [],
    this.urgent = false,
    this.resources = const {},
  });

  final int day;
  final int totalDays;
  final HutPhase phase;
  final String? speaker;
  final String? line;
  final String? stage;
  final String? mood;
  final List<String> choices;
  final bool urgent;
  final Map<String, int> resources;

  bool get needsChoice => phase == HutPhase.choice || phase == HutPhase.timedChoice;
  bool get isUrgent => phase == HutPhase.timedChoice;
  bool get isNarration => phase == HutPhase.narration;
}

class HutRoomState {
  const HutRoomState({this.snapshot, this.ready = false, this.error});

  final HutSnapshot? snapshot;
  final bool ready;
  final String? error;
}

class HutRoomController extends Notifier<HutRoomState> {
  static const _saveKey = 'hut_save_bunji';
  static const _packId = 'bunji';

  HutEngine? _engine;
  final List<String> _talkLog = [];

  @override
  HutRoomState build() => const HutRoomState();

  bool get active => _engine != null;

  /// 载入规则包并恢复存档；[locale] 是界面语言。
  Future<void> start(String rulesYaml, {String locale = 'zh'}) async {
    try {
      final rules = loadRules(rulesYaml);
      HutState hut = HutState(
        day: 1,
        resources: {for (final e in rules.resources.entries) e.key: e.value.init},
        flags: {},
        intimacy: 0,
        unlocked: {},
        done: {},
        cast: const ['bunji'],
        time: 'morning',
      );
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_saveKey);
      if (raw != null) {
        hut = HutEngineSave.decode(raw, rules).state;
      }
      final engine = HutEngine(rules: rules, state: hut, locale: locale);
      _engine = engine;
      final turn = engine.start();
      _publish(engine, turn, rules);
    } catch (err) {
      state = HutRoomState(error: '$err');
    }
  }

  /// 玩家点了第 [index] 个选项。
  Future<void> pick(int index) async {
    final e = _engine;
    if (e == null) return;
    try {
      final turn = e.choose(index);
      _publish(e, turn, e.rules);
      await _save();
    } catch (err) {
      state = HutRoomState(snapshot: state.snapshot, ready: true, error: '$err');
    }
  }

  /// 紧急倒计时到点：随机选一个，结果写进存档。
  Future<void> timeout() async {
    final e = _engine;
    if (e == null || !(state.snapshot?.isUrgent ?? false)) return;
    final turn = e.timeoutPick();
    _publish(e, turn, e.rules);
    await _save();
  }

  /// 玩家插话：只记进上下文，不推进剧情、不改数值。
  void insertTalk(String text) {
    final t = text.trim();
    if (t.isEmpty) return;
    _talkLog.add(t);
    if (_talkLog.length > 20) _talkLog.removeAt(0);
  }

  List<String> get talkLog => List.unmodifiable(_talkLog);

  /// 推进到下一天。
  Future<void> nextDay() async {
    final e = _engine;
    if (e == null || (state.snapshot?.needsChoice ?? false)) return;
    final turn = e.nextDay();
    _publish(e, turn, e.rules);
    await _save();
  }

  void _publish(HutEngine e, HutTurn turn, HutRules rules) {
    final s = e.state;
    state = HutRoomState(
      ready: true,
      snapshot: HutSnapshot(
        day: s.day,
        totalDays: rules.days,
        phase: turn.phase,
        speaker: turn.speaker,
        line: turn.fixedLine ?? turn.lineHint,
        stage: turn.stage,
        mood: turn.mood,
        choices: [for (final c in turn.choices) c.text.resolve(e.locale, fallback: rules.defaultLocale)],
        urgent: turn.phase == HutPhase.timedChoice,
        resources: Map<String, int>.from(s.resources),
      ),
    );
  }

  Future<void> _save() async {
    final e = _engine;
    if (e == null) return;
    final prefs = await SharedPreferences.getInstance();
    final save = HutEngineSave(
      packId: _packId,
      rulesId: e.rules.id,
      rulesVersion: e.rules.version,
      state: e.state,
      log: _talkLog,
    );
    await prefs.setString(_saveKey, encodeSave(save));
  }

  /// 清空存档（调试用）。
  Future<void> reset() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_saveKey);
    _engine = null;
    state = const HutRoomState();
  }
}

final hutRoomProvider =
    NotifierProvider<HutRoomController, HutRoomState>(HutRoomController.new);

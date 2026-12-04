/// 伙伴小屋引擎：五态状态机。
///
///   freeTalk ──事件触发──> choice ──选择──> transition ──> freeTalk
///                            │
///                       紧急事件
///                            ▼
///                     timedChoice（30 秒，超时随机）
///
/// 角色不在场时切 narration：不调用模型，旁白由规则包模板生成。
library;

import 'dart:math';

import 'engine/condition.dart';
import 'engine/hut_l10n.dart';
import 'engine/loader.dart';
import 'engine/model.dart';

export 'engine/condition.dart' show HutState;
export 'engine/loader.dart' show loadRules, HutRulesException;
export 'engine/model.dart';
export 'engine/save.dart';

enum HutPhase { freeTalk, choice, timedChoice, transition, narration }

class HutTurn {
  HutTurn({
    required this.phase,
    this.event,
    this.scene,
    this.choices = const [],
    this.stage,
    this.speaker,
    this.lineHint,
    this.fixedLine,
    this.mood,
    this.deadlineMs,
  });

  final HutPhase phase;
  final HutEvent? event;
  final HutScene? scene;
  final List<HutChoice> choices;
  final String? stage;
  final String? speaker;
  final String? lineHint;
  final String? fixedLine;
  final String? mood;

  /// 仅 timedChoice：从这一刻起多少毫秒内不选就随机。
  final int? deadlineMs;
}

class HutEngine {
  HutEngine({
    required this.rules,
    required HutState state,
    Random? random,
    this.locale = 'zh',
  })  : _state = state,
        _random = random ?? Random(0);

  /// 当前界面语言；规则包里没有这个语种时按 rules.defaultLocale 回退。
  final String locale;

  String? _t(LocalizedText? t) {
    if (t == null || t.isEmpty) return null;
    final s = t.resolve(locale, fallback: rules.defaultLocale);
    return s.isEmpty ? null : s;
  }

  final HutRules rules;
  final HutState _state;
  final Random _random;

  HutState get state => _state;

  static const urgentWindowMs = 30000;

  /// 一天的三个时段。等待一次走一格，走到头就是第二天。
  static const slots = ['morning', 'noon', 'night'];

  /// 当前等待中的事件（choice / timedChoice 时非空）。
  HutEvent? _pending;

  HutTurn start() => _enterFreeTalk();

  /// 玩家一个人待着：时间走一格。到 night 之后自动进入下一天。
  HutTurn advanceTime() {
    final i = slots.indexOf(_state.time);
    if (i < 0 || i >= slots.length - 1) {
      return nextDay();
    }
    _state.time = slots[i + 1];
    return _enterFreeTalk();
  }

  /// 现在能不能「等待」：只有没人跟你说话的时候。
  bool get canWait => _pending == null;

  /// 玩家推进一天。
  HutTurn nextDay() {
    _state.day = min(_state.day + 1, rules.days);
    return _enterFreeTalk();
  }

  HutTurn _enterFreeTalk() {
    _pending = null;
    _refreshCast();
    final e = _firstTriggerable();
    if (e != null) {
      _pending = e;
      final scene = e.scenes.isEmpty ? null : e.scenes.first;
      final phase = e.urgent ? HutPhase.timedChoice : HutPhase.choice;
      return HutTurn(
        phase: phase,
        event: e,
        scene: scene,
        choices: _availableChoices(scene),
        stage: _t(scene?.stage),
        speaker: _state.cast.isEmpty ? null : _state.cast.first,
        lineHint: _t(scene?.lineHint),
        fixedLine: _t(scene?.line),
        mood: _t(scene?.mood),
        deadlineMs: e.urgent ? urgentWindowMs : null,
      );
    }
    if (_state.cast.isEmpty) {
      return HutTurn(
        phase: HutPhase.narration,
        stage: _stageFor(),
      );
    }
    return HutTurn(
      phase: HutPhase.freeTalk,
      speaker: _state.cast.first,
      stage: _stageFor(),
    );
  }

  /// 玩家选了第 [index] 个选项。
  HutTurn choose(int index) {
    final e = _pending;
    if (e == null) throw StateError('当前没有等待中的选项');
    final scene = e.scenes.isEmpty ? null : e.scenes.first;
    final choices = _availableChoices(scene);
    if (index < 0 || index >= choices.length) {
      throw RangeError('选项下标越界');
    }
    final picked = choices[index];
    applyEffects(picked.effects, _state, rules);
    if (e.once) {
      _state.done.add(e.id);
    }
    // 跳到下一场景（同事件内）。
    final next = _sceneById(picked.next, e);
    if (next != null) {
      _pending = e;
      return HutTurn(
        phase: HutPhase.choice,
        event: e,
        scene: next,
        choices: _availableChoices(next),
        stage: _t(next.stage),
        speaker: _state.cast.isEmpty ? null : _state.cast.first,
        lineHint: _t(next.lineHint),
        fixedLine: _t(next.line),
        mood: _t(next.mood),
      );
    }
    _pending = null;
    return HutTurn(phase: HutPhase.transition);
  }

  /// 紧急选项超时：按种子随机选一个，并把结果写进存档。
  HutTurn timeoutPick() {
    final e = _pending;
    if (e == null) throw StateError('当前没有等待中的选项');
    final scene = e.scenes.isEmpty ? null : e.scenes.first;
    final choices = _availableChoices(scene);
    if (choices.isEmpty) return HutTurn(phase: HutPhase.transition);
    final picked = _random.nextInt(choices.length);
    final turn = choose(picked);
    _lastTimeout = TimeoutRecord(
      node: e.id,
      seed: _random.nextInt(1 << 30),
      picked: picked,
    );
    return turn;
  }

  TimeoutRecord? _lastTimeout;
  TimeoutRecord? get lastTimeout => _lastTimeout;

  List<HutChoice> _availableChoices(HutScene? scene) {
    if (scene == null) return const [];
    return scene.choices.where((c) => evalAll(c.requires, _state)).toList();
  }

  HutScene? _sceneById(String? id, HutEvent e) {
    if (id == null) return null;
    for (final s in e.scenes) {
      if (s.id == id) return s;
    }
    return null;
  }

  HutEvent? _firstTriggerable() {
    for (final e in rules.events) {
      if (e.once && _state.done.contains(e.id)) continue;
      if (e.when.isEmpty) continue;
      if (!evalAll(e.when, _state)) continue;
      if (!evalAll(e.requires, _state)) continue;
      return e;
    }
    return null;
  }

  void _refreshCast() {
    // 规则包用 cast 条件表达在场；这里只做最简实现：
    // 有 cast 定义时保持一致，否则默认为空（narration）。
    if (_state.cast.isEmpty) return;
  }

  String? _stageFor() {
    for (final t in rules.stageTemplates) {
      if (evalAll(t.when, _state)) {
        final raw = t.text.resolve(locale, fallback: rules.defaultLocale);
        if (raw.isEmpty) continue;
        return raw
            .replaceAll('{日}', '${_state.day}')
            .replaceAll('{时间}', _state.time)
            .replaceAll('{day}', '${_state.day}')
            .replaceAll('{time}', _state.time)
            .replaceAll('{cast}', _state.cast.join('、'))
            .replaceAll('{在场}', _state.cast.join('、'));
      }
    }
    return null;
  }
}

class TimeoutRecord {
  TimeoutRecord({required this.node, required this.seed, required this.picked});
  final String node;
  final int seed;
  final int picked;

  Map<String, Object?> toJson() =>
      {'node': node, 'seed': seed, 'picked': picked, 'timeout': true};
}

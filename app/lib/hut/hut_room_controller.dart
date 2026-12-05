// 小屋的引擎包装：多 NPC 沙盒、存档、一帧状态。
//
// 铁律：
//   · 数值（好感/体力/亲密）只由引擎改，AI 摸不到
//   · 每个 NPC 一个沙盒，上下文互不可见
//   · 玩家自由对话只进本沙盒的上下文，不推进剧情、不改数值
//   · 结束（死亡/坏结局）→ 清空所有沙盒与存档

import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'engine/model.dart';
import 'hut_engine.dart';
import 'hut_sandbox.dart';
import 'hut_sprites.dart';

class HutSnapshot {
  const HutSnapshot({
    required this.npcId,
    required this.day,
    required this.totalDays,
    required this.phase,
    required this.persona,
    this.line,
    this.stage,
    this.mood,
    this.choices = const [],
    this.tier = 'distant',
    this.location = '',
    this.time = 'morning',
    this.resources = const {},
    this.context = const [],
    this.sceneRecent = const [],
    this.cast = const [],
    this.speaker,
    this.spriteAsset,
    this.transitionSeq = 0,
  });

  final String npcId;
  final int day;
  final int totalDays;
  final HutPhase phase;
  final String persona;
  final String? line;
  final String? stage;
  final String? mood;
  final List<String> choices;
  final String tier;
  final String location;

  /// morning / noon / night
  final String time;
  final Map<String, int> resources;

  /// 只含本沙盒的上下文，交给模型时不会带上别的 NPC。
  final List<HutLine> context;

  /// 公共场景：所有在场者共享的那一层（不含任何人的私有数值）。
  final List<HutLine> sceneRecent;
  final List<String> cast;

  /// 这一轮该谁说话，引擎轮转决定。
  final String? speaker;

  /// 当前说话人的立绘资源（缺图时为 null，舞台留白）。
  final String? spriteAsset;

  /// 事件结束的次数：每次 +1，UI 用它做一次换场黑场淡入（掩盖状态切换）。
  final int transitionSeq;

  bool get needsChoice => phase == HutPhase.choice || phase == HutPhase.timedChoice;
  bool get isUrgent => phase == HutPhase.timedChoice;
  bool get isNarration => phase == HutPhase.narration;
}

class HutRoomState {
  const HutRoomState({
    this.snapshot,
    this.ready = false,
    this.error,
    this.npcIds = const [],
    this.activeNpc,
  });

  final HutSnapshot? snapshot;
  final bool ready;
  final String? error;
  final List<String> npcIds;
  final String? activeNpc;
}

class HutRoomController extends Notifier<HutRoomState> {
  static const _keyPrefix = 'hut_save_';

  final Map<String, HutSandbox> _boxes = {};
  HutPublicScene? _scene;
  final Map<String, HutSpriteBook?> _books = {};
  String? _active;
  String _packId = 'hut';
  int _transitionSeq = 0;

  @override
  HutRoomState build() => const HutRoomState();

  bool get active => _active != null;
  String? get activeNpc => _active;
  HutSandbox? get box => _active == null ? null : _boxes[_active];

  String _key(String npc) => '$_keyPrefix${_packId}_$npc';

  /// 从随包资源载入：manifest → 规则 → 每个 NPC 的人设。
  Future<void> startBundled({String locale = 'zh'}) async {
    try {
      final manifestRaw = await rootBundle.loadString('assets/hut/manifest.json');
      final manifest = jsonDecode(manifestRaw) as Map<String, Object?>;
      _packId = '${manifest['pack'] ?? 'hut'}';
      final rulesYaml = await rootBundle.loadString('assets/hut/${manifest['rules']}');
      final rules = loadRules(rulesYaml);
      final npcs = (manifest['npcs'] as List).cast<Map<String, Object?>>();
      final prefs = await SharedPreferences.getInstance();

      _boxes.clear();
      for (final n in npcs) {
        final id = '${n['id']}';
        final persona = await rootBundle.loadString('assets/hut/${n['persona']}');
        var hut = HutState(
          day: 1,
          resources: {for (final e in rules.resources.entries) e.key: e.value.init},
          flags: {},
          intimacy: 0,
          unlocked: {},
          done: {},
          cast: [id],
          time: 'morning',
        );
        final raw = prefs.getString(_key(id));
        HutEngineSave? restored;
        if (raw != null) {
          restored = HutEngineSave.decode(raw, rules);
          hut = restored.state;
        }
        _books[id] = await HutSpriteBook.load(id);
        final engine = HutEngine(rules: rules, state: hut, locale: locale);
        // 恢复「进行到哪个事件的哪个场景」，否则重启必回事件开头。
        if (restored != null) {
          engine.restorePointer(restored.pendingEvent, restored.currentScene);
        }
        _boxes[id] = HutSandbox(
          npcId: id,
          persona: persona,
          engine: engine,
        );
      }
      _active = npcs.isEmpty ? null : '${npcs.first['id']}';
      _scene = HutPublicScene(
        location: '社宅',
        time: 'morning',
        cast: [for (final n in npcs) '${n['id']}'],
      )..speaker = _active;
      _publish(_boxes[_active]!.engine.start());
    } catch (e) {
      state = HutRoomState(error: '$e');
    }
  }

  /// 切到另一个 NPC：只是换沙盒，不共享任何上下文。
  void switchTo(String npcId) {
    final b = _boxes[npcId];
    if (b == null || npcId == _active) return;
    _active = npcId;
    _publish(b.engine.start());
  }

  /// transition 是瞬时态：事件一结束就直接进入下一帧 freeTalk，
  /// 不把玩家晾在一个没有任何入口的中间态（旧行为只能杀进程）。
  HutTurn _settle(HutEngine engine, HutTurn turn) {
    if (turn.phase != HutPhase.transition) return turn;
    _transitionSeq++;
    return engine.start();
  }

  Future<void> pick(int index) async {
    final b = box;
    if (b == null) return;
    final turn = _settle(b.engine, b.engine.choose(index));
    _publish(turn);
    _scene?.rotate();
    await _save();
  }

  Future<void> timeout() async {
    final b = box;
    if (b == null || !(state.snapshot?.isUrgent ?? false)) return;
    _publish(_settle(b.engine, b.engine.timeoutPick()));
    await _save();
  }

  /// 玩家插话：只进本沙盒上下文。
  void insertTalk(String text) {
    final b = box;
    final t = text.trim();
    if (b == null || t.isEmpty) return;
    final line = HutLine(speaker: 'player', text: t, day: b.engine.state.day);
    // 公共场景记一笔（在场者都看得到），但不进任何人的私有记忆。
    _scene?.push(line);
  }

  /// 模型输出过一遍校验：替别人说话的句子被截掉。
  String guardNpcLine(String raw) {
    final others = [
      for (final id in _boxes.keys)
        if (id != _active) id,
    ];
    return sanitizeNpcLine(raw, others);
  }

  /// 第二个人登场前先备好他的第一句（规则包直出，不经模型）。
  String? prefetchGreeting(String npcId) {
    final b = _boxes[npcId];
    if (b == null) return null;
    final turn = b.engine.start();
    return turn.fixedLine ?? turn.lineHint;
  }

  /// 一个人待着：每点一次「……」时间走一格，三格一天。
  Future<void> wait() async {
    final b = box;
    if (b == null || !(b.engine.canWait)) return;
    _publish(b.engine.advanceTime());
    await _save();
  }

  Future<void> nextDay() async {
    final b = box;
    if (b == null || (state.snapshot?.needsChoice ?? false)) return;
    _publish(b.engine.nextDay());
    await _save();
  }

  /// 一局结束（死亡 / 坏结局 / 玩家主动重开）：清空所有沙盒与存档。
  Future<void> endRun({bool wipeSaves = true}) async {
    final prefs = await SharedPreferences.getInstance();
    if (wipeSaves) {
      for (final id in _boxes.keys) {
        await prefs.remove(_key(id));
      }
    }
    for (final b in _boxes.values) {
      b.clear();
    }
    _scene?.clear();
    _scene = null;
    _boxes.clear();
    _active = null;
    state = const HutRoomState();
  }

  void _publish(HutTurn turn) {
    final b = box;
    if (b == null) return;
    final e = b.engine;
    final s = e.state;
    if (_scene != null) _scene!.time = s.time;
    state = HutRoomState(
      ready: true,
      npcIds: _boxes.keys.toList(),
      activeNpc: b.npcId,
      snapshot: HutSnapshot(
        npcId: b.npcId,
        day: s.day,
        totalDays: e.rules.days,
        phase: turn.phase,
        persona: b.persona,
        line: turn.fixedLine ?? turn.lineHint,
        stage: turn.stage,
        mood: turn.mood,
        choices: [
          for (final c in turn.choices)
            c.text.resolve(e.locale, fallback: e.rules.defaultLocale),
        ],
        tier: b.tier,
        location: b.location,
        time: s.time,
        resources: Map<String, int>.from(s.resources),
        context: b.lines,
        sceneRecent: _scene?.recent ?? const [],
        cast: _scene?.cast ?? const [],
        speaker: _scene?.speaker ?? b.npcId,
        spriteAsset: _books[b.npcId]?.assetFor(turn.mood),
        transitionSeq: _transitionSeq,
      ),
    );
  }

  Future<void> _save() async {
    final b = box;
    if (b == null) return;
    final prefs = await SharedPreferences.getInstance();
    final save = HutEngineSave(
      packId: _packId,
      rulesId: b.engine.rules.id,
      rulesVersion: b.engine.rules.version,
      state: b.engine.state,
      pendingEvent: b.engine.pendingEventId,
      currentScene: b.engine.currentSceneId,
    );
    await prefs.setString(_key(b.npcId), encodeSave(save));
  }
}

final hutRoomProvider =
    NotifierProvider<HutRoomController, HutRoomState>(HutRoomController.new);

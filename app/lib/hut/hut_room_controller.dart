// 小屋的引擎包装：多 NPC 沙盒、存档、一帧状态。
//
// 铁律：
//   · 数值（好感/体力/亲密）只由引擎改，AI 摸不到
//   · 每个 NPC 一个沙盒，上下文互不可见
//   · 玩家自由对话只进本沙盒的上下文，不推进剧情、不改数值
//   · 结束（死亡/坏结局）→ 清空所有沙盒与存档

import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'engine/model.dart';
import 'hut_engine.dart';
import 'hut_line.dart';
import 'hut_ports.dart';
import 'hut_sandbox.dart';
import 'hut_settings.dart';
import 'hut_sprites.dart';

class HutSnapshot {
  const HutSnapshot({
    required this.npcId,
    required this.day,
    required this.totalDays,
    required this.phase,
    required this.persona,
    this.line,
    this.lineHint,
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
    this.deadlineMs,
    this.eventId,
    this.sceneId,
  });

  final String npcId;
  final int day;
  final int totalDays;
  final HutPhase phase;
  final String persona;

  /// 只有规则包写死的台词（fixedLine）才进这里。
  /// lineHint 是给模型的场景说明，永远不能当台词显示——
  /// 之前 line = fixedLine ?? lineHint，74 个场景全是 hint，
  /// 字幕一直在念场景说明，模型的台词反而被压掉。
  final String? line;

  /// 给模型的场景说明：喂模型用，不展示。
  final String? lineHint;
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

  /// 仅 timedChoice：倒计时的总时长（毫秒），来自引擎的唯一常量。
  /// UI 必须用这个值，不许自己再写死一份秒数。
  final int? deadlineMs;

  /// 当前事件 / 场景 id：倒计时环用它做 key，换一场紧急事件就换一个环。
  final String? eventId;
  final String? sceneId;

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
    this.contacts = const [],
  });

  final HutSnapshot? snapshot;
  final bool ready;
  final String? error;
  final List<String> npcIds;
  final String? activeNpc;

  /// 手机 LINE 的联系人（含未读数与会话），随每次发布一并刷新。
  final List<HutContact> contacts;
}

class HutRoomController extends Notifier<HutRoomState> {
  static const _keyPrefix = 'hut_save_';

  final Map<String, HutSandbox> _boxes = {};
  HutPublicScene? _scene;
  final Map<String, HutSpriteBook?> _books = {};
  String? _active;
  String _packId = 'hut';
  int _transitionSeq = 0;

  /// 每 NPC 的运行日志（超时记录、主动消息触发等），随存档落盘。
  final Map<String, List<String>> _logs = {};

  /// NPC 显示名（manifest 提供），通讯录用。
  final Map<String, String> _names = {};

  /// 每 NPC 的主动消息性格参数（manifest 的 npcs[].proactive）。
  final Map<String, HutProactiveTraits> _traits = {};

  /// 引擎 tick：每次玩家动作（选项/等待/换天/发消息）+1。
  /// 主动消息的「等了多久」只认这个计数，不认模型感觉。
  int _tick = 0;

  /// (a) 模型网关：宿主在启动 hut 前注入（见 hut_ports.dart）。
  /// 没注入 / 没 key 时消息只落盘不回复，不伪造台词。
  HutModelGateway? modelGateway;

  /// 兼容旧注册方式：直接给一个回复函数，等价于包一层网关。
  set replyFn(HutLineReplyFn? fn) =>
      modelGateway = fn == null ? null : HutReplyFnGateway(fn);

  /// (b) 设置存储：宿主可注入；不注入时回落到 hut 自己的
  /// hut_settings provider（行为与拆分前完全一致）。
  HutSettingsStore? settingsStore;

  bool get _proactiveEnabled =>
      settingsStore?.proactiveEnabled ?? ref.read(hutProactiveProvider);

  /// (c) 资源根：包内文本与立绘都从这里读，默认随包资源。
  HutAssetRoot assetRoot = const BundledHutAssetRoot();

  String get _sceneKey => 'hut_scene_$_packId';

  void _logFor(String npcId, String entry) {
    (_logs[npcId] ??= []).add(entry);
  }

  @override
  HutRoomState build() => const HutRoomState();

  bool get active => _active != null;
  String? get activeNpc => _active;
  HutSandbox? get box => _active == null ? null : _boxes[_active];

  String _key(String npc) => '$_keyPrefix${_packId}_$npc';

  /// 从随包资源载入：manifest → 规则 → 每个 NPC 的人设。
  Future<void> startBundled({String locale = 'zh'}) async {
    try {
      final manifestRaw = await assetRoot.loadText('manifest.json');
      final manifest = jsonDecode(manifestRaw) as Map<String, Object?>;
      _packId = '${manifest['pack'] ?? 'hut'}';
      final rulesYaml = await assetRoot.loadText('${manifest['rules']}');
      final rules = loadRules(rulesYaml);
      final npcs = (manifest['npcs'] as List).cast<Map<String, Object?>>();
      final prefs = await SharedPreferences.getInstance();

      _boxes.clear();
      _names.clear();
      _traits.clear();
      for (final n in npcs) {
        final id = '${n['id']}';
        _names[id] = '${n['name'] ?? id}';
        final proactive = n['proactive'];
        _traits[id] = HutProactiveTraits.fromJson(
          proactive is Map ? proactive.cast<String, Object?>() : null,
        );
        final persona = await assetRoot.loadText('${n['persona']}');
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
        _books[id] = await HutSpriteBook.load(id, root: assetRoot);
        final engine = HutEngine(rules: rules, state: hut, locale: locale);
        // 恢复「进行到哪个事件的哪个场景」，否则重启必回事件开头。
        if (restored != null) {
          engine.restorePointer(restored.pendingEvent, restored.currentScene);
        }
        _logs[id] = List<String>.from(restored?.log ?? const []);
        // 恢复沙盒上下文（对话行 + LINE 会话），与引擎状态一起回来。
        var sandboxLines = const <HutLine>[];
        String? sandboxLoc;
        String? sandboxTime;
        HutChatThread? sandboxChat;
        final sb = restored?.sandbox;
        if (sb != null) {
          sandboxLines = [
            for (final l in (sb['lines'] as List? ?? const []))
              HutLine.fromJson((l as Map).cast<String, Object?>()),
          ];
          sandboxLoc = sb['location'] as String?;
          sandboxTime = sb['time'] as String?;
          final chatRaw = sb['chat'];
          if (chatRaw is Map) {
            sandboxChat = HutChatThread.fromJson(chatRaw.cast<String, Object?>());
          }
        }
        _boxes[id] = HutSandbox(
          npcId: id,
          persona: persona,
          engine: engine,
          lines: sandboxLines,
          location: sandboxLoc ?? '社宅',
          time: sandboxTime ?? 'morning',
          chat: sandboxChat,
        );
      }
      _active = npcs.isEmpty ? null : '${npcs.first['id']}';
      _scene = HutPublicScene(
        location: '社宅',
        time: 'morning',
        cast: [for (final n in npcs) '${n['id']}'],
      )..speaker = _active;
      // 公共场景层也恢复（在场者共享的那一层，之前同样从没落过盘）。
      final sceneRaw = prefs.getString(_sceneKey);
      if (sceneRaw != null) {
        try {
          final m = (jsonDecode(sceneRaw) as Map).cast<String, Object?>();
          _scene!
            ..location = '${m['location'] ?? '社宅'}'
            ..time = '${m['time'] ?? 'morning'}'
            ..setCast([
              for (final c in (m['cast'] as List? ?? const [])) '$c',
            ])
            ..speaker = m['speaker'] as String?;
          for (final l in (m['recent'] as List? ?? const [])) {
            _scene!.push(HutLine.fromJson((l as Map).cast<String, Object?>()));
          }
        } catch (_) {
          // 公共层恢复失败不致命：从空层开始，引擎状态本身完好。
        }
      }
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
    _tick++;
    final turn = _settle(b.engine, b.engine.choose(index));
    // 先轮转再拍快照：rotate 在 publish 之后的话，speaker 永远慢一拍。
    _scene?.rotate();
    _publish(turn);
    await _save();
    await _evaluateProactive();
  }

  Future<void> timeout() async {
    final b = box;
    if (b == null || !(state.snapshot?.isUrgent ?? false)) return;
    _tick++;
    _publish(_settle(b.engine, b.engine.timeoutPick()));
    // 超时随机必须真的写进存档（引擎文件头的承诺），之前 timed/log 从没落过盘。
    final rec = b.engine.lastTimeout;
    if (rec != null) _logFor(b.npcId, 'timeout ${jsonEncode(rec.toJson())}');
    await _save();
    await _evaluateProactive();
  }

  /// 玩家插话：只进本沙盒上下文。
  void insertTalk(String text) {
    final b = box;
    final t = text.trim();
    if (b == null || t.isEmpty) return;
    final line = HutLine(speaker: 'player', text: t, day: b.engine.state.day);
    // 本沙盒的私有上下文：模型之后只能从这里看到这句话（铁律）。
    b.push(line);
    // 公共场景也记一笔（在场者都看得到）。
    _scene?.push(line);
    // 立刻刷新快照，否则公共层/上下文的变化要等下一次操作才显形。
    _republish();
  }

  // ── LINE 私聊 ─────────────────────────────────────────────

  /// 「认识」的判据（引擎侧，不靠模型）：他的事件完成过、或日子已经推进、
  /// 或正在他的事件里、或已经通过话。没满足的人不进通讯录。
  bool _isMet(HutSandbox b) {
    final s = b.engine.state;
    return s.done.isNotEmpty ||
        s.day > 1 ||
        b.engine.pendingEventId != null ||
        b.chat.messages.isNotEmpty;
  }

  List<HutContact> _contacts() => [
        for (final b in _boxes.values)
          HutContact(
            npcId: b.npcId,
            name: _names[b.npcId] ?? b.npcId,
            met: _isMet(b),
            unread: b.chat.unread,
            avatarAsset: _books[b.npcId]?.assetFor(null),
            messages: List.unmodifiable(b.chat.messages),
          ),
      ];

  /// 只刷新联系人那一份状态（聊天变了但引擎没有新 turn 时用）。
  void _refreshContacts() {
    state = HutRoomState(
      snapshot: state.snapshot,
      ready: state.ready,
      error: state.error,
      npcIds: state.npcIds,
      activeNpc: state.activeNpc,
      contacts: _contacts(),
    );
  }

  /// 信封里的「他在哪 / 离多远 / 在干嘛」：全部从引擎状态推，
  /// 不许模型自己猜。距离只给档位，不给假精确数字。
  ({String location, String distance, String activity}) _lineContextFor(
    HutSandbox b,
  ) {
    final s = b.engine.state;
    final inScene = _scene?.cast.contains(b.npcId) ?? false;
    return (
      location: inScene ? (_scene?.location ?? b.location) : b.location,
      distance: inScene ? '就在附近（同一个地方）' : '不在身边（隔着一段距离）',
      activity: b.engine.pendingEventId != null
          ? '正忙着手边的事'
          : switch (s.time) {
              'morning' => '在工地干活',
              'noon' => '在午休',
              _ => '在休息',
            },
    );
  }

  /// 玩家在 LINE 里给某个 NPC 发一条消息：写入他的沙盒（私有），
  /// 同时进他的模型上下文；有网关时立刻组装信封向模型要一句回复，
  /// 回复同样只写回他的沙盒。没有网关时消息照样存下，只是不回复。
  Future<HutLineSendResult> sendLineMessage(String npcId, String text) async {
    final b = _boxes[npcId];
    final t = text.trim();
    if (b == null || t.isEmpty) return HutLineSendResult.failed;
    _tick++;
    final s = b.engine.state;
    b.chat.add(HutChatMessage(fromNpc: false, text: t, day: s.day, time: s.time));
    b.chat.lastContactTick = _tick;
    b.chat.lastPlayerTick = _tick;
    b.push(HutLine(speaker: 'player', text: t, day: s.day));
    await _saveBox(npcId);
    _refreshContacts();

    final gateway = modelGateway;
    if (gateway == null) return HutLineSendResult.storedOnly;
    final ctx = _lineContextFor(b);
    final raw = await gateway.reply(
      system: buildLineEnvelope(
        persona: b.persona,
        tier: b.tier,
        day: s.day,
        time: s.time,
        location: ctx.location,
        distance: ctx.distance,
        activity: ctx.activity,
      ),
      history: List.unmodifiable(b.chat.messages),
      userText: t,
    );
    final reply = raw == null ? '' : guardNpcLineFor(npcId, raw).trim();
    if (reply.isEmpty) {
      await _saveBox(npcId);
      return HutLineSendResult.storedOnly;
    }
    final now = b.engine.state;
    b.chat.add(HutChatMessage(fromNpc: true, text: reply, day: now.day, time: now.time));
    b.chat.lastNpcTick = _tick;
    b.chat.lastContactTick = _tick;
    b.push(HutLine(speaker: 'npc', text: reply, day: now.day));
    await _saveBox(npcId);
    _refreshContacts();
    return HutLineSendResult.replied;
  }

  /// 打开会话 = 已读：清未读，并把「已读于哪个 tick」记下来
  /// （主动消息的吃醋事实只认这个，不认别的）。
  Future<void> markThreadRead(String npcId) async {
    final b = _boxes[npcId];
    if (b == null) return;
    var changed = false;
    if (b.chat.unread > 0) {
      b.chat.unread = 0;
      changed = true;
    }
    if (b.chat.lastNpcTick > b.chat.lastReadTick) {
      b.chat.lastReadTick = _tick;
      changed = true;
    }
    if (changed) {
      await _saveBox(npcId);
      _refreshContacts();
    }
  }

  // ── 主动消息（心跳，实验功能）─────────────────────────────

  /// 每个引擎 tick（选项/超时/等待/换天）结束后评估一次，最多触发一条。
  ///
  /// 纪律（硬规则，不是风格建议）：
  ///   · 触发只认引擎的 tick 事实：多久没联系、消息何时发、何时已读、隔了多久；
  ///   · 吃醋只能来自时间事实——NPC 永远不会「知道」玩家在和别人见面，
  ///     除非那件事本来就在他的沙盒里；
  ///   · 频率有引擎硬预算（每天上限 + 冷却），模型突破不了；
  ///   · 他发出的主动消息写回他自己的沙盒：他记得自己发过、记得自己在等；
  ///   · 每次触发都记日志（原因 + 当时状态），进存档 log 通道。
  Future<void> _evaluateProactive() async {
    final gateway = modelGateway;
    if (gateway == null) return;
    if (!_proactiveEnabled) return;
    for (final b in _boxes.values) {
      final traits = _traits[b.npcId] ?? const HutProactiveTraits();
      if (!traits.enabled || !_isMet(b)) continue;
      // 正在当面进行他的事件时不发 LINE——人就在跟前。
      if (b.npcId == _active && b.engine.pendingEventId != null) continue;
      final chat = b.chat;
      final s = b.engine.state;
      if (chat.proactiveDay != s.day) {
        chat.proactiveDay = s.day;
        chat.proactiveCount = 0;
      }
      if (chat.proactiveCount >= traits.maxPerDay) continue;
      if (_tick < chat.cooldownUntil) continue;

      // 触发判据（优先级：已读不回 > 太久没联系）。
      String? kind;
      String? facts;
      final readGap = _tick - chat.lastReadTick;
      if (traits.jealousy != 'none' &&
          chat.lastNpcTick >= 0 &&
          chat.lastReadTick >= chat.lastNpcTick &&
          chat.lastPlayerTick < chat.lastNpcTick &&
          readGap >= traits.readGapTicks) {
        kind = 'left_on_read';
        facts = '你上次给他发的消息是在第 ${chat.lastNpcDay} 天（${hutSlotLabel(chat.lastNpcTime)}），'
            '他已经读了，但到现在（第 ${s.day} 天）隔了 $readGap 个时段一直没有回复。'
            '你的反应方式：${traits.jealousy == 'direct' ? '可以直接问一句' : '不会质问，只会变得有点安静、试探性地搭话'}。'
            '注意：你只知道「他读了没回」这一件事，不知道他在忙什么，'
            '不许编造他在哪里、和谁在一起。';
      } else {
        final idleGap =
            chat.lastContactTick < 0 ? _tick : _tick - chat.lastContactTick;
        if (idleGap >= traits.idleTicks) {
          kind = 'idle';
          facts = chat.lastContactTick < 0
              ? '你们还没有通过 LINE 聊过天。现在是第 ${s.day} 天（${hutSlotLabel(s.time)}）。'
              : '你们已经有 $idleGap 个时段没有通过 LINE 说话了。'
                  '现在是第 ${s.day} 天（${hutSlotLabel(s.time)}）。';
        }
      }
      if (kind == null) continue;

      final ctx = _lineContextFor(b);
      final raw = await gateway.reply(
        system: buildLineEnvelope(
          persona: b.persona,
          tier: b.tier,
          day: s.day,
          time: s.time,
          location: ctx.location,
          distance: ctx.distance,
          activity: ctx.activity,
          facts: facts,
          proactive: true,
        ),
        history: List.unmodifiable(chat.messages),
        userText: '（系统提示：现在由你主动发一条 LINE 消息。只输出消息本身。）',
      );
      final text = raw == null ? '' : guardNpcLineFor(b.npcId, raw).trim();
      if (text.isEmpty) continue; // 模型没给出：不伪造、不记账，下个 tick 再评估。

      chat.add(HutChatMessage(
        fromNpc: true,
        text: text,
        day: s.day,
        time: s.time,
        proactive: true,
      ));
      chat.unread++;
      chat.lastNpcTick = _tick;
      chat.cooldownUntil = _tick + traits.cooldownTicks;
      chat.proactiveCount++;
      // 他记得自己发过、也记得自己在等——写进他的沙盒上下文。
      b.push(HutLine(speaker: 'npc', text: text, day: s.day));
      _logFor(
        b.npcId,
        'proactive:$kind tick=$_tick day=${s.day} time=${s.time} '
        'count=${chat.proactiveCount}/${traits.maxPerDay}',
      );
      debugPrint('[hut] proactive $kind -> ${b.npcId} (tick $_tick, day ${s.day})');
      await _saveBox(b.npcId);
      _refreshContacts();
      return; // 一个 tick 最多触发一条主动消息。
    }
  }

  /// 模型输出过一遍校验：替别人说话的句子被截掉。
  String guardNpcLine(String raw) =>
      _active == null ? raw : guardNpcLineFor(_active!, raw);

  /// 同上，但按指定的说话人算「别人」（LINE 里聊的未必是舞台上的活跃 NPC）。
  String guardNpcLineFor(String npcId, String raw) {
    final others = [
      for (final id in _boxes.keys)
        if (id != npcId) id,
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
    _tick++;
    _publish(b.engine.advanceTime());
    await _save();
    await _evaluateProactive();
  }

  Future<void> nextDay() async {
    final b = box;
    if (b == null || (state.snapshot?.needsChoice ?? false)) return;
    _tick++;
    _publish(b.engine.nextDay());
    await _save();
    await _evaluateProactive();
  }

  /// 一局结束（死亡 / 坏结局 / 玩家主动重开）：清空所有沙盒与存档。
  Future<void> endRun({bool wipeSaves = true}) async {
    final prefs = await SharedPreferences.getInstance();
    if (wipeSaves) {
      for (final id in _boxes.keys) {
        await prefs.remove(_key(id));
      }
      await prefs.remove(_sceneKey);
    }
    _logs.clear();
    for (final b in _boxes.values) {
      b.clear();
    }
    _scene?.clear();
    _scene = null;
    _boxes.clear();
    _active = null;
    state = const HutRoomState();
  }

  HutTurn? _lastTurn;

  /// 用最近一帧重新拍快照（上下文/公共层变了但引擎没有新 turn 时用）。
  void _republish() {
    final t = _lastTurn;
    if (t != null) _publish(t);
  }

  void _publish(HutTurn turn) {
    final b = box;
    if (b == null) return;
    _lastTurn = turn;
    final e = b.engine;
    final s = e.state;
    if (_scene != null) _scene!.time = s.time;
    state = HutRoomState(
      ready: true,
      npcIds: _boxes.keys.toList(),
      activeNpc: b.npcId,
      contacts: _contacts(),
      snapshot: HutSnapshot(
        npcId: b.npcId,
        day: s.day,
        totalDays: e.rules.days,
        phase: turn.phase,
        persona: b.persona,
        line: turn.fixedLine,
        lineHint: turn.lineHint,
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
        deadlineMs: turn.deadlineMs,
        eventId: turn.event?.id,
        sceneId: turn.scene?.id,
      ),
    );
  }

  Future<void> _save() => _saveBox(_active);

  /// 写某个 NPC 的存档：引擎状态 + 场景指针 + timed/log + 沙盒上下文。
  /// 沙盒的 toJson 一直写好了没人存，重启后上下文清零——这里接上。
  Future<void> _saveBox(String? npcId) async {
    final b = npcId == null ? null : _boxes[npcId];
    if (b == null) return;
    final prefs = await SharedPreferences.getInstance();
    final save = HutEngineSave(
      packId: _packId,
      rulesId: b.engine.rules.id,
      rulesVersion: b.engine.rules.version,
      state: b.engine.state,
      timed: b.engine.lastTimeout?.toJson(),
      log: _logs[b.npcId] ?? const [],
      pendingEvent: b.engine.pendingEventId,
      currentScene: b.engine.currentSceneId,
      sandbox: b.toJson(),
    );
    await prefs.setString(_key(b.npcId), encodeSave(save));
    final scene = _scene;
    if (scene != null) {
      await prefs.setString(_sceneKey, jsonEncode(scene.toJson()));
    }
  }
}

final hutRoomProvider =
    NotifierProvider<HutRoomController, HutRoomState>(HutRoomController.new);

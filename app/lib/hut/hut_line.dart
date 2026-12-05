// LINE 私聊的数据层：每个 NPC 一条会话，只活在他的沙盒里。
//
// 私聊是沙盒的一部分：写进谁的沙盒，就只进谁的上下文，
// 别的 NPC 永远看不到（与舞台上下文同一条铁律）。
// 消息时间一律是游戏内时间（Day + 时段），不是现实时间。

/// 一条 LINE 消息。
class HutChatMessage {
  const HutChatMessage({
    required this.fromNpc,
    required this.text,
    required this.day,
    required this.time,
    this.proactive = false,
  });

  final bool fromNpc;
  final String text;
  final int day;

  /// morning / noon / night
  final String time;

  /// 主动消息（心跳触发），不是对玩家消息的回复。
  final bool proactive;

  Map<String, Object?> toJson() => {
        'n': fromNpc,
        't': text,
        'd': day,
        's': time,
        if (proactive) 'p': true,
      };

  static HutChatMessage fromJson(Map<String, Object?> m) => HutChatMessage(
        fromNpc: m['n'] == true,
        text: '${m['t']}',
        day: (m['d'] as num?)?.toInt() ?? 1,
        time: '${m['s'] ?? 'morning'}',
        proactive: m['p'] == true,
      );
}

/// 一个 NPC 的 LINE 会话 + 主动消息的记账（频率预算、已读事实）。
class HutChatThread {
  HutChatThread();

  static const cap = 200;

  final List<HutChatMessage> messages = [];
  int unread = 0;

  /// 引擎 tick（controller 维护的全局计数）上的记账：
  /// 最近一次互动 / 玩家消息 / NPC 消息 / 玩家已读的 tick，
  /// 以及 NPC 最近一条消息的游戏内时间。主动消息的触发事实只来自这些数，
  /// 不许模型自己猜「他等了多久」。
  int lastContactTick = -1;
  int lastPlayerTick = -1;
  int lastNpcTick = -1;
  int lastReadTick = -1;
  int lastNpcDay = 0;
  String lastNpcTime = '';

  /// 主动消息预算记账：哪一天、已发几条、冷却到哪个 tick。
  int proactiveDay = 0;
  int proactiveCount = 0;
  int cooldownUntil = -1;

  HutChatMessage? get last => messages.isEmpty ? null : messages.last;

  void add(HutChatMessage m) {
    messages.add(m);
    if (messages.length > cap) {
      messages.removeRange(0, messages.length - cap);
    }
    if (m.fromNpc) {
      lastNpcDay = m.day;
      lastNpcTime = m.time;
    }
  }

  void clear() {
    messages.clear();
    unread = 0;
    lastContactTick = -1;
    lastPlayerTick = -1;
    lastNpcTick = -1;
    lastReadTick = -1;
    lastNpcDay = 0;
    lastNpcTime = '';
    proactiveDay = 0;
    proactiveCount = 0;
    cooldownUntil = -1;
  }

  Map<String, Object?> toJson() => {
        'messages': [for (final m in messages) m.toJson()],
        'unread': unread,
        'lc': lastContactTick,
        'lp': lastPlayerTick,
        'ln': lastNpcTick,
        'lr': lastReadTick,
        'lnd': lastNpcDay,
        'lnt': lastNpcTime,
        'pd': proactiveDay,
        'pc': proactiveCount,
        'cd': cooldownUntil,
      };

  static HutChatThread fromJson(Map<String, Object?> m) {
    final t = HutChatThread();
    for (final raw in (m['messages'] as List? ?? const [])) {
      t.messages.add(HutChatMessage.fromJson((raw as Map).cast<String, Object?>()));
    }
    t.unread = (m['unread'] as num?)?.toInt() ?? 0;
    t.lastContactTick = (m['lc'] as num?)?.toInt() ?? -1;
    t.lastPlayerTick = (m['lp'] as num?)?.toInt() ?? -1;
    t.lastNpcTick = (m['ln'] as num?)?.toInt() ?? -1;
    t.lastReadTick = (m['lr'] as num?)?.toInt() ?? -1;
    t.lastNpcDay = (m['lnd'] as num?)?.toInt() ?? 0;
    t.lastNpcTime = '${m['lnt'] ?? ''}';
    t.proactiveDay = (m['pd'] as num?)?.toInt() ?? 0;
    t.proactiveCount = (m['pc'] as num?)?.toInt() ?? 0;
    t.cooldownUntil = (m['cd'] as num?)?.toInt() ?? -1;
    return t;
  }
}

/// 发送一条 LINE 消息的结果。
enum HutLineSendResult {
  /// 存下了，且模型回了。
  replied,

  /// 存下了，但暂时没有回复（没配 key / 网关未注册 / 模型失败）。
  storedOnly,

  /// 没存下（NPC 不存在或空消息）。
  failed,
}

/// 模型回复网关：由宿主（伙伴小屋页）注册，走 app 现成的模型通道。
/// hut 层只负责组装信封与沙盒记账，不直接碰网络与 key。
typedef HutLineReplyFn = Future<String?> Function({
  required String system,
  required List<HutChatMessage> history,
  required String userText,
});

String hutSlotLabel(String time) => switch (time) {
      'morning' => '早',
      'noon' => '午',
      _ => '夜',
    };

/// 组装一次 LINE 请求的系统提示（信封）。
///
/// 状态头（时间 / 地点 / 距离 / 正在做什么 / 关系档位）全部由 controller
/// 从引擎状态生成，是事实——模型不许猜自己在哪、在干嘛。
/// [facts] 只放引擎可计算的时间事实（上次消息何时发、何时已读、隔了多久），
/// 主动消息的心跳触发靠它成立；NPC 不会因此「知道」事实之外的事。
String buildLineEnvelope({
  required String persona,
  required String tier,
  required int day,
  required String time,
  required String location,
  required String distance,
  required String activity,
  String? facts,
  bool proactive = false,
}) {
  final b = StringBuffer()
    ..writeln('«line»')
    ..writeln('你正在用 LINE 和玩家发消息。下面是引擎给出的当前状态，是事实，不要怀疑、不要改写、不要在消息里复述这段状态：')
    ..writeln('- 时间：第 $day 天（${hutSlotLabel(time)}）')
    ..writeln('- 你在哪：$location')
    ..writeln('- 你和玩家的距离：$distance')
    ..writeln('- 你正在做什么：$activity')
    ..writeln('- 你们现在的关系档位：$tier');
  if (facts != null) {
    b
      ..writeln('[事实]')
      ..writeln(facts);
  }
  if (proactive) {
    b.writeln('这次是你主动给他发消息（心跳触发）。依据上面的状态与事实，只输出你要发的那一条消息本身。');
  }
  b
    ..writeln()
    ..writeln(persona)
    ..writeln()
    ..writeln('输出要求：只输出这一条消息本身，简短，像真人发 LINE。不要替玩家说话，不要描写场景，不要推进剧情，不要解释你在扮演。');
  return b.toString();
}

/// 主动消息（心跳）的性格参数：包在 manifest 的 npcs[].proactive 里给，
/// 缺省用保守值。jealousy 只决定「怎么表达」，触发与否归引擎的 tick 事实。
class HutProactiveTraits {
  const HutProactiveTraits({
    this.enabled = true,
    this.maxPerDay = 2,
    this.cooldownTicks = 4,
    this.idleTicks = 3,
    this.readGapTicks = 2,
    this.jealousy = 'quiet',
  });

  final bool enabled;

  /// 每天最多主动发几条（引擎侧硬预算，谁也突破不了）。
  final int maxPerDay;

  /// 发过一条之后至少隔多少 tick 才能再发。
  final int cooldownTicks;

  /// 多久没联系才算「太久没说话」，可以触发闲聊式心跳。
  final int idleTicks;

  /// 已读不回隔多少 tick 触发追发。
  final int readGapTicks;

  /// 吃醋的表达方式：quiet（变安静/试探）/ direct（直接问）/ none（不吃醋）。
  final String jealousy;

  static HutProactiveTraits fromJson(Map<String, Object?>? m) {
    if (m == null) return const HutProactiveTraits();
    int i(String k, int d) => (m[k] as num?)?.toInt() ?? d;
    return HutProactiveTraits(
      enabled: m['enabled'] != false,
      maxPerDay: i('maxPerDay', 2),
      cooldownTicks: i('cooldownTicks', 4),
      idleTicks: i('idleTicks', 3),
      readGapTicks: i('readGapTicks', 2),
      jealousy: '${m['jealousy'] ?? 'quiet'}',
    );
  }
}

/// 联系人列表项：controller 从沙盒拍出来给 UI 消费。
class HutContact {
  const HutContact({
    required this.npcId,
    required this.name,
    required this.met,
    required this.unread,
    required this.messages,
    this.avatarAsset,
  });

  final String npcId;
  final String name;

  /// 在剧情里正式见过面才算认识：没见过的人不会出现在通讯录里。
  final bool met;
  final int unread;
  final String? avatarAsset;
  final List<HutChatMessage> messages;

  HutChatMessage? get last => messages.isEmpty ? null : messages.last;
}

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

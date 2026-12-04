/// 条件求值与效果结算：全部确定性，不用随机数（超时随机由引擎单独记账）。
library;

import 'model.dart';

class HutState {
  HutState({
    required this.day,
    required this.resources,
    required this.flags,
    required this.intimacy,
    required this.unlocked,
    required this.done,
    required this.cast,
    required this.time,
  });

  int day;
  final Map<String, int> resources;
  final Set<String> flags;
  int intimacy;
  final Set<String> unlocked;
  final Set<String> done;
  final List<String> cast;
  String time;

  HutState copy() => HutState(
        day: day,
        resources: Map<String, int>.from(resources),
        flags: Set<String>.from(flags),
        intimacy: intimacy,
        unlocked: Set<String>.from(unlocked),
        done: Set<String>.from(done),
        cast: List<String>.from(cast),
        time: time,
      );
}

bool evalCondition(HutCondition c, HutState s) {
  switch (c.kind) {
    case 'day':
      return s.day == c.value;
    case 'day_gte':
      return s.day >= (c.value as int);
    case 'day_lte':
      return s.day <= (c.value as int);
    case 'time':
      return s.time == c.value;
    case 'flag':
      return s.flags.contains(c.key);
    case 'not_flag':
      return !s.flags.contains(c.key);
    case 'intimacy':
      return _compare(s.intimacy, c.op, c.value);
    case 'resource':
      return _compare(s.resources[c.key] ?? 0, c.op, c.value);
    case 'cast':
      final who = c.value as String;
      return c.op == 'absent' ? !s.cast.contains(who) : s.cast.contains(who);
    default:
      return false;
  }
}

bool _compare(int left, String? op, Object? value) {
  final right = value as int;
  switch (op) {
    case '>=':
      return left >= right;
    case '>':
      return left > right;
    case '<=':
      return left <= right;
    case '<':
      return left < right;
    case '==':
      return left == right;
    default:
      return false;
  }
}

bool evalAll(List<HutCondition> conds, HutState s) =>
    conds.every((c) => evalCondition(c, s));

void applyEffects(List<HutEffect> effects, HutState s, HutRules rules) {
  for (final e in effects) {
    switch (e.kind) {
      case 'add':
        final spec = rules.resources[e.key];
        var next = (s.resources[e.key] ?? 0) + (e.value as int);
        if (spec != null) {
          if (next > spec.max) next = spec.max;
          if (next < 0) next = 0;
        }
        s.resources[e.key] = next;
        break;
      case 'set':
        s.flags.add(e.key);
        break;
      case 'clear':
        s.flags.remove(e.key);
        break;
      case 'unlock':
        s.unlocked.add(e.key);
        break;
      case 'intimacy':
        s.intimacy = e.value as int;
        break;
    }
  }
}

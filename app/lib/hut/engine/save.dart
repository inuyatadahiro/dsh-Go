/// 存档：JSON，版本不兼容直接拒绝（剧情错位比打不开更糟）。
library;

import 'dart:convert';

import 'condition.dart';
import 'model.dart';

const hutSaveSchema = 1;

String encodeSave(HutEngineSave s) => jsonEncode(s.toJson());

class HutEngineSave {
  HutEngineSave({
    required this.packId,
    required this.rulesId,
    required this.rulesVersion,
    required this.state,
    this.timed,
    this.log = const [],
  });

  final String packId;
  final String rulesId;
  final String rulesVersion;
  final HutState state;
  final Map<String, Object?>? timed;
  final List<String> log;

  Map<String, Object?> toJson() => {
        'schema': hutSaveSchema,
        'pack': packId,
        'rules': '$rulesId@$rulesVersion',
        'day': state.day,
        'time': state.time,
        'resources': state.resources,
        'flags': state.flags.toList(),
        'intimacy': state.intimacy,
        'unlocked': state.unlocked.toList(),
        'done': state.done.toList(),
        'cast': state.cast,
        if (timed != null) 'timed': timed,
        if (log.isNotEmpty) 'log': log,
      };

  static HutEngineSave decode(String raw, HutRules rules) {
    final m = jsonDecode(raw) as Map<String, Object?>;
    if (m['schema'] != hutSaveSchema) {
      throw StateError('存档 schema 不支持：${m['schema']}');
    }
    final want = '$rules.id@$rules.version';
    if (m['rules'] != want) {
      throw StateError('规则包版本不符：存档 ${m['rules']}，当前 $want');
    }
    final resources = <String, int>{};
    (m['resources'] as Map).forEach((k, v) => resources['$k'] = v as int);
    return HutEngineSave(
      packId: '${m['pack']}',
      rulesId: rules.id,
      rulesVersion: rules.version,
      state: HutState(
        day: m['day'] as int,
        resources: resources,
        flags: Set<String>.from((m['flags'] as List).map((e) => '$e')),
        intimacy: m['intimacy'] as int,
        unlocked: Set<String>.from((m['unlocked'] as List).map((e) => '$e')),
        done: Set<String>.from((m['done'] as List).map((e) => '$e')),
        cast: List<String>.from((m['cast'] as List).map((e) => '$e')),
        time: '${m['time']}',
      ),
      timed: m['timed'] as Map<String, Object?>?,
      log: (m['log'] as List?)?.map((e) => '$e').toList() ?? const [],
    );
  }
}

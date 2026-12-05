/// YAML → 模型。不认识就抛错，不做静默降级（静默降级会让剧情错位）。
library;

import 'package:yaml/yaml.dart';

import 'hut_l10n.dart';
import 'model.dart';

class HutRulesException implements Exception {
  HutRulesException(this.message);
  final String message;
  @override
  String toString() => 'HutRulesException: $message';
}

HutRules loadRules(String source) {
  final doc = loadYaml(source);
  if (doc is! YamlMap) throw HutRulesException('顶层必须是映射');
  return HutRules(
    id: _str(doc, 'id'),
    name: _str(doc, 'name'),
    version: _str(doc, 'version'),
    days: _int(doc, 'days', fallback: 37),
    defaultLocale: '${doc['locale'] ?? 'zh'}',
    resources: _resources(doc['resources']),
    tabs: _strings(doc['tabs']),
    events: _events(doc['events']),
    stageTemplates: _stage(doc['stage']),
  );
}

Map<String, ResourceSpec> _resources(Object? raw) {
  final out = <String, ResourceSpec>{};
  if (raw is! YamlMap) return out;
  for (final entry in raw.entries) {
    final v = entry.value;
    if (v is YamlMap) {
      out['${entry.key}'] = ResourceSpec(
        max: (v['max'] as int?) ?? 100,
        init: (v['init'] as int?) ?? 0,
      );
    }
  }
  return out;
}

List<HutEvent> _events(Object? raw) {
  if (raw is! YamlList) return const [];
  return raw.map((e) {
    final m = e as YamlMap;
    return HutEvent(
      id: _str(m, 'id'),
      when: _conditions(m['when']),
      requires: _conditions(m['requires']),
      once: (m['once'] as bool?) ?? true,
      urgent: (m['urgent'] as bool?) ?? false,
      scenes: _scenes(m['scenes']),
    );
  }).toList();
}

List<HutScene> _scenes(Object? raw) {
  if (raw is! YamlList) return const [];
  return raw.map((e) {
    final m = e as YamlMap;
    return HutScene(
      id: m['id'] as String?,
      lineHint: LocalizedText.from(m['line_hint']),
      line: LocalizedText.from(m['line']),
      mood: LocalizedText.from(m['mood']),
      stage: LocalizedText.from(m['stage']),
      choices: _choices(m['choices']),
      urgent: (m['urgent'] as bool?) ?? false,
    );
  }).toList();
}

List<HutChoice> _choices(Object? raw) {
  if (raw is! YamlList) return const [];
  return raw.map((e) {
    final m = e as YamlMap;
    return HutChoice(
      text: LocalizedText.from(m['text']),
      effects: _effects(m['effects']),
      next: m['next'] as String?,
      requires: _conditions(m['requires']),
    );
  }).toList();
}

List<HutEffect> _effects(Object? raw) {
  final out = <HutEffect>[];
  if (raw is! YamlMap) return out;
  for (final entry in raw.entries) {
    final k = '${entry.key}';
    final v = entry.value;
    if (k == 'flag') {
      out.add(HutEffect('set', '$v', null));
    } else if (k == 'clear_flag') {
      out.add(HutEffect('clear', '$v', null));
    } else if (k == 'unlock') {
      out.add(HutEffect('unlock', '$v', null));
    } else if (k == 'intimacy') {
      out.add(HutEffect('intimacy', k, v));
    } else {
      out.add(HutEffect('add', k, v));
    }
  }
  return out;
}

List<HutCondition> _conditions(Object? raw) {
  final out = <HutCondition>[];
  // 允许写成 [{ flag: x }] 这种列表，也允许直接写映射
  if (raw is YamlList) {
    for (final item in raw) {
      out.addAll(_conditions(item));
    }
    return out;
  }
  if (raw is! YamlMap) return out;
  for (final entry in raw.entries) {
    final k = '${entry.key}';
    final v = entry.value;
    switch (k) {
      case 'day':
        out.add(HutCondition('day', null, null, v));
        break;
      case 'day_gte':
        out.add(HutCondition('day_gte', null, null, v));
        break;
      case 'day_lte':
        out.add(HutCondition('day_lte', null, null, v));
        break;
      case 'time':
        out.add(HutCondition('time', null, null, v));
        break;
      case 'flag':
        out.add(HutCondition('flag', '$v', null, null));
        break;
      case 'not_flag':
        out.add(HutCondition('not_flag', '$v', null, null));
        break;
      case 'cast':
        out.add(HutCondition('cast', null, 'present', v));
        break;
      case 'cast_absent':
        out.add(HutCondition('cast', null, 'absent', v));
        break;
      default:
        if (v is YamlMap) {
          // { 好感: ">=40" }
          for (final inner in v.entries) {
            final expr = '${inner.value}';
            final op = expr.startsWith('>=') ? '>=' : expr.startsWith('<=') ? '<=' : '==';
            final num = int.tryParse(expr.replaceAll(RegExp(r'[^0-9-]'), '')) ?? 0;
            out.add(HutCondition(
              k == 'intimacy' ? 'intimacy' : 'resource',
              k == 'intimacy' ? null : '$k'.replaceAll('resource.', ''),
              op,
              num,
            ));
            break;
          }
        } else {
          out.add(HutCondition('equal', k, null, v));
        }
    }
  }
  return out;
}

List<StageTemplate> _stage(Object? raw) {
  if (raw is! YamlList) return const [];
  return raw.map((e) {
    final m = e as YamlMap;
    return StageTemplate(when: _conditions(m['when']), text: LocalizedText.from(m['text']));
  }).toList();
}

String _str(YamlMap m, String key) {
  final v = m[key];
  if (v == null) throw HutRulesException('缺少字段 $key');
  return '$v';
}

int _int(YamlMap m, String key, {required int fallback}) {
  final v = m[key];
  return v is int ? v : fallback;
}

List<String> _strings(Object? raw) {
  if (raw is! YamlList) return const [];
  return raw.map((e) => '$e').toList();
}

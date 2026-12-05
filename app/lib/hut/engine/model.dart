/// 规则包的数据模型。只做数据，不含逻辑。
library;

import 'hut_l10n.dart';

class HutRules {
  HutRules({
    required this.id,
    required this.name,
    required this.version,
    required this.days,
    required this.resources,
    required this.tabs,
    required this.events,
    required this.stageTemplates,
    this.defaultLocale = 'zh',
  });

  final String id;
  final String name;
  final String version;
  final int days;
  final Map<String, ResourceSpec> resources;
  final List<String> tabs;
  final List<HutEvent> events;
  final List<StageTemplate> stageTemplates;

  /// 规则包的默认语言：某个字段缺当前语言时回退到这里。
  final String defaultLocale;

  HutEvent? eventById(String id) {
    for (final e in events) {
      if (e.id == id) return e;
    }
    return null;
  }
}

class ResourceSpec {
  ResourceSpec({required this.max, required this.init});
  final int max;
  final int init;
}

class HutEvent {
  HutEvent({
    required this.id,
    required this.when,
    required this.requires,
    required this.once,
    required this.urgent,
    required this.scenes,
  });

  final String id;
  final List<HutCondition> when;
  final List<HutCondition> requires;
  final bool once;
  final bool urgent;
  final List<HutScene> scenes;
}

class HutScene {
  HutScene({
    required this.id,
    required this.lineHint,
    required this.line,
    required this.mood,
    required this.stage,
    required this.choices,
    this.urgent = false,
  });

  final String? id;

  /// 场景级紧急：进入这个场景就起倒计时（事件级 urgent 是整段事件都紧急）。
  /// 包里 d3s9 的 urgent 就写在场景级，引擎必须认，否则被静默丢弃。
  final bool urgent;

  /// 给模型的一句场景说明（AI 写台词时用）。
  final LocalizedText? lineHint;

  /// 写死的台词：引擎直出，不经模型。
  final LocalizedText? line;

  final LocalizedText? mood;
  final LocalizedText? stage;
  final List<HutChoice> choices;
}

class HutChoice {
  HutChoice({
    required this.text,
    required this.effects,
    required this.next,
    required this.requires,
  });

  final LocalizedText text;
  final List<HutEffect> effects;
  final String? next;
  final List<HutCondition> requires;
}

class HutEffect {
  HutEffect(this.kind, this.key, this.value);

  /// `add` 数值增减 / `set` 置旗标 / `clear` 清旗标 / `unlock` 解锁 / `intimacy` 亲密档位
  final String kind;
  final String key;
  final Object? value;
}

class HutCondition {
  HutCondition(this.kind, this.key, this.op, this.value);

  /// `day` `time` `action` `flag` `not_flag` `resource` `intimacy` `cast`
  final String kind;
  final String? key;
  final String? op;
  final Object? value;
}

class StageTemplate {
  StageTemplate({required this.when, required this.text});
  final List<HutCondition> when;
  final LocalizedText text;
}

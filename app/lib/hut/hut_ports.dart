// hut 与宿主之间的三条接缝（ports）。
//
// hut 模块只依赖这三个窄接口，不直接伸手进宿主页面 / app 内部：
//   (a) HutModelGateway —— 模型通道。hut 负责组装信封与沙盒记账，
//       真正发请求的是宿主注册的实现（dsh-Go 里是伙伴小屋页走
//       streamCompanionReply；独立 app 里是自己的 DeepSeek 客户端）。
//   (b) HutSettingsStore —— hut 要读的开关。宿主不注入时，
//       controller 回落到 hut 自己的 hut_settings provider（旧行为）。
//   (c) HutAssetRoot —— 包内文本与立绘的资源根。默认实现读随包
//       资源（assets/hut/…），宿主可以换成别的来源（导入的包目录等）。
//
// 拆分小屋为独立 app（Xolotl）时，hut 只带这三个接口走，
// 新壳各自提供一份实现即可，引擎与 UI 不需要改。

import 'package:flutter/services.dart' show rootBundle;

import 'hut_line.dart';

/// (a) 模型网关：给一句系统信封 + 本沙盒的会话历史 + 玩家这句话，
/// 返回 NPC 的一句回复原文；没有 key / 通道不可用时返回 null
/// （hut 只落盘不回复，绝不伪造台词）。台词校验在 controller 里做。
abstract interface class HutModelGateway {
  Future<String?> reply({
    required String system,
    required List<HutChatMessage> history,
    required String userText,
  });
}

/// 把一个现成的 [HutLineReplyFn] 函数包成网关——旧注册方式的适配器。
class HutReplyFnGateway implements HutModelGateway {
  const HutReplyFnGateway(this._fn);

  final HutLineReplyFn _fn;

  @override
  Future<String?> reply({
    required String system,
    required List<HutChatMessage> history,
    required String userText,
  }) =>
      _fn(system: system, history: history, userText: userText);
}

/// (b) 设置存储：hut 需要读到的开关。只读——写开关是宿主设置页的事。
abstract interface class HutSettingsStore {
  /// 角色主动消息（心跳）总开关。
  bool get proactiveEnabled;
}

/// (c) 资源根：包内一切文本（manifest / 规则 / 人设 / 立绘清单）从这里读。
/// 路径都是包内相对路径，例如 'manifest.json'、'persona/bunji_zh.md'。
abstract interface class HutAssetRoot {
  Future<String> loadText(String relativePath);

  /// 某 NPC 的立绘目录（资源路径前缀），assetFor 在其后拼文件名。
  String spriteDir(String npcId);
}

/// 默认实现：随包资源，根在 assets/hut/。
class BundledHutAssetRoot implements HutAssetRoot {
  const BundledHutAssetRoot([this.prefix = 'assets/hut']);

  final String prefix;

  @override
  Future<String> loadText(String relativePath) =>
      rootBundle.loadString('$prefix/$relativePath');

  @override
  String spriteDir(String npcId) => '$prefix/sprites/$npcId';
}

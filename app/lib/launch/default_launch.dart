// 默认启动画面：把打包进 App 的 GIF 落成一次性的「自定义启动画面」。
//
// dsh-go 的启动画面有两条路：内置的鲸鱼动画（lib/launch/whale_motion.dart），
// 或用户在设置里自选的图片/动图/短片（CustomLaunch，存在 App 私有目录）。
// Tobimaru 用的是后者：首次启动时把 assets/launch/tobimaru_launch.gif 写进
// <support>/launch/，并落一条 launch_custom 设置——之后走的都是原有通路，
// 不需要改动画、渲染或导入逻辑。

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show rootBundle;
import 'package:path_provider/path_provider.dart';

import 'custom_launch.dart';

/// 只在用户还没设置过自己的启动画面时写入一次；失败就退回内置动画，不阻塞启动。
Future<void> seedDefaultLaunchScreen() async {
  try {
    final existing = await CustomLaunch.load();
    if (existing != null) {
      // 已装的机器上，种下的默认动画还是旧的铺满适配：动画是横幅的，
      // 铺满会放大裁切超出屏幕。只修正我们种下的这一条（居中、完整显示），
      // 用户自选的启动画面不动。
      if (existing.path.endsWith('/default-launch.gif') && existing.fit != LaunchFit.center) {
        await CustomLaunch.save(existing.copyWith(fit: LaunchFit.center));
      }
      return;
    }

    final data = await rootBundle.load('assets/launch/tobimaru_launch.gif');
    final bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);

    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    final width = frame.image.width;
    final height = frame.image.height;
    frame.image.dispose();
    codec.dispose();

    final dir = Directory('${(await getApplicationSupportDirectory()).path}/launch');
    await dir.create(recursive: true);
    final file = File('${dir.path}/default-launch.gif');
    await file.writeAsBytes(bytes, flush: true);

    await CustomLaunch.save(
      CustomLaunch(
        kind: LaunchMediaKind.animation,
        path: file.path,
        width: width,
        height: height,
        bytes: bytes.length,
        // 横幅动画：居中完整显示，不铺满裁切。
        fit: LaunchFit.center,
        backdrop: LaunchBackdrop.white,
      ),
    );
  } catch (_) {
    // 读不到就用内置动画。
  }
}

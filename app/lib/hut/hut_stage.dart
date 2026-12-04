// 舞台：立绘进场 / 退场 / 独处时留空。
//
// 角色离开 → 向左或向右淡出并平移出场；再次出现 → 从同一侧滑回。
// 没有立绘时舞台留空，只显示旁白——这是「一个人待着」的状态。

import 'package:flutter/material.dart';

enum HutExitSide { left, right }

class HutStage extends StatelessWidget {
  const HutStage({
    super.key,
    required this.spriteAsset,
    this.exitSide = HutExitSide.left,
    this.alone = false,
  });

  /// 当前说话人的立绘；null = 舞台留空（独处）。
  final String? spriteAsset;

  /// 退场方向：他走的时候往哪边消失。
  final HutExitSide exitSide;

  /// 独处态：没有人，只有屋子。
  final bool alone;

  @override
  Widget build(BuildContext context) {
    final show = spriteAsset != null && !alone;
    final dx = exitSide == HutExitSide.left ? -0.35 : 0.35;

    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          // 屋子里那点东西：换场景图时只换这一层。
          const _RoomBackdrop(),
          Positioned.fill(
            bottom: 120,
            child: AnimatedSlide(
              duration: const Duration(milliseconds: 420),
              curve: Curves.easeInOutCubic,
              offset: show ? Offset.zero : Offset(dx, 0.04),
              child: AnimatedOpacity(
                duration: const Duration(milliseconds: 320),
                opacity: show ? 1 : 0,
                child: show
                    ? Image.asset(
                        spriteAsset!,
                        alignment: Alignment.bottomCenter,
                        fit: BoxFit.contain,
                        errorBuilder: (_, _, _) => const SizedBox.shrink(),
                      )
                    : const SizedBox.shrink(),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RoomBackdrop extends StatelessWidget {
  const _RoomBackdrop();

  @override
  Widget build(BuildContext context) {
    return const DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF1B1A18), Color(0xFF2A2724), Color(0xFF171514)],
        ),
      ),
    );
  }
}

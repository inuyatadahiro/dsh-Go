// 小屋的常驻层：Day 徽标、选项、紧急倒计时。叠在舞台之上，不参与聊天布局。

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'hut_chrome.dart';
import 'hut_engine.dart';
import 'hut_room_controller.dart';

class HutOverlay extends ConsumerWidget {
  const HutOverlay({super.key, required this.edge});

  /// 左右安全边距。
  final double edge;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snap = ref.watch(hutRoomProvider).snapshot;
    if (snap == null) return const SizedBox.shrink();
    final ctrl = ref.read(hutRoomProvider.notifier);

    return Positioned.fill(
      child: IgnorePointer(
        ignoring: false,
        child: Stack(
          children: [
            Positioned(
              top: 8,
              left: edge,
              child: HutDayBadge(
                day: snap.day,
                totalDays: snap.totalDays,
                phase: switch (snap.time) {
                  'morning' => '早',
                  'noon' => '午',
                  _ => '夜',
                },
              ),
            ),
            if (snap.isUrgent)
              Positioned(
                top: 8,
                right: edge + 4,
                child: HutUrgentRing(
                  duration: const Duration(seconds: 30),
                  onTimeout: () => ctrl.timeout(),
                ),
              ),
            if (snap.choices.isNotEmpty)
              Positioned(
                left: 0,
                right: 0,
                bottom: 108,
                child: HutChoices(
                  labels: snap.choices,
                  urgent: snap.isUrgent,
                  onPick: (i) => ctrl.pick(i),
                ),
              ),
            if (snap.phase == HutPhase.narration && snap.choices.isEmpty)
              Positioned(
                left: 0,
                right: 0,
                bottom: 108,
                child: HutChoices(
                  labels: const ['……', '……', '……'],
                  onPick: (_) => ctrl.wait(),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

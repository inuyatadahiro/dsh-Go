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
                  // key 绑事件+场景：第二场紧急事件必然换一个新环，
                  // 不会复用一个已经 completed 的 State（旧 bug：环是空的、
                  // 超时永不触发）。时长只从引擎的 deadlineMs 来。
                  key: ValueKey('hut-urgent-${snap.eventId}-${snap.sceneId}'),
                  duration: Duration(
                    milliseconds: snap.deadlineMs ?? HutEngine.urgentWindowMs,
                  ),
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
            // 等待入口：旁白（没人）和 freeTalk（有人但没事件）时都要有，
            // 否则时间永远不走、下一天的事件永远不触发。
            if ((snap.phase == HutPhase.narration ||
                    snap.phase == HutPhase.freeTalk) &&
                snap.choices.isEmpty)
              Positioned(
                left: 0,
                right: 0,
                bottom: 108,
                child: HutChoices(
                  labels: const ['……', '……', '……'],
                  onPick: (_) => ctrl.wait(),
                ),
              ),
            // 事件结束时的一次黑场淡入：掩盖 transition 的状态切换。
            if (snap.transitionSeq > 0)
              Positioned.fill(
                child: IgnorePointer(
                  child: _FadeVeil(key: ValueKey(snap.transitionSeq)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 一次性的黑场：出现即满黑，300ms 淡出后不再绘制。
class _FadeVeil extends StatefulWidget {
  const _FadeVeil({super.key});

  @override
  State<_FadeVeil> createState() => _FadeVeilState();
}

class _FadeVeilState extends State<_FadeVeil>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
    value: 1,
  )..reverse();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) => ColoredBox(
        color: Color.fromARGB((_c.value * 255).round(), 0, 0, 0),
      ),
    );
  }
}

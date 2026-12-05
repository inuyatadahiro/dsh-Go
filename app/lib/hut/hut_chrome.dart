// 小屋的常驻控件：Day 徽标、选项行、紧急倒计时。

import 'dart:async';

import 'package:flutter/material.dart';

/// 左上角的日期徽标：和系统日期习惯一致，玩家一眼知道进度。
class HutDayBadge extends StatelessWidget {
  const HutDayBadge({super.key, required this.day, this.totalDays, this.phase});

  final int day;
  final int? totalDays;
  final String? phase;

  @override
  Widget build(BuildContext context) {
    final label = totalDays == null ? 'D$day' : 'D$day / $totalDays';
    return IgnorePointer(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: const Color(0x99000000),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: const Color(0x33FFFFFF)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.6,
                color: Color(0xFFF2EDE6),
              ),
            ),
            if (phase != null) ...[
              const SizedBox(width: 8),
              Text(
                phase!,
                style: const TextStyle(fontSize: 12, color: Color(0x99F2EDE6)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 选项行：一次最多四个，超过分两行；紧急时描边变红。
class HutChoices extends StatelessWidget {
  const HutChoices({
    super.key,
    required this.labels,
    required this.onPick,
    this.urgent = false,
  });

  final List<String> labels;
  final ValueChanged<int> onPick;
  final bool urgent;

  @override
  Widget build(BuildContext context) {
    if (labels.isEmpty) return const SizedBox.shrink();
    final borderColor = urgent ? const Color(0xFFE5796F) : const Color(0x55FFFFFF);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        alignment: WrapAlignment.center,
        children: [
          for (var i = 0; i < labels.length; i++)
            SizedBox(
              height: 44,
              child: OutlinedButton(
                onPressed: () => onPick(i),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFFF2EDE6),
                  backgroundColor: const Color(0x66000000),
                  side: BorderSide(color: borderColor, width: urgent ? 1.6 : 1),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                child: Text(labels[i], style: const TextStyle(fontSize: 15)),
              ),
            ),
        ],
      ),
    );
  }
}

/// 紧急倒计时环：跟 Ticker 走，不用 Timer（后台切回会错位）。
class HutUrgentRing extends StatefulWidget {
  const HutUrgentRing({
    super.key,
    required this.duration,
    required this.onTimeout,
    this.size = 28,
  });

  final Duration duration;
  final VoidCallback onTimeout;
  final double size;

  @override
  State<HutUrgentRing> createState() => _HutUrgentRingState();
}

class _HutUrgentRingState extends State<HutUrgentRing> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: widget.duration)
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) widget.onTimeout();
    })
    ..forward();

  @override
  void didUpdateWidget(HutUrgentRing old) {
    super.didUpdateWidget(old);
    // 同一个 State 被复用（key 没变但时长变了）时必须重起表：
    // 否则 controller 停在 completed，环是空的且超时永不再触发。
    if (old.duration != widget.duration) {
      _c.duration = widget.duration;
      _c.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) => CustomPaint(
          painter: _RingPainter(progress: 1 - _c.value),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({required this.progress});
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final stroke = size.width * 0.14;
    final bg = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = const Color(0x44E5796F);
    final fg = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFFE5796F);
    canvas.drawArc(rect.deflate(stroke / 2), 0, 6.28318, false, bg);
    canvas.drawArc(rect.deflate(stroke / 2), -1.5708, 6.28318 * progress, false, fg);
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.progress != progress;
}

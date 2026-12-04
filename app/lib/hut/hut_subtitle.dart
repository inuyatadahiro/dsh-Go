// 伙伴小屋的字幕带：不是聊天气泡，是"此刻正在说话"的字幕。
// 规格见 hut-pack/docs/ui-spec.md：横向渐变黑底、上下羽化、无圆角无边框。

import 'package:flutter/material.dart';

class HutSubtitle extends StatelessWidget {
  const HutSubtitle({
    super.key,
    required this.text,
    this.speakerAccent,
    this.italic = false,
    this.maxLines = 3,
  });

  /// 已由引擎解析成当前语言的文本。
  final String text;

  /// 说话人色条：换人时左侧出现 8dp 竖条；独处（旁白）时为 null。
  final Color? speakerAccent;

  /// 旁白用斜体。
  final bool italic;

  final int maxLines;

  @override
  Widget build(BuildContext context) {
    if (text.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final style = theme.textTheme.bodyLarge?.copyWith(
          fontSize: 17,
          height: 1.55,
          fontWeight: FontWeight.w400,
          color: const Color(0xFFF2EDE6),
          fontStyle: italic ? FontStyle.italic : FontStyle.normal,
          shadows: const [Shadow(blurRadius: 6, color: Color(0xCC000000))],
        ) ??
        const TextStyle(fontSize: 17, height: 1.55, color: Color(0xFFF2EDE6));

    return IgnorePointer(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0x00101010), Color(0xCC101010), Color(0xD8101010), Color(0x00101010)],
            stops: [0.0, 0.28, 0.72, 1.0],
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (speakerAccent != null)
              Container(
                width: 3,
                margin: const EdgeInsets.only(right: 12, top: 4, bottom: 4),
                decoration: BoxDecoration(
                  color: speakerAccent,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 120),
                transitionBuilder: (child, anim) => FadeTransition(
                  opacity: anim,
                  child: SlideTransition(
                    position: Tween<Offset>(
                      begin: const Offset(0, 0.04),
                      end: Offset.zero,
                    ).animate(anim),
                    child: child,
                  ),
                ),
                child: Text(
                  text,
                  key: ValueKey(text),
                  style: style,
                  maxLines: maxLines,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// 挂载包模式的「手机」：右下角一个按钮，点开是半屏浮窗，不是全屏糊脸。
//
// 浮窗是舞台里的一台小手机：桌面上有相机 / 短信 / 相册 / 钱包
//（占位，点不开，只给一个「还没做」的回执）和 LINE（真的）。
// LINE 只能联系在剧情里已经认识的人；会话内容只进对方的沙盒。

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'hut_line.dart';
import 'hut_room_controller.dart';

String hutTimeLabel(String time) => switch (time) {
      'morning' => '早',
      'noon' => '午',
      _ => '夜',
    };

const _ink = Color(0xFFF2EDE6);
const _inkDim = Color(0x99F2EDE6);

class HutPhoneDock extends ConsumerStatefulWidget {
  const HutPhoneDock({super.key});

  @override
  ConsumerState<HutPhoneDock> createState() => _HutPhoneDockState();
}

class _HutPhoneDockState extends ConsumerState<HutPhoneDock> {
  bool _open = false;
  bool _inLine = false;
  String? _threadNpc;
  String? _toast;
  Timer? _toastTimer;

  @override
  void dispose() {
    _toastTimer?.cancel();
    super.dispose();
  }

  void _showToast(String msg) {
    _toastTimer?.cancel();
    setState(() => _toast = msg);
    _toastTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _toast = null);
    });
  }

  void _close() => setState(() {
        _open = false;
        _inLine = false;
        _threadNpc = null;
      });

  @override
  Widget build(BuildContext context) {
    final room = ref.watch(hutRoomProvider);
    final snap = room.snapshot;
    if (snap == null) return const SizedBox.shrink();
    final unread = room.contacts.fold<int>(0, (a, c) => a + c.unread);
    final size = MediaQuery.sizeOf(context);
    var panelH = size.height * 0.52;
    final maxH = size.height - 320;
    if (panelH > maxH) panelH = maxH;
    if (panelH < 240) panelH = 240;

    return Stack(
      fit: StackFit.expand,
      children: [
        if (_open)
          Positioned.fill(
            child: GestureDetector(
              onTap: _close,
              child: const ColoredBox(color: Color(0x2E000000)),
            ),
          ),
        if (_open)
          Positioned(
            right: 12,
            bottom: 256,
            child: _PhonePanel(
              width: (size.width - 24).clamp(280.0, 350.0),
              height: panelH,
              title: _threadNpc != null
                  ? (room.contacts
                      .where((c) => c.npcId == _threadNpc)
                      .map((c) => c.name)
                      .firstOrNull ?? 'LINE')
                  : _inLine
                      ? 'LINE'
                      : 'D${snap.day} · ${hutTimeLabel(snap.time)}',
              onClose: _close,
              onBack: _inLine
                  ? () => setState(() {
                        if (_threadNpc != null) {
                          _threadNpc = null;
                        } else {
                          _inLine = false;
                        }
                      })
                  : null,
              toast: _toast,
              child: _threadNpc != null
                  ? _LineThread(
                      key: ValueKey(_threadNpc),
                      npcId: _threadNpc!,
                      onFailed: () => _showToast('没发出去，再试试'),
                      onStoredOnly: () => _showToast('消息存下了，但模型暂时回不了'),
                    )
                  : _inLine
                      ? _LineContacts(
                          contacts: [
                            for (final c in room.contacts)
                              if (c.met) c,
                          ],
                          onOpen: (id) => setState(() => _threadNpc = id),
                        )
                      : _PhoneHome(
                          lineUnread: unread,
                          onLine: () => setState(() => _inLine = true),
                          onPlaceholder: (name) => _showToast('「$name」还没做'),
                        ),
            ),
          ),
        Positioned(
          right: 14,
          bottom: 192,
          child: _PhoneButton(
            unread: unread,
            open: _open,
            onTap: () => setState(() => _open = !_open),
          ),
        ),
      ],
    );
  }
}

class _PhoneButton extends StatelessWidget {
  const _PhoneButton({required this.unread, required this.open, required this.onTap});

  final int unread;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: const Color(0xE61C1B1A),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0x55FFFFFF)),
              boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 10, offset: Offset(0, 3))],
            ),
            child: Icon(
              open ? Icons.smartphone : Icons.phone_iphone,
              color: _ink,
              size: 26,
            ),
          ),
          if (unread > 0)
            Positioned(
              top: -4,
              right: -4,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFFE5484D),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '$unread',
                  style: const TextStyle(fontSize: 11, color: Colors.white, fontWeight: FontWeight.w700),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _PhonePanel extends StatelessWidget {
  const _PhonePanel({
    required this.width,
    required this.height,
    required this.title,
    required this.onClose,
    required this.child,
    this.onBack,
    this.toast,
  });

  final double width;
  final double height;
  final String title;
  final VoidCallback onClose;
  final VoidCallback? onBack;
  final String? toast;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: const Color(0xF2141311),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0x44FFFFFF)),
        boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 24, offset: Offset(0, 8))],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: Column(
          children: [
            // 手机自己的状态栏：标题 + 关闭。
            Container(
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
              color: const Color(0xFF1E1C1A),
              child: Row(
                children: [
                  if (onBack != null)
                    IconButton(
                      icon: const Icon(Icons.arrow_back_ios_new, size: 16, color: _ink),
                      onPressed: onBack,
                      visualDensity: VisualDensity.compact,
                    )
                  else
                    const SizedBox(width: 40),
                  Expanded(
                    child: Text(
                      title,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: _ink, letterSpacing: 0.5),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, size: 18, color: _ink),
                    onPressed: onClose,
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
            ),
            Expanded(child: child),
            if (toast != null)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                color: const Color(0xFF2A2724),
                child: Text(
                  toast!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12, color: _inkDim),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 手机桌面：图标网格。占位应用点不开，LINE 是真的，钱包是占位
/// （将来若做工资/付款系统，从这里进——现在只是个图标）。
class _PhoneHome extends StatelessWidget {
  const _PhoneHome({required this.lineUnread, required this.onLine, required this.onPlaceholder});

  final int lineUnread;
  final VoidCallback onLine;
  final ValueChanged<String> onPlaceholder;

  @override
  Widget build(BuildContext context) {
    return GridView.count(
      crossAxisCount: 4,
      padding: const EdgeInsets.all(14),
      mainAxisSpacing: 14,
      crossAxisSpacing: 10,
      childAspectRatio: 0.8,
      children: [
        _AppIcon(icon: Icons.photo_camera, label: '相机', color: const Color(0xFF5B7A99), onTap: () => onPlaceholder('相机')),
        _AppIcon(icon: Icons.sms, label: '短信', color: const Color(0xFF6B8E5A), onTap: () => onPlaceholder('短信')),
        _AppIcon(icon: Icons.photo_library, label: '相册', color: const Color(0xFF8E6BA8), onTap: () => onPlaceholder('相册')),
        _AppIcon(
          icon: Icons.chat,
          label: 'LINE',
          color: const Color(0xFF3FA34D),
          badge: lineUnread,
          onTap: onLine,
        ),
        _AppIcon(icon: Icons.account_balance_wallet, label: '钱包', color: const Color(0xFFB08A3C), onTap: () => onPlaceholder('钱包')),
      ],
    );
  }
}

class _AppIcon extends StatelessWidget {
  const _AppIcon({required this.icon, required this.label, required this.color, required this.onTap, this.badge = 0});

  final IconData icon;
  final String label;
  final Color color;
  final int badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                width: 50,
                height: 50,
                decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(13)),
                child: Icon(icon, color: Colors.white, size: 26),
              ),
              if (badge > 0)
                Positioned(
                  top: -4,
                  right: -4,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    decoration: BoxDecoration(color: const Color(0xFFE5484D), borderRadius: BorderRadius.circular(999)),
                    child: Text('$badge', style: const TextStyle(fontSize: 10, color: Colors.white, fontWeight: FontWeight.w700)),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 5),
          Text(label, style: const TextStyle(fontSize: 11, color: _ink)),
        ],
      ),
    );
  }
}

/// LINE 联系人：只列已经认识的人。
class _LineContacts extends StatelessWidget {
  const _LineContacts({required this.contacts, required this.onOpen});

  final List<HutContact> contacts;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) {
    if (contacts.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(20),
          child: Text(
            '还没认识任何人。\n先在剧情里见过面，通讯录里才会出现。',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: _inkDim, height: 1.6),
          ),
        ),
      );
    }
    return ListView(
      children: [
        for (final c in contacts)
          ListTile(
            onTap: () => onOpen(c.npcId),
            leading: _Avatar(contact: c, size: 42),
            title: Text(c.name, style: const TextStyle(fontSize: 14, color: _ink)),
            subtitle: Text(
              c.last?.text ?? '（还没聊过）',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, color: _inkDim),
            ),
            trailing: c.unread > 0
                ? Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(color: const Color(0xFFE5484D), borderRadius: BorderRadius.circular(999)),
                    child: Text('${c.unread}', style: const TextStyle(fontSize: 11, color: Colors.white, fontWeight: FontWeight.w700)),
                  )
                : (c.last == null
                    ? null
                    : Text(
                        'D${c.last!.day} ${hutTimeLabel(c.last!.time)}',
                        style: const TextStyle(fontSize: 11, color: _inkDim),
                      )),
          ),
      ],
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.contact, required this.size});

  final HutContact contact;
  final double size;

  @override
  Widget build(BuildContext context) {
    final asset = contact.avatarAsset;
    return ClipOval(
      child: Container(
        width: size,
        height: size,
        color: const Color(0xFF3A3733),
        child: asset == null
            ? Center(
                child: Text(
                  contact.name.isEmpty ? '？' : contact.name.substring(0, 1),
                  style: TextStyle(fontSize: size * 0.42, color: _ink),
                ),
              )
            : Image.asset(
                asset,
                fit: BoxFit.cover,
                alignment: Alignment.topCenter,
                errorBuilder: (_, _, _) => Center(
                  child: Text(
                    contact.name.isEmpty ? '？' : contact.name.substring(0, 1),
                    style: TextStyle(fontSize: size * 0.42, color: _ink),
                  ),
                ),
              ),
      ),
    );
  }
}

/// LINE 会话：气泡 + 输入。发送写入对方沙盒；回复（阶段4）到达后
/// 会经 contacts 刷新自动出现在这里。
class _LineThread extends ConsumerStatefulWidget {
  const _LineThread({super.key, required this.npcId, required this.onFailed, required this.onStoredOnly});

  final String npcId;
  final VoidCallback onFailed;
  final VoidCallback onStoredOnly;

  @override
  ConsumerState<_LineThread> createState() => _LineThreadState();
}

class _LineThreadState extends ConsumerState<_LineThread> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(hutRoomProvider.notifier).markThreadRead(widget.npcId);
      _toBottom();
    });
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _toBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    _input.clear();
    final ctrl = ref.read(hutRoomProvider.notifier);
    final result = await ctrl.sendLineMessage(widget.npcId, text);
    if (!mounted) return;
    setState(() => _sending = false);
    switch (result) {
      case HutLineSendResult.failed:
        widget.onFailed();
      case HutLineSendResult.storedOnly:
        widget.onStoredOnly();
      case HutLineSendResult.replied:
        break;
    }
    await ctrl.markThreadRead(widget.npcId);
    _toBottom();
  }

  @override
  Widget build(BuildContext context) {
    final room = ref.watch(hutRoomProvider);
    final contact = room.contacts.where((c) => c.npcId == widget.npcId).firstOrNull;
    final messages = contact?.messages ?? const <HutChatMessage>[];
    _toBottom();
    return Column(
      children: [
        Expanded(
          child: ListView.builder(
            controller: _scroll,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            itemCount: messages.length,
            itemBuilder: (context, i) {
              final m = messages[i];
              final showStamp = i == 0 ||
                  messages[i - 1].day != m.day ||
                  messages[i - 1].time != m.time;
              return Column(
                children: [
                  if (showStamp)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8, top: 2),
                      child: Text(
                        'D${m.day} · ${hutTimeLabel(m.time)}',
                        style: const TextStyle(fontSize: 10, color: _inkDim),
                      ),
                    ),
                  _Bubble(message: m),
                ],
              );
            },
          ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 10),
          color: const Color(0xFF1E1C1A),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _input,
                  style: const TextStyle(fontSize: 14, color: _ink),
                  decoration: InputDecoration(
                    hintText: '发消息…',
                    hintStyle: const TextStyle(color: _inkDim),
                    isDense: true,
                    filled: true,
                    fillColor: const Color(0xFF2A2724),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(18),
                      borderSide: BorderSide.none,
                    ),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                  ),
                  onSubmitted: (_) => _send(),
                ),
              ),
              const SizedBox(width: 6),
              IconButton(
                icon: Icon(Icons.send, size: 20, color: _sending ? _inkDim : const Color(0xFF7BC950)),
                onPressed: _sending ? null : _send,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.message});

  final HutChatMessage message;

  @override
  Widget build(BuildContext context) {
    final mine = !message.fromNpc;
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        constraints: const BoxConstraints(maxWidth: 240),
        decoration: BoxDecoration(
          color: mine ? const Color(0xFF7BC950) : const Color(0xFF33302C),
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(14),
            topRight: const Radius.circular(14),
            bottomLeft: Radius.circular(mine ? 14 : 4),
            bottomRight: Radius.circular(mine ? 4 : 14),
          ),
        ),
        child: Text(
          message.text,
          style: TextStyle(fontSize: 14, height: 1.4, color: mine ? const Color(0xFF12240A) : _ink),
        ),
      ),
    );
  }
}

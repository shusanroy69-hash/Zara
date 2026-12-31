import 'package:flutter/material.dart';

import 'glass_ui.dart';
import 'main.dart' show ChatScreen, SettingsScreen;
import 'reports_screen.dart';
import 'zara_plus.dart';

// ======================================================================
//  HOME: three tabs on a floating bar at the bottom
//  Reports (left)  |  Chat (middle, opens first)  |  Skills (right, the old Settings page)
// ======================================================================

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 1;
  final Set<int> _seen = {1};

  // Opened as digital assistant: show the chat tab.
  void _onAssist() {
    if (!mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
    if (_tab != 1) _go(1);
  }

  @override
  void initState() {
    super.initState();
    ZaraPlus.assist.addListener(_onAssist);
  }

  @override
  void dispose() {
    ZaraPlus.assist.removeListener(_onAssist);
    super.dispose();
  }

  void _go(int i) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _tab = i;
      _seen.add(i);
    });
  }

  Widget _btn(int i, IconData on, IconData off, String label) {
    final fg = fgOf(context);
    final sel = _tab == i;
    return Expanded(
      child: Pop(
        onTap: () => _go(i),
        child: SizedBox(
          height: 44,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  color: sel ? fg.withAlpha(30) : Colors.transparent,
                ),
                child: Icon(sel ? on : off, size: 22, color: sel ? fg : fg.withAlpha(140)),
              ),
              const SizedBox(height: 1),
              Text(
                label,
                style: TextStyle(
                  fontSize: 10.5,
                  decoration: TextDecoration.none,
                  fontWeight: sel ? FontWeight.w700 : FontWeight.w500,
                  color: sel ? fg : fg.withAlpha(140),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.of(context).viewInsets.bottom > 0;
    return Material(
      type: MaterialType.transparency,
      child: Column(
      children: [
        Expanded(
          child: IndexedStack(
            index: _tab,
            children: [
              _seen.contains(0) ? const ReportsScreen() : const SizedBox.shrink(),
              const ChatScreen(),
              _seen.contains(2) ? const SettingsScreen(embedded: true) : const SizedBox.shrink(),
            ],
          ),
        ),
        ValueListenableBuilder<bool>(
          valueListenable: ZaraPlus.drawerOpen,
          builder: (context, drawer, _) => keyboard || drawer ? const SizedBox.shrink() : SafeArea(
            top: false,
            child: Container(
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: fgOf(context).withAlpha(22), width: 0.6)),
              ),
              padding: const EdgeInsets.fromLTRB(18, 4, 18, 0),
              child: Row(
                children: [
                  _btn(0, Icons.article_rounded, Icons.article_outlined, 'Reports'),
                  _btn(1, Icons.chat_bubble_rounded, Icons.chat_bubble_outline_rounded, 'Chat'),
                  _btn(2, Icons.auto_awesome_rounded, Icons.auto_awesome_outlined, 'Skills'),
                ],
              ),
            ),
          ),
        ),
      ],
    ));
  }
}

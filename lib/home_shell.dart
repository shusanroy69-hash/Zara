import 'package:flutter/material.dart';

import 'glass_ui.dart';
import 'main.dart' show ChatScreen, SettingsScreen;
import 'reports_screen.dart';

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

  void _go(int i) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _tab = i;
      _seen.add(i);
    });
  }

  Widget _btn(int i, IconData icon, String label) {
    final fg = fgOf(context);
    final on = _tab == i;
    return Expanded(
      child: Pop(
        onTap: () => _go(i),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          height: 46,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(23),
            color: on ? fg.withAlpha(34) : Colors.transparent,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 22, color: on ? fg : fg.withAlpha(150)),
              const SizedBox(height: 1),
              Text(label,
                  style: TextStyle(fontSize: 10.5, decoration: TextDecoration.none, fontWeight: on ? FontWeight.w700 : FontWeight.w500, color: on ? fg : fg.withAlpha(150))),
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
        if (!keyboard)
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(28, 0, 28, 6),
              child: Glass(
                radius: 30,
                padding: const EdgeInsets.all(5),
                child: Row(
                  children: [
                    _btn(0, Icons.article_outlined, 'Reports'),
                    _btn(1, Icons.chat_bubble_outline_rounded, 'Chat'),
                    _btn(2, Icons.auto_awesome_outlined, 'Skills'),
                  ],
                ),
              ),
            ),
          ),
      ],
    ));
  }
}

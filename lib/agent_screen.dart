import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'glass_ui.dart';
import 'zara_plus.dart';

// ======================================================================
//  SETTINGS  (opened from the chat history drawer)
// ======================================================================
class AgentSettingsScreen extends StatefulWidget {
  const AgentSettingsScreen({super.key});

  @override
  State<AgentSettingsScreen> createState() => _AgentSettingsScreenState();
}

class _AgentSettingsScreenState extends State<AgentSettingsScreen> with WidgetsBindingObserver {
  bool _agent = false;
  bool _overlay = false;
  bool _fast = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load();
  }

  Future<void> _load() async {
    final agent = await ZaraPlus.agentOn();
    final overlay = await ZaraPlus.overlayAllowed();
    final p = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _agent = agent;
      _overlay = overlay;
      _fast = p.getBool(ZaraPlus.fastVoiceKey) ?? true;
    });
  }

  void _note(String text) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Widget _card(Color fg, String title, String text, Widget? trailing, [List<Widget> below = const []]) => Container(
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Zt.surface(isDark(context)),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Zt.line(isDark(context))),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(title, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: fg))),
                if (trailing != null) trailing,
              ],
            ),
            const SizedBox(height: 6),
            Text(text, style: TextStyle(fontSize: 13.5, height: 1.4, color: fg.withAlpha(170))),
            ...below,
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final fg = fgOf(context);
    return Scaffold(
      backgroundColor: Zt.bg(isDark(context)),
      appBar: AppBar(title: const Text('Settings'), backgroundColor: Colors.transparent),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          _card(
            fg,
            'Zara AI Agent Mode',
            'Turn this on to use Zara as your phone assistant, like Google Assistant. Zara gets her own assistant panel '
                'that opens over any screen: hold the Home or Side button (depends on your phone) or tap the Zara tile in '
                'Quick Settings. Live starts by itself, so you can just talk. Zara answers and does the task.',
            Switch(
              value: _agent,
              onChanged: (v) async {
                setState(() => _agent = v);
                await ZaraPlus.setAgent(v);
              },
            ),
            [
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: ZaraPlus.openAssistSettings,
                icon: const Icon(Icons.assistant_outlined, size: 18),
                label: const Text('Choose Zara as digital assistant'),
              ),
            ],
          ),
          _card(
            fg,
            'Quick Settings shortcut',
            'Add a Zara Assistant tile next to Wi-Fi and Bluetooth in your quick panel. You can move and resize it there.',
            null,
            [
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () async {
                  final r = await ZaraPlus.addTile();
                  _note(r == 'added'
                      ? 'Zara tile added to Quick Settings.'
                      : r == 'already'
                          ? 'The tile is already in Quick Settings.'
                          : r == 'no'
                              ? 'The tile was not added.'
                              : 'Open the quick panel, tap Edit, and drag "Zara Assistant" in.');
                },
                icon: const Icon(Icons.add_box_outlined, size: 18),
                label: const Text('Add to Quick Settings'),
              ),
            ],
          ),
          _card(
            fg,
            'Display over other apps',
            'When Zara opens an app for you, a small see-through "Opened by Zara" strip with "Back to Zara" is shown. '
                'Zara opens apps only after you allow this.',
            Icon(_overlay ? Icons.check_circle_rounded : Icons.error_outline_rounded, color: _overlay ? const Color(0xFF2BB673) : const Color(0xFFF5A524)),
            [
              const SizedBox(height: 12),
              OutlinedButton(onPressed: ZaraPlus.askOverlay, child: Text(_overlay ? 'Change permission' : 'Allow')),
            ],
          ),
          _card(
            fg,
            'Fast voice in Live',
            'On: Zara starts speaking with your phone voice as soon as the first sentence is ready. '
                'Off: she waits for the full answer and uses the natural voice.',
            Switch(
              value: _fast,
              onChanged: (v) async {
                setState(() => _fast = v);
                final p = await SharedPreferences.getInstance();
                await p.setBool(ZaraPlus.fastVoiceKey, v);
              },
            ),
          ),
        ],
      ),
    );
  }
}

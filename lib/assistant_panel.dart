import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import 'voice_input.dart';

// ======================================================================
//  ZARA ASSISTANT PANEL
//  Opens over the current screen (Home button held). A thin moving light runs
//  round the whole screen so it is clear Zara is listening; a small dock sits
//  at the bottom. Zara's own look.
// ======================================================================

const _saffron = Color(0xFFFF9F45);
const _rose = Color(0xFFFF4D7E);
const _teal = Color(0xFF1FD6B5);
const _gold = Color(0xFFFFD166);
const _ink = Color(0xF2151119);

class AssistantPanel extends StatefulWidget {
  final Widget? messages; // null = nothing said yet
  final List<Widget> players;
  final TextEditingController controller;
  final ValueListenable<List<double>> wave;
  final bool signedIn;
  final bool listening;
  final bool writing; // voice is being turned into text
  final bool thinking;
  final bool speaking;
  final bool live;
  final VoidCallback onSend;
  final VoidCallback onMic;
  final VoidCallback onLive;
  final VoidCallback onClose;
  final VoidCallback onOpenApp;

  const AssistantPanel({
    super.key,
    required this.messages,
    required this.players,
    required this.controller,
    required this.wave,
    required this.signedIn,
    required this.listening,
    required this.writing,
    required this.thinking,
    required this.speaking,
    required this.live,
    required this.onSend,
    required this.onMic,
    required this.onLive,
    required this.onClose,
    required this.onOpenApp,
  });

  @override
  State<AssistantPanel> createState() => _AssistantPanelState();
}

class _AssistantPanelState extends State<AssistantPanel> with SingleTickerProviderStateMixin {
  late final AnimationController _a = AnimationController(vsync: this, duration: const Duration(seconds: 6))..repeat();

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  String get _status {
    if (!widget.signedIn) return 'पहले Zara ऐप खोलकर sign in कीजिए';
    if (widget.listening) return 'सुन रही हूँ…';
    if (widget.writing) return 'समझ रही हूँ…';
    if (widget.thinking) return 'कर रही हूँ…';
    if (widget.speaking) return 'बोल रही हूँ…';
    return widget.live ? 'Live चालू है' : 'बताइए, क्या करूँ?';
  }

  Widget _round(IconData icon, String tip, VoidCallback onTap, {double size = 40, Color? color}) => Tooltip(
        message: tip,
        child: InkResponse(
          onTap: onTap,
          radius: size / 1.6,
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(shape: BoxShape.circle, color: color ?? Colors.white.withAlpha(16)),
            child: Icon(icon, color: Colors.white, size: size * 0.5),
          ),
        ),
      );

  Widget _dock(BuildContext context) {
    final hasTalk = widget.messages != null;
    return GestureDetector(
      onTap: () {},
      // swipe down closes
      onVerticalDragEnd: (d) {
        if ((d.primaryVelocity ?? 0) > 500) widget.onClose();
      },
      child: Container(
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
        decoration: BoxDecoration(
          color: _ink,
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(34),
            topRight: Radius.circular(12),
            bottomLeft: Radius.circular(12),
            bottomRight: Radius.circular(34),
          ),
          border: Border.all(color: _saffron.withAlpha(70)),
          boxShadow: const [BoxShadow(color: Color(0x80000000), blurRadius: 24, offset: Offset(0, 8))],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Container(
                  width: 10,
                  height: 10,
                  decoration: const BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(colors: [_saffron, _rose])),
                ),
                const SizedBox(width: 8),
                const Text('Zara', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(_status, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Colors.white.withAlpha(160), fontSize: 12.5)),
                ),
                _round(Icons.open_in_new_rounded, 'Open Zara', widget.onOpenApp, size: 34),
                const SizedBox(width: 8),
                _round(Icons.close_rounded, 'Close', widget.onClose, size: 34),
              ],
            ),
            if (hasTalk)
              Flexible(
                child: Padding(padding: const EdgeInsets.only(top: 8), child: widget.messages),
              ),
            ...widget.players,
            const SizedBox(height: 8),
            if (widget.listening)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: LiveWave(levels: widget.wave, color: _saffron, height: 28),
              ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(color: Colors.white.withAlpha(14), borderRadius: BorderRadius.circular(18)),
              child: TextField(
                controller: widget.controller,
                minLines: 1,
                maxLines: 3,
                style: const TextStyle(color: Colors.white, fontSize: 16),
                cursorColor: _saffron,
                decoration: InputDecoration(
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  hintText: 'यहाँ लिखिए…',
                  hintStyle: TextStyle(color: Colors.white.withAlpha(110)),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                InkWell(
                  onTap: widget.onLive,
                  borderRadius: BorderRadius.circular(22),
                  child: Container(
                    height: 44,
                    width: 92,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(22),
                      color: widget.live ? _teal : Colors.white.withAlpha(16),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(widget.live ? Icons.stop_rounded : Icons.graphic_eq_rounded, size: 20, color: widget.live ? Colors.black : _teal),
                        const SizedBox(width: 6),
                        Text('Live', style: TextStyle(color: widget.live ? Colors.black : Colors.white, fontWeight: FontWeight.w700)),
                      ],
                    ),
                  ),
                ),
                Tooltip(
                  message: 'Speak',
                  child: InkResponse(
                    onTap: widget.onMic,
                    radius: 38,
                    child: Container(
                      width: 58,
                      height: 58,
                      decoration: const BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(colors: [_saffron, _rose])),
                      child: Icon(widget.listening ? Icons.check_rounded : Icons.mic_rounded, color: Colors.white, size: 28),
                    ),
                  ),
                ),
                SizedBox(
                  width: 92,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: _round(Icons.arrow_upward_rounded, 'Send', widget.onSend, size: 44),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        children: [
          // tap on the free part of the screen closes the panel
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onClose,
              child: const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(begin: Alignment.center, end: Alignment.bottomCenter, colors: [Color(0x00000000), Color(0x99000000)]),
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(animation: _a, builder: (_, __) => CustomPaint(painter: _EdgeLight(_a.value))),
            ),
          ),
          SafeArea(
            child: Align(
              alignment: Alignment.bottomCenter,
              child: LayoutBuilder(
                builder: (context, c) => ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: c.maxHeight * 0.85, maxWidth: 560),
                  child: _dock(context),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// A soft glow on all four edges, with two brighter lights chasing each other round.
class _EdgeLight extends CustomPainter {
  final double t;
  _EdgeLight(this.t);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(3);
    final shape = RRect.fromRectAndRadius(rect, const Radius.circular(28));
    final shader = SweepGradient(
      colors: const [_saffron, _rose, _gold, _teal, _saffron],
      transform: GradientRotation(t * 2 * math.pi),
    ).createShader(rect);

    final breathe = 0.75 + 0.25 * math.sin(t * 4 * math.pi);
    canvas.drawRRect(
      shape,
      Paint()
        ..shader = shader
        ..style = PaintingStyle.stroke
        ..strokeWidth = 14 * breathe
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12),
    );
    canvas.drawRRect(
      shape,
      Paint()
        ..shader = shader
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3,
    );

    for (final m in (Path()..addRRect(shape)).computeMetrics()) {
      for (final start in [t, t + 0.5]) {
        final from = (start % 1) * m.length;
        final len = m.length * 0.08;
        final comet = Path()..addPath(m.extractPath(from, math.min(from + len, m.length)), Offset.zero);
        if (from + len > m.length) comet.addPath(m.extractPath(0, from + len - m.length), Offset.zero);
        canvas.drawPath(
          comet,
          Paint()
            ..color = Colors.white.withAlpha(220)
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = 5
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _EdgeLight old) => old.t != t;
}

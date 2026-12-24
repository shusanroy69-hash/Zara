import 'dart:math';
import 'package:flutter/material.dart';

// false = Solar (light), true = Lunar (dark)
final darkMode = ValueNotifier<bool>(false);

bool isDark(BuildContext c) => Theme.of(c).brightness == Brightness.dark;
Color fgOf(BuildContext c) =>
    isDark(c) ? Colors.white : const Color(0xFF14213D);

// ======================================================================
//  LIQUID GLASS
//  Clear glass (no blur, no coloured borders): the picture behind stays visible and only the
//  edges bend / reflect the light. Everything in the app is built from the widgets below.
// ======================================================================

Color _mix(Color light, Color dark, double d) => Color.lerp(light, dark, d)!;

// ---------- background: slowly drifting colour waves (this is what the glass refracts) ----------
class GlassBackground extends StatefulWidget {
  final bool dark;
  const GlassBackground({super.key, required this.dark});

  @override
  State<GlassBackground> createState() => _GlassBackgroundState();
}

class _GlassBackgroundState extends State<GlassBackground>
    with SingleTickerProviderStateMixin {
  // One slow loop. The picture is only redrawn ~8 times a second (the motion is very slow),
  // so the glass above it is not re-blurred every frame and the app stays smooth.
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(seconds: 60))
        ..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(end: widget.dark ? 1.0 : 0.0),
        duration: const Duration(milliseconds: 600),
        builder: (_, d, __) => AnimatedBuilder(
          animation: _c,
          builder: (_, __) => CustomPaint(
            size: Size.infinite,
            painter: _WavesPainter((_c.value * 480).floor() / 480.0, d),
          ),
        ),
      ),
    );
  }
}

class _WavesPainter extends CustomPainter {
  final double t; // 0..1 loop
  final double d; // 0 = light theme, 1 = dark theme
  _WavesPainter(this.t, this.d);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final rect = Offset.zero & size;
    final a = 2 * pi * t;

    // base
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            _mix(const Color(0xFFCFE2FA), const Color(0xFF020824), d),
            _mix(const Color(0xFF93BDF2), const Color(0xFF07185F), d),
            _mix(const Color(0xFFB9D5F7), const Color(0xFF0B1F7A), d),
          ],
          stops: const [0.0, 0.55, 1.0],
        ).createShader(rect),
    );

    void glow(double cx, double cy, double r, Color c) {
      canvas.drawCircle(
        Offset(cx, cy),
        r,
        Paint()
          ..shader = RadialGradient(colors: [c, c.withAlpha(0)])
              .createShader(Rect.fromCircle(center: Offset(cx, cy), radius: r)),
      );
    }

    glow(w * (0.15 + 0.06 * sin(a)), h * 0.12, w * 0.75,
        _mix(const Color(0x99FFF3D6), const Color(0x663B5BFF), d));
    glow(w * (0.95 - 0.05 * cos(a)), h * 0.5, w * 0.7,
        _mix(const Color(0x882F63E8), const Color(0x8800C2FF), d));
    glow(w * (0.1 + 0.05 * cos(a + 1)), h * 0.92, w * 0.8,
        _mix(const Color(0x773E78F0), const Color(0x778A3CFF), d));

    // flowing ribbons
    for (var i = 0; i < 4; i++) {
      final ph = a + i * 1.7;
      final y = h * (0.14 + 0.24 * i) + sin(ph) * h * 0.025;
      final amp = h * (0.075 + 0.015 * i);
      final thick = h * (0.16 + 0.03 * (i % 2));

      final upper = Path()
        ..moveTo(-w * 0.1, y)
        ..cubicTo(w * 0.25, y - amp * sin(ph), w * 0.62, y + amp * cos(ph),
            w * 1.1, y - amp * 0.6 * sin(ph + 1));

      final band = Path()
        ..moveTo(-w * 0.1, y)
        ..cubicTo(w * 0.25, y - amp * sin(ph), w * 0.62, y + amp * cos(ph),
            w * 1.1, y - amp * 0.6 * sin(ph + 1))
        ..lineTo(w * 1.1, y + thick)
        ..cubicTo(w * 0.62, y + thick + amp * cos(ph) * 1.1,
            w * 0.25, y + thick - amp * sin(ph) * 1.1, -w * 0.1, y + thick)
        ..close();

      final c1 = i.isEven
          ? _mix(const Color(0xFF2F5FE0), const Color(0xFF1D4ED8), d)
          : _mix(const Color(0xFF7DB8F5), const Color(0xFF22D3EE), d);
      final c2 = i.isEven
          ? _mix(const Color(0xFFEAF3FF), const Color(0xFF7C3AED), d)
          : _mix(const Color(0xFFFFFFFF), const Color(0xFF3B82F6), d);

      final bandRect = Rect.fromLTWH(0, y - amp, w, thick + amp * 2);

      canvas.drawPath(
        band,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              c1.withAlpha(((0.4 + 0.2 * d) * 255).round()),
              c2.withAlpha(((0.55 + 0.1 * d) * 255).round()),
              c1.withAlpha(40),
            ],
          ).createShader(bandRect),
      );

      // bright silk edge of the ribbon
      canvas.drawPath(
        upper,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8
          ..shader = LinearGradient(colors: [
            Colors.white.withAlpha(0),
            Colors.white.withAlpha(((0.75 - 0.2 * d) * 255).round()),
            Colors.white.withAlpha(0),
          ]).createShader(Rect.fromLTWH(0, y - amp, w, amp * 2)),
      );
    }
  }

  @override
  bool shouldRepaint(_WavesPainter old) => old.t != t || old.d != d;
}

// ---------- the glass surface itself ----------

// Clear liquid glass: NO blur and almost no fill, so the picture behind stays sharp and visible.
// Only the EDGE of the glass is drawn: a soft bent-light band along the rim (bright where the
// light enters, faint where it leaves), a thin fold line just inside it, and a hairline edge.
// All white / neutral - no coloured border lines. Cheap: three strokes, no filters, no shadows.
class _RimPainter extends CustomPainter {
  final BorderRadius radius;
  final bool dark;
  final double power; // 1 = normal, >1 = brighter (selected)
  _RimPainter(this.radius, this.dark, this.power);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final box = Offset.zero & size;
    final rrect = radius.toRRect(box);
    final shortest = min(size.width, size.height);
    final band = (shortest * 0.14).clamp(3.0, 9.0);

    int al(double v) => (v.clamp(0.0, 1.0) * 255).round();
    final k = (dark ? 0.75 : 1.0) * power;

    // 1) the bent-light band along the inside of the rim
    canvas.drawRRect(
      rrect.deflate(band / 2),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = band
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withAlpha(al(0.46 * k)),
            Colors.white.withAlpha(al(0.07 * k)),
            Colors.white.withAlpha(al(0.05 * k)),
            Colors.white.withAlpha(al(0.34 * k)),
          ],
          stops: const [0.0, 0.34, 0.66, 1.0],
        ).createShader(box),
    );

    // 2) a thin fold just inside the band (where the glass curves over)
    canvas.drawRRect(
      rrect.deflate(band + 0.8),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..shader = LinearGradient(
          begin: Alignment.bottomRight,
          end: Alignment.topLeft,
          colors: [
            Colors.white.withAlpha(al(0.16 * k)),
            const Color(0xFF001040).withAlpha(al(dark ? 0.10 : 0.05)),
            const Color(0xFF001040).withAlpha(al(dark ? 0.10 : 0.05)),
            Colors.white.withAlpha(al(0.20 * k)),
          ],
          stops: const [0.0, 0.3, 0.7, 1.0],
        ).createShader(box),
    );

    // 3) hairline edge
    canvas.drawRRect(
      rrect.deflate(0.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withAlpha(al(0.75 * power)),
            Colors.white.withAlpha(al((dark ? 0.10 : 0.16) * power)),
            Colors.white.withAlpha(al((dark ? 0.08 : 0.14) * power)),
            Colors.white.withAlpha(al(0.55 * power)),
          ],
          stops: const [0.0, 0.3, 0.7, 1.0],
        ).createShader(box),
    );
  }

  @override
  bool shouldRepaint(_RimPainter old) =>
      old.dark != dark || old.power != power || old.radius != radius;
}

class LiquidSurface extends StatelessWidget {
  final Widget child;
  final double radius;
  final double blur; // kept for compatibility; clear glass is never blurred
  final EdgeInsetsGeometry? padding;
  final Color? tint;
  final double power;
  final bool shadow; // kept for compatibility; no shadows (smoother)

  const LiquidSurface({
    super.key,
    required this.child,
    this.radius = 24,
    this.blur = 0,
    this.padding,
    this.tint,
    this.power = 1,
    this.shadow = false,
  });

  @override
  Widget build(BuildContext context) {
    final dark = isDark(context);
    final r = BorderRadius.circular(radius);
    final base = tint ?? Colors.white;

    // Almost invisible fill: the background shows through clearly.
    final a1 = tint != null ? (dark ? 70 : 90) : (dark ? 14 : 30);
    final a2 = tint != null ? (dark ? 26 : 36) : (dark ? 4 : 10);

    return CustomPaint(
      foregroundPainter: _RimPainter(r, dark, power),
      child: ClipRRect(
        borderRadius: r,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: r,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                base.withAlpha((a1 * power).clamp(0, 255).round()),
                base.withAlpha(a2),
              ],
            ),
          ),
          child: Padding(padding: padding ?? EdgeInsets.zero, child: child),
        ),
      ),
    );
  }
}

// ---------- liquid glass for bars and panels ----------
class Glass extends StatelessWidget {
  final Widget child;
  final double radius;
  final double blur; // kept for compatibility, ignored
  final EdgeInsetsGeometry? padding;
  const Glass({
    super.key,
    required this.child,
    this.radius = 24,
    this.blur = 0,
    this.padding,
  });

  @override
  Widget build(BuildContext context) => LiquidSurface(
        radius: radius,
        padding: padding,
        child: child,
      );
}

// ---------- liquid glass without backdrop filter (chat bubbles, list items: smooth scrolling) ----------
class GlassBox extends StatelessWidget {
  final Widget child;
  final double radius;
  final EdgeInsetsGeometry padding;
  final Color? tint;
  final bool highlight;
  const GlassBox({
    super.key,
    required this.child,
    this.radius = 20,
    this.padding = const EdgeInsets.all(12),
    this.tint,
    this.highlight = false,
  });

  @override
  Widget build(BuildContext context) => LiquidSurface(
        radius: radius,
        padding: padding,
        tint: tint,
        power: highlight ? 1.5 : 1,
        child: child,
      );
}

// ---------- tap animation: button shrinks a little and pops back in 0.5 s ----------
class Pop extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  const Pop({super.key, required this.child, this.onTap, this.onLongPress});

  @override
  State<Pop> createState() => _PopState();
}

class _PopState extends State<Pop> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 500));
  late final Animation<double> _scale = TweenSequence<double>([
    TweenSequenceItem(
        tween: Tween<double>(begin: 1.0, end: 0.85)
            .chain(CurveTween(curve: Curves.easeOut)),
        weight: 35),
    TweenSequenceItem(
        tween: Tween<double>(begin: 0.85, end: 1.0)
            .chain(CurveTween(curve: Curves.easeOutBack)),
        weight: 65),
  ]).animate(_c);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap == null
            ? null
            : () {
                _c.forward(from: 0);
                widget.onTap!();
              },
        onLongPress: widget.onLongPress,
        child: ScaleTransition(scale: _scale, child: widget.child),
      );
}

// ---------- round glass icon button ----------
class GlassIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;
  final String? tip;
  final Color? color;
  final double size;
  const GlassIconButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.tip,
    this.color,
    this.size = 34,
  });

  @override
  Widget build(BuildContext context) {
    final btn = Pop(
      onTap: onTap,
      child: SizedBox(
        width: size,
        height: size,
        child: LiquidSurface(
          radius: size / 2,
          child: Center(
            child: Icon(icon, size: size * 0.54, color: color ?? fgOf(context)),
          ),
        ),
      ),
    );
    return tip == null ? btn : Tooltip(message: tip!, child: btn);
  }
}

// ---------- Solar / Lunar theme switch ----------
class ThemePill extends StatelessWidget {
  final bool dark;
  final VoidCallback onTap;
  const ThemePill({super.key, required this.dark, required this.onTap});

  @override
  Widget build(BuildContext context) {
    const w = 78.0;
    const h = 34.0;
    const k = 26.0;
    const slide = Duration(milliseconds: 400);
    return Pop(
      onTap: onTap,
      child: SizedBox(
        width: w,
        height: h,
        child: LiquidSurface(
          radius: h / 2,
          tint: dark ? const Color(0xFF4B47B8) : const Color(0xFFFFD58A),
          child: Stack(
          children: [
            // the word sits on the side away from the round icon
            AnimatedAlign(
              duration: slide,
              curve: Curves.easeInOut,
              alignment: dark ? Alignment.centerRight : Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 9),
                child: AnimatedSwitcher(
                  duration: slide,
                  child: Text(
                    dark ? 'Lunar' : 'Solar',
                    key: ValueKey(dark),
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: dark ? Colors.white : const Color(0xFF14213D),
                    ),
                  ),
                ),
              ),
            ),
            // the round icon: sun on the right (Solar), moves to the left as a moon (Lunar)
            AnimatedAlign(
              duration: slide,
              curve: Curves.easeInOutCubic,
              alignment: dark ? Alignment.centerLeft : Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: Container(
                  width: k,
                  height: k,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      colors: dark
                          ? const [Color(0xFF8E96FF), Color(0xFF4B47B8)]
                          : const [Color(0xFFFFC83D), Color(0xFFFF8F1F)],
                    ),
                  ),
                  foregroundDecoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white.withAlpha(210), width: 1.2),
                  ),
                  child: AnimatedSwitcher(
                    duration: slide,
                    child: Icon(
                      dark ? Icons.nightlight_round : Icons.wb_sunny_rounded,
                      key: ValueKey(dark),
                      size: 16,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        ),
      ),
    );
  }
}

// ---------- three bouncing dots, shown while the AI is thinking ----------
class TypingDots extends StatefulWidget {
  const TypingDots({super.key});
  @override
  State<TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<TypingDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1000))
    ..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = fgOf(context).withAlpha(210);
    return AnimatedBuilder(
      animation: _c,
      builder: (_, __) => Row(
        mainAxisSize: MainAxisSize.min,
        children: List.generate(3, (i) {
          final t = (_c.value - i * 0.15) % 1.0;
          final y = t < 0.4 ? -6 * sin(pi * t / 0.4) : 0.0;
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 6),
            child: Transform.translate(
              offset: Offset(0, y),
              child: Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
            ),
          );
        }),
      ),
    );
  }
}

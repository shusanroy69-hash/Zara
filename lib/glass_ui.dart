import 'dart:math';
import 'dart:ui';
import 'package:flutter/material.dart';

// false = Solar (light), true = Lunar (dark)
final darkMode = ValueNotifier<bool>(false);

bool isDark(BuildContext c) => Theme.of(c).brightness == Brightness.dark;
Color fgOf(BuildContext c) =>
    isDark(c) ? Colors.white : const Color(0xFF14213D);

// ======================================================================
//  LIQUID GLASS
//  Clear, colourful glass: the picture behind is still visible through it (only a light blur),
//  with bright refracting edges, a thin rainbow dispersion rim, a top gloss and an inner shadow.
//  Everything in the app is built from the widgets below, so the effect is the same everywhere.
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

// Paints the edges of the glass: bright refracting rim, rainbow dispersion, specular line,
// top gloss and bottom inner shadow. (No blur filters here, so it is cheap to repaint.)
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
    final rim = (shortest * 0.16).clamp(3.0, 11.0);

    int al(double v) => (v.clamp(0.0, 1.0) * 255).round();
    final k = (dark ? 0.8 : 1.0) * power;

    canvas.save();
    canvas.clipRRect(rrect);

    // 1) thick bright edge that fades inwards (the glass "thickness" bending the light)
    for (final step in const [[1.0, 0.10], [0.62, 0.12], [0.3, 0.16]]) {
      final wdt = rim * step[0];
      canvas.drawRRect(
        rrect.deflate(wdt / 2),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = wdt
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Colors.white.withAlpha(al(step[1] * 2.6 * k)),
              Colors.white.withAlpha(al(step[1] * 0.7 * k)),
              Colors.white.withAlpha(al(step[1] * 0.5 * k)),
              Colors.white.withAlpha(al(step[1] * 2.0 * k)),
            ],
            stops: const [0.0, 0.38, 0.62, 1.0],
          ).createShader(box),
      );
    }

    // 2) rainbow dispersion just inside the edge
    canvas.drawRRect(
      rrect.deflate(rim * 0.55),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            const Color(0xFF38E8FF).withAlpha(al(0.5 * power)),
            const Color(0x0038E8FF),
            const Color(0x00FF7AD9),
            const Color(0xFFFF7AD9).withAlpha(al(0.5 * power)),
          ],
          stops: const [0.0, 0.3, 0.7, 1.0],
        ).createShader(box),
    );

    // 3) top gloss
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width, size.height * 0.5),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withAlpha(al((dark ? 0.12 : 0.26) * power)),
            Colors.white.withAlpha(0),
          ],
        ).createShader(Rect.fromLTWH(0, 0, size.width, size.height * 0.5)),
    );

    // 4) inner shadow at the bottom (thickness)
    canvas.drawRect(
      Rect.fromLTWH(0, size.height * 0.6, size.width, size.height * 0.4),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            const Color(0x00001040),
            Color(0xFF001040).withAlpha(al(dark ? 0.22 : 0.10)),
          ],
        ).createShader(Rect.fromLTWH(0, size.height * 0.6, size.width, size.height * 0.4)),
    );

    canvas.restore();

    // 5) crisp specular outline: bright at top-left and bottom-right, faint between
    canvas.drawRRect(
      rrect.deflate(0.7),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withAlpha(al(0.95 * power)),
            Colors.white.withAlpha(al((dark ? 0.16 : 0.28) * power)),
            Colors.white.withAlpha(al((dark ? 0.10 : 0.22) * power)),
            Colors.white.withAlpha(al(0.7 * power)),
          ],
          stops: const [0.0, 0.36, 0.64, 1.0],
        ).createShader(box),
    );
  }

  @override
  bool shouldRepaint(_RimPainter old) =>
      old.dark != dark || old.power != power || old.radius != radius;
}

// Soft shadow that is drawn only OUTSIDE the glass (so it never darkens the glass itself).
class _OutShadowPainter extends CustomPainter {
  final BorderRadius radius;
  final Color color;
  _OutShadowPainter(this.radius, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = radius.toRRect(Offset.zero & size);
    final outside = Path.combine(
      PathOperation.difference,
      Path()..addRect(Rect.fromLTWH(-80, -80, size.width + 160, size.height + 160)),
      Path()..addRRect(rrect),
    );
    canvas.save();
    canvas.clipPath(outside);
    canvas.drawRRect(
      rrect.shift(const Offset(0, 8)),
      Paint()
        ..color = color
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_OutShadowPainter old) => old.color != color || old.radius != radius;
}

class LiquidSurface extends StatelessWidget {
  final Widget child;
  final double radius;
  final double blur; // 0 = no backdrop filter (cheap, for items inside lists / inside other glass)
  final EdgeInsetsGeometry? padding;
  final Color? tint;
  final double power;
  final bool shadow;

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

    // The fill is very light so the colours behind show through.
    final a1 = tint != null ? (dark ? 90 : 110) : (dark ? 36 : 105);
    final a2 = tint != null ? (dark ? 34 : 46) : (dark ? 10 : 30);

    Widget body = DecoratedBox(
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
    );

    body = CustomPaint(
      foregroundPainter: _RimPainter(r, dark, power),
      child: body,
    );

    if (blur > 0) {
      final sigma = (blur * 0.42).clamp(4.0, 11.0);
      body = BackdropFilter(
        filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
        child: body,
      );
    }

    body = ClipRRect(borderRadius: r, child: body);

    if (!shadow) return body;

    return CustomPaint(
      painter: _OutShadowPainter(
        r,
        dark ? const Color(0x66000820) : const Color(0x4D1E48B4),
      ),
      child: body,
    );
  }
}

// ---------- liquid glass with backdrop (use for bars and panels) ----------
class Glass extends StatelessWidget {
  final Widget child;
  final double radius;
  final double blur;
  final EdgeInsetsGeometry? padding;
  const Glass({
    super.key,
    required this.child,
    this.radius = 24,
    this.blur = 18,
    this.padding,
  });

  @override
  Widget build(BuildContext context) => LiquidSurface(
        radius: radius,
        blur: blur,
        padding: padding,
        shadow: true,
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

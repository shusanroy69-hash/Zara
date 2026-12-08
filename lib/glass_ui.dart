import 'dart:math';
import 'dart:ui';
import 'package:flutter/material.dart';

// false = Solar (light), true = Lunar (dark)
final darkMode = ValueNotifier<bool>(false);

bool isDark(BuildContext c) => Theme.of(c).brightness == Brightness.dark;
Color fgOf(BuildContext c) =>
    isDark(c) ? Colors.white : const Color(0xFF14213D);

// ---------- background: soft gradient with glowing colour blobs ----------
class GlassBackground extends StatelessWidget {
  final bool dark;
  const GlassBackground({super.key, required this.dark});

  Widget _blob(Color color,
          {double? top, double? left, double? right, double? bottom, required double size}) =>
      Positioned(
        top: top,
        left: left,
        right: right,
        bottom: bottom,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 600),
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
                colors: [color.withAlpha(150), color.withAlpha(0)]),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => AnimatedContainer(
        duration: const Duration(milliseconds: 600),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: dark
                ? const [Color(0xFF0B1020), Color(0xFF171B45), Color(0xFF241848)]
                : const [Color(0xFFDDEBFF), Color(0xFFF1E8FF), Color(0xFFFFEBD9)],
          ),
        ),
        child: Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            _blob(dark ? const Color(0xFF4F46E5) : const Color(0xFF8FB8FF),
                top: -90, left: -70, size: 300),
            _blob(dark ? const Color(0xFF7C3AED) : const Color(0xFFFFB38A),
                top: 260, right: -120, size: 290),
            _blob(dark ? const Color(0xFF0EA5E9) : const Color(0xFFC7A6FF),
                bottom: -90, left: -60, size: 300),
          ],
        ),
      );
}

// ---------- glass with real blur (use for bars and panels) ----------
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
  Widget build(BuildContext context) {
    final dark = isDark(context);
    final r = BorderRadius.circular(radius);
    return ClipRRect(
      borderRadius: r,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            borderRadius: r,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Colors.white.withAlpha(dark ? 46 : 150),
                Colors.white.withAlpha(dark ? 14 : 60),
              ],
            ),
            border: Border.all(
                color: Colors.white.withAlpha(dark ? 60 : 190), width: 1.2),
          ),
          child: child,
        ),
      ),
    );
  }
}

// ---------- light glass without blur (use for chat bubbles, smooth scrolling) ----------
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
  Widget build(BuildContext context) {
    final dark = isDark(context);
    final base = tint ?? Colors.white;
    final a1 = tint != null ? (dark ? 95 : 120) : (dark ? 38 : 135);
    final a2 = tint != null ? (dark ? 40 : 55) : (dark ? 12 : 55);
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [base.withAlpha(a1), base.withAlpha(a2)],
        ),
        border: Border.all(
            color: Colors.white
                .withAlpha(highlight ? 230 : (dark ? 55 : 170)),
            width: highlight ? 1.6 : 1.1),
      ),
      child: child,
    );
  }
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
    final dark = isDark(context);
    final btn = Pop(
      onTap: onTap,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Colors.white.withAlpha(dark ? 28 : 120),
          border: Border.all(color: Colors.white.withAlpha(dark ? 55 : 170)),
        ),
        child: Icon(icon, size: size * 0.54, color: color ?? fgOf(context)),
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
      child: AnimatedContainer(
        duration: slide,
        width: w,
        height: h,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(h / 2),
          gradient: LinearGradient(
            colors: dark
                ? const [Color(0x66312E81), Color(0x331E1B4B)]
                : const [Color(0xCCFFFFFF), Color(0x88FFE0B2)],
          ),
          border:
              Border.all(color: Colors.white.withAlpha(dark ? 70 : 200)),
        ),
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

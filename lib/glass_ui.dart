import 'dart:math';
import 'package:flutter/material.dart';

// false = Solar (light), true = Lunar (dark)
final darkMode = ValueNotifier<bool>(false);

bool isDark(BuildContext c) => Theme.of(c).brightness == Brightness.dark;

// ======================================================================
//  SIMPLE PREMIUM UI
//  Flat, calm surfaces (like ChatGPT / Claude): one soft background, thin hairline borders,
//  no blur, no gradients, no glow. The widget names below are kept from the old design so
//  every screen keeps working, but they now draw plain surfaces.
// ======================================================================

class Zt {
  // Solar (light)
  static const lightBg = Color(0xFFF8F7F4);
  static const lightSurface = Color(0xFFFFFFFF);
  static const lightRaised = Color(0xFFEFEDE8); // user bubble, selected items
  static const lightText = Color(0xFF1B1B1D);
  static const lightLine = Color(0x1F000000);

  // Lunar (dark)
  static const darkBg = Color(0xFF151516);
  static const darkSurface = Color(0xFF1E1E20);
  static const darkRaised = Color(0xFF2B2B2E);
  static const darkText = Color(0xFFECECEE);
  static const darkLine = Color(0x1FFFFFFF);

  static Color bg(bool d) => d ? darkBg : lightBg;
  static Color surface(bool d) => d ? darkSurface : lightSurface;
  static Color raised(bool d) => d ? darkRaised : lightRaised;
  static Color text(bool d) => d ? darkText : lightText;
  static Color line(bool d) => d ? darkLine : lightLine;
}

Color fgOf(BuildContext c) => Zt.text(isDark(c));

// ---------- page background: one flat colour (fades when the theme changes) ----------
class GlassBackground extends StatelessWidget {
  final bool dark;
  const GlassBackground({super.key, required this.dark});

  @override
  Widget build(BuildContext context) => AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        color: Zt.bg(dark),
      );
}

// ---------- panel / bar / card ----------
class Glass extends StatelessWidget {
  final Widget child;
  final double radius;
  final double blur; // kept for compatibility, ignored
  final EdgeInsetsGeometry? padding;
  const Glass({
    super.key,
    required this.child,
    this.radius = 20,
    this.blur = 0,
    this.padding,
  });

  @override
  Widget build(BuildContext context) {
    final d = isDark(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Zt.surface(d),
        borderRadius: BorderRadius.circular(min(radius, 22)),
        border: Border.all(color: Zt.line(d), width: 1),
      ),
      child: Padding(padding: padding ?? EdgeInsets.zero, child: child),
    );
  }
}

// ---------- smaller block: chat bubble, list row, chip ----------
// tint: red = error, grey = notice. highlight: raised surface (your message, selected row).
// plain: no box at all (Zara's replies sit directly on the page).
class GlassBox extends StatelessWidget {
  final Widget child;
  final double radius;
  final EdgeInsetsGeometry padding;
  final Color? tint;
  final bool highlight;
  final bool plain;
  const GlassBox({
    super.key,
    required this.child,
    this.radius = 16,
    this.padding = const EdgeInsets.all(12),
    this.tint,
    this.highlight = false,
    this.plain = false,
  });

  @override
  Widget build(BuildContext context) {
    final d = isDark(context);

    if (plain) {
      return Padding(padding: padding, child: child);
    }

    Color fill;
    Color? line;
    if (tint != null) {
      fill = tint!.withAlpha(d ? 36 : 28);
      line = tint!.withAlpha(d ? 90 : 70);
    } else if (highlight) {
      fill = Zt.raised(d);
      line = null;
    } else {
      fill = d ? const Color(0x0DFFFFFF) : const Color(0x0A000000);
      line = Zt.line(d);
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(min(radius, 20)),
        border: line == null ? null : Border.all(color: line, width: 1),
      ),
      child: Padding(padding: padding, child: child),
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

// ---------- round icon button (no box, just the icon) ----------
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
    this.size = 38,
  });

  @override
  Widget build(BuildContext context) {
    final btn = Pop(
      onTap: onTap,
      child: SizedBox(
        width: size,
        height: size,
        child: Center(
          child: Icon(icon, size: size * 0.58, color: color ?? fgOf(context).withAlpha(215)),
        ),
      ),
    );
    return tip == null ? btn : Tooltip(message: tip!, child: btn);
  }
}

// ---------- Solar / Lunar switch ----------
class ThemePill extends StatelessWidget {
  final bool dark;
  final VoidCallback onTap;
  const ThemePill({super.key, required this.dark, required this.onTap});

  @override
  Widget build(BuildContext context) {
    const w = 74.0;
    const h = 32.0;
    const k = 24.0;
    const slide = Duration(milliseconds: 260);
    final fg = fgOf(context);

    return Pop(
      onTap: onTap,
      child: Container(
        width: w,
        height: h,
        decoration: BoxDecoration(
          color: Zt.raised(dark),
          borderRadius: BorderRadius.circular(h / 2),
          border: Border.all(color: Zt.line(dark), width: 1),
        ),
        child: Stack(
          children: [
            AnimatedAlign(
              duration: slide,
              curve: Curves.easeInOut,
              alignment: dark ? Alignment.centerRight : Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 9),
                child: Text(
                  dark ? 'Lunar' : 'Solar',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: fg.withAlpha(200)),
                ),
              ),
            ),
            AnimatedAlign(
              duration: slide,
              curve: Curves.easeInOutCubic,
              alignment: dark ? Alignment.centerLeft : Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.all(3),
                child: Container(
                  width: k,
                  height: k,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: fg),
                  child: Icon(
                    dark ? Icons.nightlight_round : Icons.wb_sunny_rounded,
                    size: 15,
                    color: Zt.bg(dark),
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

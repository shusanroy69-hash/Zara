import 'package:flutter/material.dart';

// The in-app Zara mascot (the new Zara logo, made from zara_logo.png during the build and declared in pubspec.yaml).
// It is white, so it sits on a blue badge to stay visible in both light and dark themes.
class ZaraMascot extends StatelessWidget {
  final double size;
  final bool badge;
  const ZaraMascot({super.key, this.size = 72, this.badge = true});

  @override
  Widget build(BuildContext context) {
    final image = Image.asset(
      'zara_logo_transparent.png',
      width: badge ? size * 0.62 : size,
      height: badge ? size * 0.62 : size,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
      errorBuilder: (_, __, ___) => Icon(
        Icons.auto_awesome_rounded,
        size: size * 0.5,
        color: Colors.white,
      ),
    );

    if (!badge) return image;

    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF4F8DFF), Color(0xFF7B5CFF)],
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF5B7CFA).withAlpha(90),
            blurRadius: size * 0.3,
            offset: Offset(0, size * 0.08),
          ),
        ],
        border: Border.all(color: Colors.white.withAlpha(140), width: 1.4),
      ),
      child: image,
    );
  }
}

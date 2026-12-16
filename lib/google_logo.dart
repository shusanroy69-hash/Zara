import 'package:flutter/material.dart';

// The official four-colour Google "G", drawn as vector paths (no image file needed,
// so it can never be a broken asset). Coordinates use the standard 48 x 48 grid.
class GoogleGLogo extends StatelessWidget {
  final double size;
  const GoogleGLogo({super.key, this.size = 22});

  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: CustomPaint(painter: _GooglePainter()),
      );
}

const _googleParts = <List<String>>[
  [
    '0xFFEA4335',
    'M24 9.5c3.54 0 6.71 1.22 9.21 3.6l6.85-6.85C35.9 2.38 30.47 0 24 0 14.62 0 6.51 5.38 2.56 13.22l7.98 6.19C12.43 13.72 17.74 9.5 24 9.5z',
  ],
  [
    '0xFF4285F4',
    'M46.98 24.55c0-1.57-.15-3.09-.38-4.55H24v9.02h12.94c-.58 2.96-2.26 5.48-4.78 7.18l7.73 6c4.51-4.18 7.09-10.36 7.09-17.65z',
  ],
  [
    '0xFFFBBC05',
    'M10.53 28.59c-.48-1.45-.76-2.99-.76-4.59s.27-3.14.76-4.59l-7.98-6.19C.92 16.46 0 20.12 0 24c0 3.88.92 7.54 2.56 10.78l7.97-6.19z',
  ],
  [
    '0xFF34A853',
    'M24 48c6.48 0 11.93-2.13 15.89-5.81l-7.73-6c-2.15 1.45-4.92 2.3-8.16 2.3-6.26 0-11.57-4.22-13.47-9.91l-7.98 6.19C6.51 42.62 14.62 48 24 48z',
  ],
];

class _GooglePainter extends CustomPainter {
  static final List<Path> _paths = [
    for (final p in _googleParts) _parse(p[1]),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 48, size.height / 48);

    const colors = <Color>[
      Color(0xFFEA4335),
      Color(0xFF4285F4),
      Color(0xFFFBBC05),
      Color(0xFF34A853),
    ];

    for (var i = 0; i < _paths.length; i++) {
      final paint = Paint()
        ..style = PaintingStyle.fill
        ..isAntiAlias = true
        ..color = colors[i];
      canvas.drawPath(_paths[i], paint);
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;

  // Small SVG path reader: M m L l H h V v C c Z z (all that the G needs).
  static Path _parse(String d) {
    final tokens = RegExp(r'[MmLlHhVvCcSsZz]|-?\d*\.?\d+(?:e-?\d+)?')
        .allMatches(d)
        .map((m) => m.group(0)!)
        .toList();

    final path = Path();
    var i = 0;
    var cmd = '';
    double x = 0, y = 0, sx = 0, sy = 0;

    double lcx = 0, lcy = 0; // last cubic control point (for S / s)
    double next() => i < tokens.length ? (double.tryParse(tokens[i++]) ?? 0.0) : 0.0;
    bool isCmd(String s) => RegExp(r'^[A-Za-z]$').hasMatch(s);

    while (i < tokens.length) {
      if (isCmd(tokens[i])) {
        cmd = tokens[i];
        i++;
      }

      if (cmd == 'Z' || cmd == 'z') {
        path.close();
        x = sx;
        y = sy;
      } else if (cmd == 'M' || cmd == 'm') {
        var nx = next();
        var ny = next();
        if (cmd == 'm') {
          nx += x;
          ny += y;
        }
        x = nx;
        y = ny;
        sx = x;
        sy = y;
        path.moveTo(x, y);
        cmd = cmd == 'M' ? 'L' : 'l';
      } else if (cmd == 'L' || cmd == 'l') {
        var nx = next();
        var ny = next();
        if (cmd == 'l') {
          nx += x;
          ny += y;
        }
        x = nx;
        y = ny;
        path.lineTo(x, y);
      } else if (cmd == 'H' || cmd == 'h') {
        final nx = next();
        x = cmd == 'h' ? x + nx : nx;
        path.lineTo(x, y);
      } else if (cmd == 'V' || cmd == 'v') {
        final ny = next();
        y = cmd == 'v' ? y + ny : ny;
        path.lineTo(x, y);
      } else if (cmd == 'C' || cmd == 'c') {
        final a = List<double>.generate(6, (_) => next());
        if (cmd == 'c') {
          a[0] += x;
          a[1] += y;
          a[2] += x;
          a[3] += y;
          a[4] += x;
          a[5] += y;
        }
        path.cubicTo(a[0], a[1], a[2], a[3], a[4], a[5]);
        lcx = a[2];
        lcy = a[3];
        x = a[4];
        y = a[5];
      } else if (cmd == 'S' || cmd == 's') {
        final a = List<double>.generate(4, (_) => next());
        if (cmd == 's') {
          a[0] += x;
          a[1] += y;
          a[2] += x;
          a[3] += y;
        }
        final c1x = 2 * x - lcx;
        final c1y = 2 * y - lcy;
        path.cubicTo(c1x, c1y, a[0], a[1], a[2], a[3]);
        lcx = a[0];
        lcy = a[1];
        x = a[2];
        y = a[3];
      } else {
        break; // unknown command: stop safely
      }
    }

    return path;
  }
}

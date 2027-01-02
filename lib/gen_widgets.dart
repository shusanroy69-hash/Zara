import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'gen_engine.dart';
import 'gen_io.dart';
import 'gen_models.dart';

// ---------- image loading panel ----------
// A black preview area with a light, original animation (orbiting dots and a soft sweeping glow).
class ImageGenPanel extends StatefulWidget {
  final String status; // e.g. "Image Generating"
  final String? detail; // e.g. "Waiting in queue: position 3"
  final double aspect; // width / height

  const ImageGenPanel({super.key, required this.status, this.detail, this.aspect = 1});

  @override
  State<ImageGenPanel> createState() => _ImageGenPanelState();
}

class _ImageGenPanelState extends State<ImageGenPanel> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 3))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: AspectRatio(
        aspectRatio: widget.aspect,
        child: Container(
          color: Colors.black,
          child: Stack(
            children: [
              Positioned.fill(
                child: AnimatedBuilder(
                  animation: _c,
                  builder: (_, __) => CustomPaint(painter: _LoaderPainter(_c.value)),
                ),
              ),
              Positioned(
                left: 12,
                right: 12,
                bottom: 12,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(widget.status,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w600)),
                    if (widget.detail != null && widget.detail!.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Text(widget.detail!,
                            textAlign: TextAlign.center, style: const TextStyle(color: Colors.white60, fontSize: 11.5)),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LoaderPainter extends CustomPainter {
  final double t;
  _LoaderPainter(this.t);

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2 - 14);
    final r = math.min(size.width, size.height) * 0.22;

    // soft sweeping glow
    final glow = Paint()
      ..shader = RadialGradient(
        colors: [const Color(0x446C8CFF), const Color(0x00000000)],
      ).createShader(Rect.fromCircle(center: center, radius: r * 2.4));
    canvas.drawCircle(center, r * 2.4, glow);

    // faint ring
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = const Color(0x33FFFFFF),
    );

    // orbiting dots with fading tails
    const dots = 9;
    for (var i = 0; i < dots; i++) {
      final a = (t * 2 * math.pi) - (i * 0.32);
      final p = center + Offset(math.cos(a), math.sin(a)) * r;
      final alpha = (255 * (1 - i / dots)).round().clamp(0, 255);
      canvas.drawCircle(p, 5.5 - i * 0.45, Paint()..color = Color.fromARGB(alpha, 130, 170, 255));
    }

    // inner pulsing dot
    final pulse = 0.5 + 0.5 * math.sin(t * 2 * math.pi);
    canvas.drawCircle(center, 4 + 4 * pulse, Paint()..color = Color.fromARGB((120 + 100 * pulse).round(), 255, 255, 255));

    // shimmer line
    final y = (t * size.height * 1.4) - size.height * 0.2;
    canvas.drawRect(
      Rect.fromLTWH(0, y, size.width, 36),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x00FFFFFF), Color(0x12FFFFFF), Color(0x00FFFFFF)],
        ).createShader(Rect.fromLTWH(0, y, size.width, 36)),
    );
  }

  @override
  bool shouldRepaint(_LoaderPainter old) => old.t != t;
}

// ---------- finished image ----------
class GenImageCard extends StatelessWidget {
  final String path;
  final VoidCallback onTap;
  const GenImageCard({super.key, required this.path, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Container(
          color: Colors.black,
          constraints: const BoxConstraints(maxHeight: 420),
          child: Image.file(
            File(path),
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => const SizedBox(
              height: 120,
              child: Center(
                child: Text('Image is no longer on this phone', style: TextStyle(color: Colors.white70, fontSize: 12.5)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------- file job list (while files are being made) ----------
class GenFileJobs extends StatelessWidget {
  final List<Map<String, String>> jobs; // {name, status}
  const GenFileJobs({super.key, required this.jobs});

  @override
  Widget build(BuildContext context) {
    final fg = Theme.of(context).brightness == Brightness.dark ? Colors.white : const Color(0xFF1F2430);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final j in jobs)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 12,
                  height: 12,
                  child: j['status'] == 'File Ready'
                      ? const Icon(Icons.check_circle_rounded, size: 12, color: Color(0xFF2BB673))
                      : const CircularProgressIndicator(strokeWidth: 1.6),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text('${j['name']}  \u00B7  ${j['status']}',
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: fg.withAlpha(220))),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

// ---------- file card ----------
class GenFileCard extends StatefulWidget {
  final Map<String, dynamic> spec;
  final VoidCallback onOpen;
  const GenFileCard({super.key, required this.spec, required this.onOpen});

  @override
  State<GenFileCard> createState() => _GenFileCardState();
}

class _GenFileCardState extends State<GenFileCard> {
  String _status = 'File Ready';
  bool _busy = false;
  bool _err = false;

  String get _name => (widget.spec['name'] ?? 'file').toString();

  IconData _icon() {
    switch (widget.spec['kind']) {
      case 'sheet':
        return Icons.table_chart_rounded;
      case 'slides':
        return Icons.slideshow_rounded;
      case 'zip':
        return Icons.folder_zip_rounded;
      case 'code':
        return Icons.code_rounded;
      default:
        return Icons.description_rounded;
    }
  }

  Future<void> _run(bool share) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _err = false;
      _status = 'Generating File';
    });
    try {
      final bytes = await GenEngine.build(widget.spec);
      if (!mounted) return;
      if (share) {
        setState(() => _status = 'Finalizing File');
        await GenIO.share(_name, bytes, GenEngine.mime(widget.spec));
        if (mounted) setState(() => _status = 'File Ready');
      } else {
        setState(() => _status = 'Downloading');
        final ok = await GenIO.download(_name, bytes);
        if (mounted) setState(() => _status = ok ? 'File saved' : 'File Ready');
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _err = true;
          _status = 'Could not create the file. Tap Download to retry.';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fg = dark ? Colors.white : const Color(0xFF1F2430);
    final ext = extOf(_name);

    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: widget.onOpen,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
        decoration: BoxDecoration(
          color: dark ? const Color(0x14FFFFFF) : const Color(0x0F000000),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: fg.withAlpha(60)),
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(color: const Color(0x226C8CFF), borderRadius: BorderRadius.circular(10)),
              child: Icon(_icon(), color: const Color(0xFF6C8CFF), size: 22),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: fg, fontSize: 14, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text(
                    _busy || _err || _status != 'File Ready' ? _status : '${typeLabel(ext)}  \u00B7  tap to preview',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: _err ? const Color(0xFFFF6B6B) : fg.withAlpha(210), fontSize: 11.5),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Download',
              visualDensity: VisualDensity.compact,
              icon: Icon(Icons.download_rounded, color: fg, size: 21),
              onPressed: _busy ? null : () => _run(false),
            ),
            IconButton(
              tooltip: 'Share',
              visualDensity: VisualDensity.compact,
              icon: Icon(Icons.share_rounded, color: fg, size: 19),
              onPressed: _busy ? null : () => _run(true),
            ),
          ],
        ),
      ),
    );
  }
}

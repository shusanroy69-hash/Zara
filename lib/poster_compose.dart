import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

// Image AI models cannot spell Bengali / Hindi: they draw look-alike letters.
// So for such posters the AI draws only the artwork, and the real text is written on top here,
// using the phone's own fonts (Android shapes Bengali and Devanagari correctly).
class PosterComposer {
  static Future<Uint8List?> compose(Uint8List imageBytes, Map<String, dynamic> overlay) async {
    try {
      final headline = (overlay['headline'] ?? '').toString().trim();
      final subtitle = (overlay['subtitle'] ?? '').toString().trim();
      final footer = (overlay['footer'] ?? '').toString().trim();
      if (headline.isEmpty && subtitle.isEmpty && footer.isEmpty) return null;

      final codec = await ui.instantiateImageCodec(imageBytes);
      final frame = await codec.getNextFrame();
      final img = frame.image;
      final w = img.width.toDouble();
      final h = img.height.toDouble();

      final rec = ui.PictureRecorder();
      final canvas = ui.Canvas(rec);
      canvas.drawImage(img, ui.Offset.zero, ui.Paint());

      final pad = w * 0.06;
      final maxW = w - pad * 2;

      ui.Paragraph build(String text, double size, {bool bold = true, int lines = 3}) {
        final pb = ui.ParagraphBuilder(ui.ParagraphStyle(
          textAlign: ui.TextAlign.center,
          textDirection: ui.TextDirection.ltr,
          maxLines: lines,
        ));
        pb.pushStyle(ui.TextStyle(
          color: const ui.Color(0xFFFFFFFF),
          fontSize: size,
          fontWeight: bold ? ui.FontWeight.w800 : ui.FontWeight.w500,
          height: 1.25,
          shadows: const [
            ui.Shadow(color: ui.Color(0xCC000000), blurRadius: 10, offset: ui.Offset(0, 2)),
            ui.Shadow(color: ui.Color(0x99000000), blurRadius: 3, offset: ui.Offset(0, 1)),
          ],
        ));
        pb.addText(text);
        pb.pop();
        final p = pb.build();
        p.layout(ui.ParagraphConstraints(width: maxW));
        return p;
      }

      // Largest size that still fits inside the given height.
      ui.Paragraph fit(String text, double startSize, double maxH, {bool bold = true, int lines = 3}) {
        var size = startSize;
        var p = build(text, size, bold: bold, lines: lines);
        while (p.height > maxH && size > w * 0.025) {
          size *= 0.9;
          p = build(text, size, bold: bold, lines: lines);
        }
        return p;
      }

      final topParts = <ui.Paragraph>[];
      if (headline.isNotEmpty) topParts.add(fit(headline, w * 0.115, h * 0.2));
      if (subtitle.isNotEmpty) topParts.add(fit(subtitle, w * 0.05, h * 0.09, bold: false, lines: 2));

      var topH = pad * 0.8;
      for (final p in topParts) {
        topH += p.height + pad * 0.25;
      }
      topH += pad * 0.5;

      // soft dark band behind the title so it is readable on any artwork
      if (topParts.isNotEmpty) {
        canvas.drawRect(
          ui.Rect.fromLTWH(0, 0, w, topH + pad),
          ui.Paint()
            ..shader = ui.Gradient.linear(
              ui.Offset.zero,
              ui.Offset(0, topH + pad),
              const [ui.Color(0xB3000000), ui.Color(0x00000000)],
            ),
        );
        var y = pad * 0.8;
        for (final p in topParts) {
          canvas.drawParagraph(p, ui.Offset(pad, y));
          y += p.height + pad * 0.25;
        }
      }

      if (footer.isNotEmpty) {
        final fp = fit(footer, w * 0.055, h * 0.1, lines: 2);
        final bandH = fp.height + pad * 1.6;
        canvas.drawRect(
          ui.Rect.fromLTWH(0, h - bandH, w, bandH),
          ui.Paint()
            ..shader = ui.Gradient.linear(
              ui.Offset(0, h - bandH),
              ui.Offset(0, h),
              const [ui.Color(0x00000000), ui.Color(0xCC000000)],
            ),
        );
        canvas.drawParagraph(fp, ui.Offset(pad, h - fp.height - pad * 0.7));
      }

      final pic = rec.endRecording();
      final out = await pic.toImage(math.max(1, w.round()), math.max(1, h.round()));
      final data = await out.toByteData(format: ui.ImageByteFormat.png);

      out.dispose();
      pic.dispose();
      img.dispose();
      codec.dispose();

      return data?.buffer.asUint8List();
    } catch (_) {
      return null;
    }
  }
}

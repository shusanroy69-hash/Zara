import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

// ======================================================================
//  Markdown view: headings, bold/italic, inline code, lists, tables,
//  quotes, dividers and tappable links (underlined, small arrow in front).
// ======================================================================

class MdView extends StatefulWidget {
  final String text;
  final Color fg;
  const MdView({super.key, required this.text, required this.fg});

  @override
  State<MdView> createState() => _MdViewState();
}

class _MdViewState extends State<MdView> {
  final List<TapGestureRecognizer> _rec = [];

  void _clear() {
    for (final r in _rec) {
      r.dispose();
    }
    _rec.clear();
  }

  @override
  void dispose() {
    _clear();
    super.dispose();
  }

  Future<void> _open(String url) async {
    var u = url.trim();
    if (!RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*:').hasMatch(u)) u = 'https://$u';
    try {
      await launchUrl(Uri.parse(u), mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  static final _inline = RegExp(
    r'\[([^\]]+)\]\((https?://[^\s)]+)\)'
    r'|(https?://[^\s<>"\)\]]+)'
    r'|\*\*(.+?)\*\*'
    r'|`([^`]+)`'
    r'|(?<![\*\w])\*(?!\s)([^*\n]+?)\*(?![\*\w])',
  );

  InlineSpan _link(String label, String url, TextStyle base) {
    final r = TapGestureRecognizer()..onTap = () => _open(url);
    _rec.add(r);
    final st = base.copyWith(
      color: const Color(0xFF4F9DFF),
      decoration: TextDecoration.underline,
      decorationColor: const Color(0xFF4F9DFF),
    );
    return TextSpan(children: [
      // the arrow is a widget, so it is never copied with the text
      WidgetSpan(
        alignment: PlaceholderAlignment.middle,
        child: Padding(
          padding: const EdgeInsets.only(right: 2),
          child: Icon(Icons.north_east_rounded, size: (base.fontSize ?? 15) - 2, color: const Color(0xFF4F9DFF)),
        ),
      ),
      TextSpan(text: label, style: st, recognizer: r),
    ]);
  }

  List<InlineSpan> _spans(String s, TextStyle base) {
    final out = <InlineSpan>[];
    var last = 0;
    for (final m in _inline.allMatches(s)) {
      if (m.start > last) out.add(TextSpan(text: s.substring(last, m.start)));
      if (m.group(1) != null) {
        out.add(_link(m.group(1)!, m.group(2)!, base));
      } else if (m.group(3) != null) {
        var u = m.group(3)!;
        var tail = '';
        final t = RegExp(r'[.,;:!?]+$').firstMatch(u);
        if (t != null) {
          tail = t.group(0)!;
          u = u.substring(0, u.length - tail.length);
        }
        out.add(_link(u, u, base));
        if (tail.isNotEmpty) out.add(TextSpan(text: tail));
      } else if (m.group(4) != null) {
        out.add(TextSpan(children: _spans(m.group(4)!, base.copyWith(fontWeight: FontWeight.w700)), style: const TextStyle(fontWeight: FontWeight.w700)));
      } else if (m.group(5) != null) {
        out.add(TextSpan(
          text: m.group(5),
          style: TextStyle(
            fontFamily: 'monospace',
            fontSize: (base.fontSize ?? 15) - 1,
            backgroundColor: widget.fg.withAlpha(30),
          ),
        ));
      } else if (m.group(6) != null) {
        out.add(TextSpan(text: m.group(6), style: const TextStyle(fontStyle: FontStyle.italic)));
      }
      last = m.end;
    }
    if (last < s.length) out.add(TextSpan(text: s.substring(last)));
    return out;
  }

  Widget _rich(String s, TextStyle st) => Text.rich(TextSpan(children: _spans(s, st), style: st));

  List<String> _cells(String line) {
    var l = line.trim();
    if (l.startsWith('|')) l = l.substring(1);
    if (l.endsWith('|')) l = l.substring(0, l.length - 1);
    return l.split('|').map((e) => e.trim()).toList();
  }

  bool _isSep(String l) => RegExp(r'^\s*\|?\s*:?-{2,}:?\s*(\|\s*:?-{2,}:?\s*)*\|?\s*$').hasMatch(l) && l.contains('-');

  Widget _table(List<String> rows, TextStyle st) {
    final head = _cells(rows.first);
    final body = rows.skip(2).map(_cells).toList();
    final n = head.length;
    Widget cell(String t, bool h) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 220, minWidth: 60),
            child: _rich(t, h ? st.copyWith(fontWeight: FontWeight.w700) : st),
          ),
        );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Table(
        defaultColumnWidth: const IntrinsicColumnWidth(),
        border: TableBorder.all(color: widget.fg.withAlpha(60), borderRadius: BorderRadius.circular(8)),
        children: [
          TableRow(
            decoration: BoxDecoration(color: widget.fg.withAlpha(24)),
            children: [for (final h in head) cell(h, true)],
          ),
          for (final r in body)
            TableRow(children: [
              for (var i = 0; i < n; i++) cell(i < r.length ? r[i] : '', false),
            ]),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    _clear();
    final fg = widget.fg;
    final st = TextStyle(color: fg, fontSize: 15, height: 1.5);
    final lines = widget.text.replaceAll('\r', '').split('\n');
    final w = <Widget>[];
    var i = 0;

    void gap(double h) => w.add(SizedBox(height: h));

    while (i < lines.length) {
      final raw = lines[i];
      final line = raw.trimRight();
      final t = line.trim();

      if (t.isEmpty) {
        i++;
        continue;
      }

      // table
      if (t.contains('|') && i + 1 < lines.length && _isSep(lines[i + 1])) {
        final rows = <String>[line, lines[i + 1]];
        i += 2;
        while (i < lines.length && lines[i].contains('|') && lines[i].trim().isNotEmpty) {
          rows.add(lines[i]);
          i++;
        }
        if (w.isNotEmpty) gap(10);
        w.add(_table(rows, st.copyWith(fontSize: 14)));
        gap(10);
        continue;
      }

      final h = RegExp(r'^(#{1,6})\s+(.*)$').firstMatch(t);
      if (h != null) {
        final lvl = h.group(1)!.length;
        final size = lvl == 1 ? 21.0 : lvl == 2 ? 18.5 : 16.5;
        if (w.isNotEmpty) gap(12);
        w.add(_rich(h.group(2)!.replaceAll(RegExp(r'\*\*'), ''), st.copyWith(fontSize: size, fontWeight: FontWeight.w800, height: 1.3)));
        gap(6);
        i++;
        continue;
      }

      if (RegExp(r'^(-{3,}|\*{3,}|_{3,})$').hasMatch(t)) {
        gap(6);
        w.add(Divider(height: 1, color: fg.withAlpha(60)));
        gap(6);
        i++;
        continue;
      }

      if (t.startsWith('>')) {
        final q = <String>[];
        while (i < lines.length && lines[i].trim().startsWith('>')) {
          q.add(lines[i].trim().replaceFirst(RegExp(r'^>\s?'), ''));
          i++;
        }
        w.add(Container(
          margin: const EdgeInsets.symmetric(vertical: 4),
          padding: const EdgeInsets.fromLTRB(10, 2, 4, 2),
          decoration: BoxDecoration(border: Border(left: BorderSide(color: fg.withAlpha(120), width: 3))),
          child: _rich(q.join('\n'), st.copyWith(fontStyle: FontStyle.italic)),
        ));
        continue;
      }

      final li = RegExp(r'^(\s*)([-*•]|\d+[.)])\s+(.*)$').firstMatch(line);
      if (li != null) {
        final indent = (li.group(1) ?? '').length;
        final mark = li.group(2)!;
        final num = RegExp(r'^\d').hasMatch(mark);
        w.add(Padding(
          padding: EdgeInsets.only(left: 4.0 + (indent ~/ 2) * 14, top: 2, bottom: 2),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: num ? 24 : 16,
                child: Text(num ? mark : '•', style: st.copyWith(fontWeight: num ? FontWeight.w700 : FontWeight.w900)),
              ),
              Expanded(child: _rich(li.group(3)!, st)),
            ],
          ),
        ));
        i++;
        continue;
      }

      // paragraph: join following plain lines
      final p = <String>[t];
      i++;
      while (i < lines.length) {
        final n = lines[i].trim();
        if (n.isEmpty ||
            n.startsWith('#') ||
            n.startsWith('>') ||
            RegExp(r'^(\s*)([-*•]|\d+[.)])\s+').hasMatch(lines[i]) ||
            (n.contains('|') && i + 1 < lines.length && _isSep(lines[i + 1]))) {
          break;
        }
        p.add(n);
        i++;
      }
      if (w.isNotEmpty) gap(6);
      w.add(_rich(p.join('\n'), st));
      gap(2);
    }

    return SelectionArea(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: w),
    );
  }
}

// Plain text (your own messages) where only the links are made tappable.
class LinkText extends StatefulWidget {
  final String text;
  final TextStyle style;
  const LinkText({super.key, required this.text, required this.style});

  @override
  State<LinkText> createState() => _LinkTextState();
}

class _LinkTextState extends State<LinkText> {
  final List<TapGestureRecognizer> _rec = [];
  static final _url = RegExp(r'(https?://[^\s<>"\)\]]+|www\.[^\s<>"\)\]]+)');

  void _clear() {
    for (final r in _rec) {
      r.dispose();
    }
    _rec.clear();
  }

  @override
  void dispose() {
    _clear();
    super.dispose();
  }

  Future<void> _open(String u) async {
    final full = u.startsWith('www.') ? 'https://$u' : u;
    try {
      await launchUrl(Uri.parse(full), mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    _clear();
    final s = widget.text;
    final st = widget.style;
    if (!_url.hasMatch(s)) return SelectableText(s, style: st);

    const blue = Color(0xFF4F9DFF);
    final spans = <InlineSpan>[];
    var last = 0;
    for (final m in _url.allMatches(s)) {
      if (m.start > last) spans.add(TextSpan(text: s.substring(last, m.start)));
      var u = m.group(0)!;
      var tail = '';
      final t = RegExp(r'[.,;:!?]+$').firstMatch(u);
      if (t != null) {
        tail = t.group(0)!;
        u = u.substring(0, u.length - tail.length);
      }
      final r = TapGestureRecognizer()..onTap = () => _open(u);
      _rec.add(r);
      spans.add(WidgetSpan(
        alignment: PlaceholderAlignment.middle,
        child: Padding(
          padding: const EdgeInsets.only(right: 2),
          child: Icon(Icons.north_east_rounded, size: (st.fontSize ?? 15) - 2, color: blue),
        ),
      ));
      spans.add(TextSpan(
        text: u,
        style: st.copyWith(color: blue, decoration: TextDecoration.underline, decorationColor: blue),
        recognizer: r,
      ));
      if (tail.isNotEmpty) spans.add(TextSpan(text: tail));
      last = m.end;
    }
    if (last < s.length) spans.add(TextSpan(text: s.substring(last)));

    return SelectionArea(child: Text.rich(TextSpan(children: spans, style: st)));
  }
}

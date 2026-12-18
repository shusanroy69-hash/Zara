import 'dart:convert';

// Shared helpers for generated files.
//
// A generated file is stored as a small JSON "spec" (a Map). The real file (PDF, DOCX, ...)
// is built from the spec on the phone whenever it is needed, so nothing large is kept in the chat.
//
//  spec['name']   file name with extension
//  spec['kind']   'document' | 'sheet' | 'slides' | 'code' | 'zip'
//  document: spec['blocks']  = [ {'t': 'h1|h2|h3|p|ul|ol|table|quote', 'text': '', 'items': [], 'rows': [[]]} ]
//  sheet:    spec['sheets']  = [ {'name': '', 'rows': [[...strings]]} ]
//  slides:   spec['slides']  = [ {'title': '', 'bullets': [], 'notes': ''} ]
//  code:     spec['content'] = '...'
//  zip:      spec['entries'] = [ {'path': 'folder/file.ext', 'content': '...'} ]

const kDocExts = ['pdf', 'docx', 'txt', 'rtf'];
const kSheetExts = ['xlsx', 'csv'];
const kSlideExts = ['pptx'];
const kCodeExts = ['py', 'js', 'html', 'css', 'json', 'xml', 'dart', 'java', 'c', 'cpp', 'php'];

String extOf(String name) {
  final i = name.lastIndexOf('.');
  if (i < 0 || i == name.length - 1) return '';
  return name.substring(i + 1).toLowerCase();
}

String baseOf(String name) {
  final i = name.lastIndexOf('.');
  return i <= 0 ? name : name.substring(0, i);
}

String kindForExt(String ext) {
  if (kDocExts.contains(ext)) return 'document';
  if (kSheetExts.contains(ext)) return 'sheet';
  if (kSlideExts.contains(ext)) return 'slides';
  if (ext == 'zip') return 'zip';
  if (kCodeExts.contains(ext)) return 'code';
  return '';
}

String mimeForExt(String ext) {
  switch (ext) {
    case 'pdf':
      return 'application/pdf';
    case 'docx':
      return 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
    case 'xlsx':
      return 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
    case 'pptx':
      return 'application/vnd.openxmlformats-officedocument.presentationml.presentation';
    case 'rtf':
      return 'application/rtf';
    case 'txt':
      return 'text/plain';
    case 'csv':
      return 'text/csv';
    case 'zip':
      return 'application/zip';
    case 'html':
      return 'text/html';
    case 'css':
      return 'text/css';
    case 'js':
      return 'text/javascript';
    case 'json':
      return 'application/json';
    case 'xml':
      return 'application/xml';
    case 'png':
      return 'image/png';
    case 'jpg':
    case 'jpeg':
      return 'image/jpeg';
    case 'webp':
      return 'image/webp';
    default:
      return 'text/plain';
  }
}

String typeLabel(String ext) {
  switch (ext) {
    case 'pdf':
      return 'PDF document';
    case 'docx':
      return 'Word document';
    case 'txt':
      return 'Text file';
    case 'rtf':
      return 'Rich text';
    case 'xlsx':
      return 'Excel spreadsheet';
    case 'csv':
      return 'CSV table';
    case 'pptx':
      return 'PowerPoint';
    case 'zip':
      return 'ZIP archive';
    default:
      return '${ext.toUpperCase()} code file';
  }
}

// File names: letters (any language), digits, space, dot, dash, underscore only.
String safeFileName(String raw, {String fallbackBase = 'zara_file', String fallbackExt = 'txt'}) {
  var s = raw.replaceAll('\\', '/');
  final slash = s.lastIndexOf('/');
  if (slash >= 0) s = s.substring(slash + 1);

  s = s.replaceAll(RegExp(r'[^\p{L}\p{N} ._\-]', unicode: true), '_').trim();
  s = s.replaceAll(RegExp(r'\.{2,}'), '.');
  while (s.startsWith('.')) {
    s = s.substring(1);
  }
  if (s.length > 80) {
    final e = extOf(s);
    final b = baseOf(s);
    s = b.substring(0, b.length > 70 ? 70 : b.length) + (e.isEmpty ? '' : '.$e');
  }
  if (s.isEmpty) s = fallbackBase;
  if (extOf(s).isEmpty) s = '$s.$fallbackExt';
  return s;
}

// Folder paths inside a ZIP: no absolute paths, no "..", no drive letters.
String safeZipPath(String raw) {
  var p = raw.replaceAll('\\', '/').trim();
  while (p.startsWith('/')) {
    p = p.substring(1);
  }
  if (p.isEmpty || p.length > 200) return '';
  if (RegExp(r'^[a-zA-Z]:').hasMatch(p)) return '';

  final parts = <String>[];
  for (final seg in p.split('/')) {
    if (seg.isEmpty || seg == '.') continue;
    if (seg == '..') return '';
    final clean = seg.replaceAll(RegExp(r'[\u0000-\u001f<>:"|?*]'), '_');
    parts.add(clean);
  }
  if (parts.isEmpty) return '';
  return parts.join('/');
}

String _s(dynamic v, [int max = 200000]) {
  if (v == null) return '';
  final t = v.toString();
  return t.length > max ? t.substring(0, max) : t;
}

List<String> _strList(dynamic v, {int maxItems = 300}) {
  if (v is! List) return <String>[];
  return v.take(maxItems).map((e) => _s(e, 4000)).toList();
}

List<List<String>> _rows(dynamic v) {
  if (v is! List) return <List<String>>[];
  final out = <List<String>>[];
  for (final r in v.take(5000)) {
    if (r is List) {
      out.add(r.take(60).map((c) => _s(c, 4000)).toList());
    } else if (r != null) {
      out.add([_s(r, 4000)]);
    }
  }
  return out;
}

List<Map<String, dynamic>> normBlocks(dynamic v) {
  final out = <Map<String, dynamic>>[];
  if (v is! List) return out;

  for (final b in v.take(2000)) {
    if (b is! Map) continue;
    final t = _s(b['t']).toLowerCase();

    if (t == 'ul' || t == 'ol') {
      final items = _strList(b['items']);
      if (items.isNotEmpty) out.add({'t': t, 'items': items});
    } else if (t == 'table') {
      final rows = _rows(b['rows']);
      if (rows.isNotEmpty) out.add({'t': 'table', 'rows': rows});
    } else if (t == 'h1' || t == 'h2' || t == 'h3' || t == 'quote') {
      final text = _s(b['text'], 4000);
      if (text.trim().isNotEmpty) out.add({'t': t, 'text': text});
    } else {
      final text = _s(b['text'], 20000);
      if (text.trim().isNotEmpty) out.add({'t': 'p', 'text': text});
    }
  }
  return out;
}

List<Map<String, dynamic>> normSheets(dynamic v) {
  final out = <Map<String, dynamic>>[];
  if (v is! List) return out;

  for (final s in v.take(30)) {
    if (s is! Map) continue;
    final rows = _rows(s['rows']);
    var name = _s(s['name'], 60).replaceAll(RegExp(r'[\[\]:*?/\\]'), ' ').trim();
    if (name.isEmpty) name = 'Sheet${out.length + 1}';
    if (name.length > 31) name = name.substring(0, 31);
    out.add({'name': name, 'rows': rows});
  }
  return out;
}

List<Map<String, dynamic>> normSlides(dynamic v) {
  final out = <Map<String, dynamic>>[];
  if (v is! List) return out;

  for (final s in v.take(80)) {
    if (s is! Map) continue;
    out.add({
      'title': _s(s['title'], 300),
      'bullets': _strList(s['bullets'], maxItems: 14),
      'notes': _s(s['notes'], 4000),
    });
  }
  return out;
}

List<Map<String, dynamic>> normEntries(dynamic v) {
  final out = <Map<String, dynamic>>[];
  if (v is! List) return out;
  final seen = <String>{};

  for (final e in v.take(300)) {
    if (e is! Map) continue;
    final path = safeZipPath(_s(e['path'], 300));
    if (path.isEmpty || seen.contains(path)) continue;
    seen.add(path);
    out.add({'path': path, 'content': _s(e['content'])});
  }
  return out;
}

// Turns one FILE item from the AI plan into a clean spec, or null if it is unusable.
Map<String, dynamic>? normalizeSpec(dynamic raw, String lang) {
  if (raw is! Map) return null;

  var name = safeFileName(_s(raw['name'], 200));
  var ext = extOf(name);
  var kind = kindForExt(ext);

  if (kind.isEmpty) {
    // Unknown extension: decide from the declared type.
    final t = _s(raw['type']).toLowerCase();
    if (t == 'document') {
      name = '${baseOf(name)}.pdf';
    } else if (t == 'sheet') {
      name = '${baseOf(name)}.xlsx';
    } else if (t == 'slides') {
      name = '${baseOf(name)}.pptx';
    } else if (t == 'zip') {
      name = '${baseOf(name)}.zip';
    } else {
      name = '${baseOf(name)}.txt';
    }
    ext = extOf(name);
    kind = kindForExt(ext);
  }

  final spec = <String, dynamic>{'name': name, 'kind': kind, 'lang': lang};

  switch (kind) {
    case 'document':
      final blocks = normBlocks(raw['blocks']);
      if (blocks.isEmpty) {
        final text = _s(raw['content']).trim();
        if (text.isEmpty) return null;
        blocks.addAll(textToBlocks(text));
      }
      spec['blocks'] = blocks;
      break;
    case 'sheet':
      final sheets = normSheets(raw['sheets']);
      if (sheets.isEmpty || sheets.every((s) => (s['rows'] as List).isEmpty)) return null;
      spec['sheets'] = sheets;
      break;
    case 'slides':
      final slides = normSlides(raw['slides']);
      if (slides.isEmpty) return null;
      spec['slides'] = slides;
      break;
    case 'zip':
      final entries = normEntries(raw['files'] ?? raw['entries']);
      if (entries.isEmpty) return null;
      spec['entries'] = entries;
      break;
    default:
      final content = _s(raw['content']);
      if (content.trim().isEmpty) return null;
      spec['content'] = content;
  }

  return spec;
}

// "Markdown-like" text <-> blocks. Used by the editor and as a fallback for plain content.
List<Map<String, dynamic>> textToBlocks(String text) {
  final blocks = <Map<String, dynamic>>[];
  final lines = text.replaceAll('\r\n', '\n').split('\n');

  var para = <String>[];
  var ul = <String>[];
  var ol = <String>[];
  var table = <List<String>>[];

  void flush() {
    if (para.isNotEmpty) {
      blocks.add({'t': 'p', 'text': para.join(' ').trim()});
      para = <String>[];
    }
    if (ul.isNotEmpty) {
      blocks.add({'t': 'ul', 'items': ul});
      ul = <String>[];
    }
    if (ol.isNotEmpty) {
      blocks.add({'t': 'ol', 'items': ol});
      ol = <String>[];
    }
    if (table.isNotEmpty) {
      blocks.add({'t': 'table', 'rows': table});
      table = <List<String>>[];
    }
  }

  for (final raw in lines) {
    final line = raw.trimRight();
    final t = line.trim();

    if (t.isEmpty) {
      flush();
      continue;
    }
    if (t.startsWith('### ')) {
      flush();
      blocks.add({'t': 'h3', 'text': t.substring(4).trim()});
    } else if (t.startsWith('## ')) {
      flush();
      blocks.add({'t': 'h2', 'text': t.substring(3).trim()});
    } else if (t.startsWith('# ')) {
      flush();
      blocks.add({'t': 'h1', 'text': t.substring(2).trim()});
    } else if (t.startsWith('> ')) {
      flush();
      blocks.add({'t': 'quote', 'text': t.substring(2).trim()});
    } else if (t.startsWith('- ') || t.startsWith('* ') || t.startsWith('• ')) {
      if (para.isNotEmpty || ol.isNotEmpty || table.isNotEmpty) flush();
      ul.add(t.substring(2).trim());
    } else if (RegExp(r'^\d+[.)]\s').hasMatch(t)) {
      if (para.isNotEmpty || ul.isNotEmpty || table.isNotEmpty) flush();
      ol.add(t.replaceFirst(RegExp(r'^\d+[.)]\s+'), ''));
    } else if (t.startsWith('|') && t.endsWith('|') && t.length > 2) {
      if (para.isNotEmpty || ul.isNotEmpty || ol.isNotEmpty) flush();
      final cells = t.substring(1, t.length - 1).split('|').map((c) => c.trim()).toList();
      table.add(cells);
    } else {
      if (ul.isNotEmpty || ol.isNotEmpty || table.isNotEmpty) flush();
      para.add(t);
    }
  }
  flush();
  return blocks;
}

String blocksToText(List blocks) {
  final b = StringBuffer();
  for (final raw in blocks) {
    if (raw is! Map) continue;
    final t = raw['t'];
    switch (t) {
      case 'h1':
        b.writeln('# ${raw['text']}');
        b.writeln();
        break;
      case 'h2':
        b.writeln('## ${raw['text']}');
        b.writeln();
        break;
      case 'h3':
        b.writeln('### ${raw['text']}');
        b.writeln();
        break;
      case 'quote':
        b.writeln('> ${raw['text']}');
        b.writeln();
        break;
      case 'ul':
        for (final i in (raw['items'] as List? ?? const [])) {
          b.writeln('- $i');
        }
        b.writeln();
        break;
      case 'ol':
        var n = 1;
        for (final i in (raw['items'] as List? ?? const [])) {
          b.writeln('${n++}. $i');
        }
        b.writeln();
        break;
      case 'table':
        for (final r in (raw['rows'] as List? ?? const [])) {
          b.writeln('| ${(r as List).join(' | ')} |');
        }
        b.writeln();
        break;
      default:
        b.writeln(raw['text'] ?? '');
        b.writeln();
    }
  }
  return b.toString().trimRight();
}

// ---------- CSV ----------
String csvEncode(List rows) {
  final b = StringBuffer();
  for (final r in rows) {
    final cells = (r as List).map((c) {
      final s = c.toString();
      if (s.contains(',') || s.contains('"') || s.contains('\n') || s.contains('\r')) {
        return '"${s.replaceAll('"', '""')}"';
      }
      return s;
    });
    b.write(cells.join(','));
    b.write('\n');
  }
  return b.toString();
}

List<List<String>> csvDecode(String text) {
  final rows = <List<String>>[];
  var row = <String>[];
  final cell = StringBuffer();
  var inQ = false;
  final s = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');

  for (var i = 0; i < s.length; i++) {
    final c = s[i];
    if (inQ) {
      if (c == '"') {
        if (i + 1 < s.length && s[i + 1] == '"') {
          cell.write('"');
          i++;
        } else {
          inQ = false;
        }
      } else {
        cell.write(c);
      }
    } else if (c == '"') {
      inQ = true;
    } else if (c == ',') {
      row.add(cell.toString());
      cell.clear();
    } else if (c == '\n') {
      row.add(cell.toString());
      cell.clear();
      rows.add(row);
      row = <String>[];
    } else {
      cell.write(c);
    }
  }
  if (cell.isNotEmpty || row.isNotEmpty) {
    row.add(cell.toString());
    rows.add(row);
  }
  while (rows.isNotEmpty && rows.last.every((c) => c.isEmpty)) {
    rows.removeLast();
  }
  return rows;
}

// ---------- slides <-> text (for the editor) ----------
String slidesToText(List slides) {
  final b = StringBuffer();
  for (var i = 0; i < slides.length; i++) {
    final s = slides[i] as Map;
    if (i > 0) b.writeln('---');
    b.writeln(s['title'] ?? '');
    for (final x in (s['bullets'] as List? ?? const [])) {
      b.writeln('- $x');
    }
    final n = (s['notes'] ?? '').toString();
    if (n.trim().isNotEmpty) b.writeln('Notes: $n');
  }
  return b.toString().trimRight();
}

List<Map<String, dynamic>> textToSlides(String text) {
  final out = <Map<String, dynamic>>[];
  for (final chunk in text.replaceAll('\r\n', '\n').split(RegExp(r'^---\s*$', multiLine: true))) {
    final lines = chunk.split('\n').map((l) => l.trimRight()).where((l) => l.trim().isNotEmpty).toList();
    if (lines.isEmpty) continue;

    final bullets = <String>[];
    var notes = '';
    for (final l in lines.skip(1)) {
      final t = l.trim();
      if (t.toLowerCase().startsWith('notes:')) {
        notes = t.substring(6).trim();
      } else if (t.startsWith('- ') || t.startsWith('* ') || t.startsWith('• ')) {
        bullets.add(t.substring(2).trim());
      } else {
        bullets.add(t);
      }
    }
    out.add({'title': lines.first.trim(), 'bullets': bullets, 'notes': notes});
  }
  return out;
}

Map<String, dynamic> cloneSpec(Map<String, dynamic> spec) =>
    Map<String, dynamic>.from(jsonDecode(jsonEncode(spec)) as Map);

// True when the text needs a complex-script shaper (Hindi / Bengali / other non-Latin scripts).
bool hasComplexScript(String s) => RegExp(r'[\u0900-\u09FF\u0A00-\u0DFF]').hasMatch(s);

// All visible text of a spec (used to choose the PDF engine).
String specAllText(Map<String, dynamic> spec) {
  final b = StringBuffer();
  void walk(dynamic v) {
    if (v is String) {
      b.write(v);
      b.write(' ');
    } else if (v is List) {
      for (final x in v) {
        walk(x);
      }
    } else if (v is Map) {
      for (final x in v.values) {
        walk(x);
      }
    }
  }

  walk(spec['blocks']);
  walk(spec['sheets']);
  walk(spec['slides']);
  walk(spec['content']);
  walk(spec['entries']);
  return b.toString();
}

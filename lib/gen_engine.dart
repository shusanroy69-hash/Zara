import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'gen_models.dart';

// Builds real files on the phone from a spec (see gen_models.dart).
// Nothing here runs on the server, so it costs nothing and works for any size the phone can hold.
class GenEngine {
  static Future<Uint8List> build(Map<String, dynamic> spec) async {
    final name = (spec['name'] ?? 'file.txt').toString();
    final ext = extOf(name);

    switch (ext) {
      case 'pdf':
        return _pdf(spec);
      case 'docx':
        return _docx(spec);
      case 'xlsx':
        return _xlsx(spec);
      case 'pptx':
        return _pptx(spec);
      case 'rtf':
        return _rtf(spec);
      case 'csv':
        return _csv(spec);
      case 'zip':
        return _zip(spec);
      case 'txt':
        if (spec['kind'] == 'document') {
          return Uint8List.fromList(utf8.encode(blocksToPlain((spec['blocks'] as List?) ?? const [])));
        }
        return Uint8List.fromList(utf8.encode((spec['content'] ?? '').toString()));
      default:
        return Uint8List.fromList(utf8.encode((spec['content'] ?? '').toString()));
    }
  }

  static String mime(Map<String, dynamic> spec) => mimeForExt(extOf((spec['name'] ?? '').toString()));
}

// ---------- plain text ----------
String blocksToPlain(List blocks) {
  final b = StringBuffer();
  for (final raw in blocks) {
    if (raw is! Map) continue;
    switch (raw['t']) {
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
          b.writeln((r as List).join(' | '));
        }
        b.writeln();
        break;
      case 'h1':
        b.writeln((raw['text'] ?? '').toString().toUpperCase());
        b.writeln();
        break;
      default:
        b.writeln(raw['text'] ?? '');
        b.writeln();
    }
  }
  return b.toString().trimRight() + '\n';
}

// ---------- shared XML helpers ----------
String xmlEsc(String s) {
  final clean = s.replaceAll(RegExp(r'[\u0000-\u0008\u000B\u000C\u000E-\u001F\uFFFE\uFFFF]'), '');
  return clean
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;');
}

const _xmlHead = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n';

Uint8List _zipBytes(List<List<dynamic>> files) {
  final archive = Archive();
  for (final f in files) {
    final data = f[1] is String ? utf8.encode(f[1] as String) : (f[1] as List<int>);
    archive.addFile(ArchiveFile(f[0] as String, data.length, data));
  }
  final out = ZipEncoder().encode(archive);
  if (out == null) throw 'Could not create the archive.';
  return Uint8List.fromList(out);
}

// ---------- CSV ----------
Uint8List _csv(Map<String, dynamic> spec) {
  final sheets = (spec['sheets'] as List?) ?? const [];
  final rows = sheets.isEmpty ? const [] : ((sheets.first as Map)['rows'] as List? ?? const []);
  // The BOM lets Excel read Hindi / Bengali text correctly.
  return Uint8List.fromList(utf8.encode('\uFEFF${csvEncode(rows)}'));
}

// ---------- ZIP ----------
Uint8List _zip(Map<String, dynamic> spec) {
  final files = <List<dynamic>>[];
  final seen = <String>{};

  for (final e in (spec['entries'] as List? ?? const [])) {
    if (e is! Map) continue;
    final path = safeZipPath((e['path'] ?? '').toString());
    if (path.isEmpty || seen.contains(path)) continue;
    seen.add(path);
    files.add([path, (e['content'] ?? '').toString()]);
  }

  if (files.isEmpty) throw 'The archive has no valid files.';
  return _zipBytes(files);
}

// ---------- RTF ----------
String _rtfEsc(String s) {
  final b = StringBuffer();
  for (final u in s.codeUnits) {
    if (u == 0x5C) {
      b.write('\\\\');
    } else if (u == 0x7B) {
      b.write('\\{');
    } else if (u == 0x7D) {
      b.write('\\}');
    } else if (u == 10) {
      b.write('\\line ');
    } else if (u == 13) {
      continue;
    } else if (u < 128) {
      b.writeCharCode(u);
    } else {
      final n = u > 32767 ? u - 65536 : u;
      b.write('\\u$n?');
    }
  }
  return b.toString();
}

Uint8List _rtf(Map<String, dynamic> spec) {
  final b = StringBuffer();
  b.write('{\\rtf1\\ansi\\ansicpg1252\\deff0{\\fonttbl{\\f0\\fswiss\\fcharset0 Arial;}}\\viewkind4\\uc1\n');

  for (final raw in (spec['blocks'] as List? ?? const [])) {
    if (raw is! Map) continue;
    switch (raw['t']) {
      case 'h1':
        b.write('\\pard\\sb240\\sa120\\b\\fs40 ${_rtfEsc((raw['text'] ?? '').toString())}\\b0\\fs24\\par\n');
        break;
      case 'h2':
        b.write('\\pard\\sb200\\sa100\\b\\fs32 ${_rtfEsc((raw['text'] ?? '').toString())}\\b0\\fs24\\par\n');
        break;
      case 'h3':
        b.write('\\pard\\sb160\\sa80\\b\\fs26 ${_rtfEsc((raw['text'] ?? '').toString())}\\b0\\fs24\\par\n');
        break;
      case 'quote':
        b.write('\\pard\\li720\\sa120\\i ${_rtfEsc((raw['text'] ?? '').toString())}\\i0\\par\n');
        break;
      case 'ul':
        for (final i in (raw['items'] as List? ?? const [])) {
          b.write('\\pard\\li720\\fi-360\\sa60 ${_rtfEsc('\u2022\t$i')}\\par\n');
        }
        break;
      case 'ol':
        var n = 1;
        for (final i in (raw['items'] as List? ?? const [])) {
          b.write('\\pard\\li720\\fi-360\\sa60 ${_rtfEsc('${n++}.\t$i')}\\par\n');
        }
        break;
      case 'table':
        for (final r in (raw['rows'] as List? ?? const [])) {
          b.write('\\pard\\sa60 ${_rtfEsc((r as List).join('  |  '))}\\par\n');
        }
        break;
      default:
        b.write('\\pard\\sa140\\fs24 ${_rtfEsc((raw['text'] ?? '').toString())}\\par\n');
    }
  }

  b.write('}');
  return Uint8List.fromList(latin1.encode(b.toString()));
}

// ---------- DOCX ----------
String _docRun(String text, {bool bold = false, bool italic = false, int? size, String? color}) {
  final props = StringBuffer();
  if (bold) props.write('<w:b/><w:bCs/>');
  if (italic) props.write('<w:i/><w:iCs/>');
  if (color != null) props.write('<w:color w:val="$color"/>');
  if (size != null) props.write('<w:sz w:val="$size"/><w:szCs w:val="$size"/>');
  final rpr = props.isEmpty ? '' : '<w:rPr>$props</w:rPr>';
  return '<w:r>$rpr<w:t xml:space="preserve">${xmlEsc(text)}</w:t></w:r>';
}

String _docPara(String runs, {String? style, String? ppr}) {
  final p = StringBuffer();
  if (style != null) p.write('<w:pStyle w:val="$style"/>');
  if (ppr != null) p.write(ppr);
  return '<w:p>${p.isEmpty ? '' : '<w:pPr>$p</w:pPr>'}$runs</w:p>';
}

Uint8List _docx(Map<String, dynamic> spec) {
  final body = StringBuffer();

  for (final raw in (spec['blocks'] as List? ?? const [])) {
    if (raw is! Map) continue;
    final text = (raw['text'] ?? '').toString();

    switch (raw['t']) {
      case 'h1':
        body.write(_docPara(_docRun(text), style: 'Heading1'));
        break;
      case 'h2':
        body.write(_docPara(_docRun(text), style: 'Heading2'));
        break;
      case 'h3':
        body.write(_docPara(_docRun(text), style: 'Heading3'));
        break;
      case 'quote':
        body.write(_docPara(_docRun(text, italic: true, color: '555555'),
            ppr: '<w:ind w:left="720"/><w:spacing w:after="160"/>'));
        break;
      case 'ul':
        for (final i in (raw['items'] as List? ?? const [])) {
          body.write(_docPara(_docRun('\u2022\t$i'),
              ppr: '<w:tabs><w:tab w:val="left" w:pos="720"/></w:tabs><w:spacing w:after="60"/><w:ind w:left="720" w:hanging="360"/>'));
        }
        break;
      case 'ol':
        var n = 1;
        for (final i in (raw['items'] as List? ?? const [])) {
          body.write(_docPara(_docRun('${n++}.\t$i'),
              ppr: '<w:tabs><w:tab w:val="left" w:pos="720"/></w:tabs><w:spacing w:after="60"/><w:ind w:left="720" w:hanging="360"/>'));
        }
        break;
      case 'table':
        final rows = (raw['rows'] as List? ?? const []).map((r) => (r as List).map((c) => c.toString()).toList()).toList();
        if (rows.isEmpty) break;
        var cols = 1;
        for (final r in rows) {
          if (r.length > cols) cols = r.length;
        }
        final colW = (9000 / cols).floor();
        const border = 'w:val="single" w:sz="4" w:space="0" w:color="999999"';
        body.write('<w:tbl><w:tblPr><w:tblW w:w="0" w:type="auto"/><w:tblBorders>'
            '<w:top $border/><w:left $border/><w:bottom $border/><w:right $border/>'
            '<w:insideH $border/><w:insideV $border/></w:tblBorders></w:tblPr><w:tblGrid>');
        for (var c = 0; c < cols; c++) {
          body.write('<w:gridCol w:w="$colW"/>');
        }
        body.write('</w:tblGrid>');
        for (var ri = 0; ri < rows.length; ri++) {
          body.write('<w:tr>');
          for (var c = 0; c < cols; c++) {
            final cell = c < rows[ri].length ? rows[ri][c] : '';
            final shade = ri == 0 ? '<w:shd w:val="clear" w:color="auto" w:fill="E8EEF9"/>' : '';
            body.write('<w:tc><w:tcPr><w:tcW w:w="$colW" w:type="dxa"/>$shade</w:tcPr>'
                '${_docPara(_docRun(cell, bold: ri == 0))}</w:tc>');
          }
          body.write('</w:tr>');
        }
        body.write('</w:tbl>');
        body.write(_docPara('')); // a table must be followed by a paragraph
        break;
      default:
        body.write(_docPara(_docRun(text), ppr: '<w:spacing w:after="160" w:line="300" w:lineRule="auto"/>'));
    }
  }

  if (body.isEmpty) body.write(_docPara(''));

  const ns = 'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" '
      'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"';

  final document = '$_xmlHead<w:document $ns><w:body>$body'
      '<w:sectPr><w:pgSz w:w="11906" w:h="16838"/>'
      '<w:pgMar w:top="1440" w:right="1440" w:bottom="1440" w:left="1440" w:header="708" w:footer="708" w:gutter="0"/>'
      '</w:sectPr></w:body></w:document>';

  const styles = '$_xmlHead<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
      '<w:docDefaults><w:rPrDefault><w:rPr><w:rFonts w:ascii="Calibri" w:hAnsi="Calibri" w:eastAsia="Calibri" w:cs="Nirmala UI"/>'
      '<w:sz w:val="23"/><w:szCs w:val="23"/><w:lang w:val="en-US" w:eastAsia="en-US" w:bidi="hi-IN"/></w:rPr></w:rPrDefault>'
      '<w:pPrDefault><w:pPr><w:spacing w:after="120" w:line="276" w:lineRule="auto"/></w:pPr></w:pPrDefault></w:docDefaults>'
      '<w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/><w:qFormat/></w:style>'
      '<w:style w:type="paragraph" w:styleId="Heading1"><w:name w:val="heading 1"/><w:basedOn w:val="Normal"/><w:next w:val="Normal"/><w:qFormat/>'
      '<w:pPr><w:keepNext/><w:spacing w:before="360" w:after="140"/><w:outlineLvl w:val="0"/></w:pPr>'
      '<w:rPr><w:b/><w:bCs/><w:color w:val="1F2A44"/><w:sz w:val="40"/><w:szCs w:val="40"/></w:rPr></w:style>'
      '<w:style w:type="paragraph" w:styleId="Heading2"><w:name w:val="heading 2"/><w:basedOn w:val="Normal"/><w:next w:val="Normal"/><w:qFormat/>'
      '<w:pPr><w:keepNext/><w:spacing w:before="280" w:after="120"/><w:outlineLvl w:val="1"/></w:pPr>'
      '<w:rPr><w:b/><w:bCs/><w:color w:val="2B3A67"/><w:sz w:val="32"/><w:szCs w:val="32"/></w:rPr></w:style>'
      '<w:style w:type="paragraph" w:styleId="Heading3"><w:name w:val="heading 3"/><w:basedOn w:val="Normal"/><w:next w:val="Normal"/><w:qFormat/>'
      '<w:pPr><w:keepNext/><w:spacing w:before="220" w:after="100"/><w:outlineLvl w:val="2"/></w:pPr>'
      '<w:rPr><w:b/><w:bCs/><w:color w:val="3B4A7A"/><w:sz w:val="26"/><w:szCs w:val="26"/></w:rPr></w:style>'
      '</w:styles>';

  const contentTypes = '$_xmlHead<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
      '<Default Extension="xml" ContentType="application/xml"/>'
      '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
      '<Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>'
      '</Types>';

  const rels = '$_xmlHead<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>'
      '</Relationships>';

  const docRels = '$_xmlHead<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>'
      '</Relationships>';

  return _zipBytes([
    ['[Content_Types].xml', contentTypes],
    ['_rels/.rels', rels],
    ['word/document.xml', document],
    ['word/styles.xml', styles],
    ['word/_rels/document.xml.rels', docRels],
  ]);
}

// ---------- XLSX ----------
String _colName(int i) {
  var n = i + 1;
  var s = '';
  while (n > 0) {
    final r = (n - 1) % 26;
    s = String.fromCharCode(65 + r) + s;
    n = (n - 1) ~/ 26;
  }
  return s;
}

final RegExp _numRe = RegExp(r'^-?(0|[1-9]\d{0,14})(\.\d{1,10})?$');

Uint8List _xlsx(Map<String, dynamic> spec) {
  var sheets = ((spec['sheets'] as List?) ?? const []).whereType<Map>().toList();
  if (sheets.isEmpty) sheets = [{'name': 'Sheet1', 'rows': <dynamic>[]}];

  final names = <String>[];
  final sheetXml = <String>[];

  for (var si = 0; si < sheets.length; si++) {
    final s = sheets[si];
    var name = (s['name'] ?? 'Sheet${si + 1}').toString().replaceAll(RegExp(r'[\[\]:*?/\\]'), ' ').trim();
    if (name.isEmpty) name = 'Sheet${si + 1}';
    if (name.length > 31) name = name.substring(0, 31);
    var unique = name;
    var k = 2;
    while (names.contains(unique)) {
      final suffix = ' ($k)';
      unique = (name.length + suffix.length > 31 ? name.substring(0, 31 - suffix.length) : name) + suffix;
      k++;
    }
    names.add(unique);

    final rows = (s['rows'] as List? ?? const []).map((r) => (r as List).map((c) => c.toString()).toList()).toList();

    var cols = 1;
    for (final r in rows) {
      if (r.length > cols) cols = r.length;
    }

    final b = StringBuffer();
    b.write('$_xmlHead<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">');
    b.write('<sheetViews><sheetView workbookViewId="0"${si == 0 ? ' tabSelected="1"' : ''}/></sheetViews>');
    b.write('<sheetFormatPr defaultRowHeight="15"/>');
    b.write('<cols>');
    for (var c = 0; c < cols; c++) {
      var w = 10;
      for (final r in rows.take(200)) {
        if (c < r.length && r[c].length > w) w = r[c].length;
      }
      if (w > 60) w = 60;
      b.write('<col min="${c + 1}" max="${c + 1}" width="${w + 2}" customWidth="1"/>');
    }
    b.write('</cols><sheetData>');

    for (var ri = 0; ri < rows.length; ri++) {
      b.write('<row r="${ri + 1}">');
      for (var c = 0; c < rows[ri].length; c++) {
        final v = rows[ri][c];
        if (v.isEmpty) continue;
        final ref = '${_colName(c)}${ri + 1}';
        final style = ri == 0 ? ' s="1"' : '';
        if (_numRe.hasMatch(v)) {
          b.write('<c r="$ref"$style><v>$v</v></c>');
        } else {
          b.write('<c r="$ref"$style t="inlineStr"><is><t xml:space="preserve">${xmlEsc(v)}</t></is></c>');
        }
      }
      b.write('</row>');
    }
    b.write('</sheetData></worksheet>');
    sheetXml.add(b.toString());
  }

  final contentTypes = StringBuffer('$_xmlHead<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
      '<Default Extension="xml" ContentType="application/xml"/>'
      '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
      '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>');
  for (var i = 0; i < sheetXml.length; i++) {
    contentTypes.write('<Override PartName="/xl/worksheets/sheet${i + 1}.xml" '
        'ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>');
  }
  contentTypes.write('</Types>');

  final wb = StringBuffer('$_xmlHead<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
      'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets>');
  final wbRels = StringBuffer('$_xmlHead<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">');
  for (var i = 0; i < names.length; i++) {
    wb.write('<sheet name="${xmlEsc(names[i])}" sheetId="${i + 1}" r:id="rId${i + 1}"/>');
    wbRels.write('<Relationship Id="rId${i + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" '
        'Target="worksheets/sheet${i + 1}.xml"/>');
  }
  wb.write('</sheets></workbook>');
  wbRels.write('<Relationship Id="rId${names.length + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" '
      'Target="styles.xml"/></Relationships>');

  const styles = '$_xmlHead<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
      '<fonts count="2"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="11"/><name val="Calibri"/></font></fonts>'
      '<fills count="3"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill>'
      '<fill><patternFill patternType="solid"><fgColor rgb="FFE8EEF9"/><bgColor indexed="64"/></patternFill></fill></fills>'
      '<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>'
      '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
      '<cellXfs count="2"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
      '<xf numFmtId="0" fontId="1" fillId="2" borderId="0" xfId="0" applyFont="1" applyFill="1"/></cellXfs>'
      '<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>'
      '</styleSheet>';

  const rels = '$_xmlHead<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
      '</Relationships>';

  final files = <List<dynamic>>[
    ['[Content_Types].xml', contentTypes.toString()],
    ['_rels/.rels', rels],
    ['xl/workbook.xml', wb.toString()],
    ['xl/_rels/workbook.xml.rels', wbRels.toString()],
    ['xl/styles.xml', styles],
  ];
  for (var i = 0; i < sheetXml.length; i++) {
    files.add(['xl/worksheets/sheet${i + 1}.xml', sheetXml[i]]);
  }
  return _zipBytes(files);
}

// ---------- PPTX ----------
const _pNs = 'xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" '
    'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" '
    'xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main"';

const _pGroup = '<p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr>'
    '<p:grpSpPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="0" cy="0"/><a:chOff x="0" y="0"/><a:chExt cx="0" cy="0"/></a:xfrm></p:grpSpPr>';

const _themeXml = '$_xmlHead<a:theme xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" name="Zara"><a:themeElements>'
    '<a:clrScheme name="Zara"><a:dk1><a:srgbClr val="000000"/></a:dk1><a:lt1><a:srgbClr val="FFFFFF"/></a:lt1>'
    '<a:dk2><a:srgbClr val="1F2A44"/></a:dk2><a:lt2><a:srgbClr val="EEF1F8"/></a:lt2>'
    '<a:accent1><a:srgbClr val="3B8CFF"/></a:accent1><a:accent2><a:srgbClr val="7B61FF"/></a:accent2>'
    '<a:accent3><a:srgbClr val="2BB673"/></a:accent3><a:accent4><a:srgbClr val="F5A623"/></a:accent4>'
    '<a:accent5><a:srgbClr val="E5484D"/></a:accent5><a:accent6><a:srgbClr val="14B8A6"/></a:accent6>'
    '<a:hlink><a:srgbClr val="0563C1"/></a:hlink><a:folHlink><a:srgbClr val="954F72"/></a:folHlink></a:clrScheme>'
    '<a:fontScheme name="Zara"><a:majorFont><a:latin typeface="Calibri"/><a:ea typeface=""/><a:cs typeface=""/></a:majorFont>'
    '<a:minorFont><a:latin typeface="Calibri"/><a:ea typeface=""/><a:cs typeface=""/></a:minorFont></a:fontScheme>'
    '<a:fmtScheme name="Zara"><a:fillStyleLst><a:solidFill><a:schemeClr val="phClr"/></a:solidFill>'
    '<a:solidFill><a:schemeClr val="phClr"/></a:solidFill><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:fillStyleLst>'
    '<a:lnStyleLst><a:ln w="6350"><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:ln>'
    '<a:ln w="12700"><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:ln>'
    '<a:ln w="19050"><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:ln></a:lnStyleLst>'
    '<a:effectStyleLst><a:effectStyle><a:effectLst/></a:effectStyle><a:effectStyle><a:effectLst/></a:effectStyle>'
    '<a:effectStyle><a:effectLst/></a:effectStyle></a:effectStyleLst>'
    '<a:bgFillStyleLst><a:solidFill><a:schemeClr val="phClr"/></a:solidFill>'
    '<a:solidFill><a:schemeClr val="phClr"/></a:solidFill><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:bgFillStyleLst>'
    '</a:fmtScheme></a:themeElements></a:theme>';

String _slideXml(Map slide, String langTag) {
  final title = (slide['title'] ?? '').toString();
  final bullets = (slide['bullets'] as List? ?? const []).map((e) => e.toString()).toList();
  final size = bullets.length > 9 ? 1500 : bullets.length > 6 ? 1800 : 2200;

  final b = StringBuffer();
  b.write('$_xmlHead<p:sld $_pNs><p:cSld><p:bg><p:bgPr><a:solidFill><a:srgbClr val="FFFFFF"/></a:solidFill><a:effectLst/></p:bgPr></p:bg>');
  b.write('<p:spTree>$_pGroup');

  // blue top bar
  b.write('<p:sp><p:nvSpPr><p:cNvPr id="2" name="Bar"/><p:cNvSpPr/><p:nvPr/></p:nvSpPr><p:spPr>'
      '<a:xfrm><a:off x="0" y="0"/><a:ext cx="12192000" cy="228600"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom>'
      '<a:solidFill><a:srgbClr val="3B8CFF"/></a:solidFill><a:ln><a:noFill/></a:ln></p:spPr></p:sp>');

  final onlyTitle = bullets.isEmpty;

  // title
  b.write('<p:sp><p:nvSpPr><p:cNvPr id="3" name="Title"/><p:cNvSpPr txBox="1"/><p:nvPr/></p:nvSpPr><p:spPr>'
      '<a:xfrm><a:off x="609600" y="${onlyTitle ? 2286000 : 457200}"/><a:ext cx="10972800" cy="${onlyTitle ? 2286000 : 1066800}"/></a:xfrm>'
      '<a:prstGeom prst="rect"><a:avLst/></a:prstGeom><a:noFill/></p:spPr>'
      '<p:txBody><a:bodyPr wrap="square" anchor="ctr"><a:normAutofit/></a:bodyPr><a:lstStyle/>'
      '<a:p>${onlyTitle ? '<a:pPr algn="ctr"/>' : ''}<a:r><a:rPr lang="$langTag" sz="${onlyTitle ? 4800 : 3600}" b="1" dirty="0">'
      '<a:solidFill><a:srgbClr val="1F2A44"/></a:solidFill></a:rPr><a:t>${xmlEsc(title)}</a:t></a:r></a:p>'
      '</p:txBody></p:sp>');

  // bullets
  if (!onlyTitle) {
    b.write('<p:sp><p:nvSpPr><p:cNvPr id="4" name="Content"/><p:cNvSpPr txBox="1"/><p:nvPr/></p:nvSpPr><p:spPr>'
        '<a:xfrm><a:off x="609600" y="1676400"/><a:ext cx="10972800" cy="4572000"/></a:xfrm>'
        '<a:prstGeom prst="rect"><a:avLst/></a:prstGeom><a:noFill/></p:spPr>'
        '<p:txBody><a:bodyPr wrap="square" anchor="t"><a:normAutofit/></a:bodyPr><a:lstStyle/>');
    for (final t in bullets) {
      b.write('<a:p><a:pPr marL="342900" indent="-342900"><a:spcBef><a:spcPts val="900"/></a:spcBef>'
          '<a:buFont typeface="Arial"/><a:buChar char="&#8226;"/></a:pPr>'
          '<a:r><a:rPr lang="$langTag" sz="$size" dirty="0"><a:solidFill><a:srgbClr val="2B2F3A"/></a:solidFill></a:rPr>'
          '<a:t>${xmlEsc(t)}</a:t></a:r></a:p>');
    }
    b.write('</p:txBody></p:sp>');
  }

  b.write('</p:spTree></p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sld>');
  return b.toString();
}

Uint8List _pptx(Map<String, dynamic> spec) {
  var slides = ((spec['slides'] as List?) ?? const []).whereType<Map>().toList();
  if (slides.isEmpty) slides = [{'title': (spec['name'] ?? 'Presentation').toString(), 'bullets': <dynamic>[]}];

  final lang = (spec['lang'] ?? 'en').toString();
  final langTag = lang == 'hi' ? 'hi-IN' : lang == 'bn' ? 'bn-IN' : 'en-US';

  final ct = StringBuffer('$_xmlHead<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
      '<Default Extension="xml" ContentType="application/xml"/>'
      '<Override PartName="/ppt/presentation.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.presentation.main+xml"/>'
      '<Override PartName="/ppt/slideMasters/slideMaster1.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.slideMaster+xml"/>'
      '<Override PartName="/ppt/slideLayouts/slideLayout1.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.slideLayout+xml"/>'
      '<Override PartName="/ppt/theme/theme1.xml" ContentType="application/vnd.openxmlformats-officedocument.theme+xml"/>');
  for (var i = 0; i < slides.length; i++) {
    ct.write('<Override PartName="/ppt/slides/slide${i + 1}.xml" '
        'ContentType="application/vnd.openxmlformats-officedocument.presentationml.slide+xml"/>');
  }
  ct.write('</Types>');

  final pres = StringBuffer('$_xmlHead<p:presentation $_pNs><p:sldMasterIdLst><p:sldMasterId id="2147483648" r:id="rId1"/></p:sldMasterIdLst><p:sldIdLst>');
  final presRels = StringBuffer('$_xmlHead<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideMaster" Target="slideMasters/slideMaster1.xml"/>'
      '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/theme" Target="theme/theme1.xml"/>');
  for (var i = 0; i < slides.length; i++) {
    pres.write('<p:sldId id="${256 + i}" r:id="rId${i + 3}"/>');
    presRels.write('<Relationship Id="rId${i + 3}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slide" '
        'Target="slides/slide${i + 1}.xml"/>');
  }
  pres.write('</p:sldIdLst><p:sldSz cx="12192000" cy="6858000"/><p:notesSz cx="6858000" cy="9144000"/></p:presentation>');
  presRels.write('</Relationships>');

  const master = '$_xmlHead<p:sldMaster $_pNs><p:cSld><p:bg><p:bgPr><a:solidFill><a:srgbClr val="FFFFFF"/></a:solidFill><a:effectLst/></p:bgPr></p:bg>'
      '<p:spTree>$_pGroup</p:spTree></p:cSld>'
      '<p:clrMap bg1="lt1" tx1="dk1" bg2="lt2" tx2="dk2" accent1="accent1" accent2="accent2" accent3="accent3" accent4="accent4" '
      'accent5="accent5" accent6="accent6" hlink="hlink" folHlink="folHlink"/>'
      '<p:sldLayoutIdLst><p:sldLayoutId id="2147483649" r:id="rId1"/></p:sldLayoutIdLst></p:sldMaster>';

  const masterRels = '$_xmlHead<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideLayout" Target="../slideLayouts/slideLayout1.xml"/>'
      '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/theme" Target="../theme/theme1.xml"/>'
      '</Relationships>';

  const layout = '$_xmlHead<p:sldLayout $_pNs type="blank" preserve="1"><p:cSld name="Blank"><p:spTree>$_pGroup</p:spTree></p:cSld>'
      '<p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sldLayout>';

  const layoutRels = '$_xmlHead<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideMaster" Target="../slideMasters/slideMaster1.xml"/>'
      '</Relationships>';

  const slideRels = '$_xmlHead<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideLayout" Target="../slideLayouts/slideLayout1.xml"/>'
      '</Relationships>';

  const rootRels = '$_xmlHead<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="ppt/presentation.xml"/>'
      '</Relationships>';

  final files = <List<dynamic>>[
    ['[Content_Types].xml', ct.toString()],
    ['_rels/.rels', rootRels],
    ['ppt/presentation.xml', pres.toString()],
    ['ppt/_rels/presentation.xml.rels', presRels.toString()],
    ['ppt/slideMasters/slideMaster1.xml', master],
    ['ppt/slideMasters/_rels/slideMaster1.xml.rels', masterRels],
    ['ppt/slideLayouts/slideLayout1.xml', layout],
    ['ppt/slideLayouts/_rels/slideLayout1.xml.rels', layoutRels],
    ['ppt/theme/theme1.xml', _themeXml],
  ];
  for (var i = 0; i < slides.length; i++) {
    files.add(['ppt/slides/slide${i + 1}.xml', _slideXml(slides[i], langTag)]);
    files.add(['ppt/slides/_rels/slide${i + 1}.xml.rels', slideRels]);
  }
  return _zipBytes(files);
}

// ---------- PDF ----------
// English / Latin text: a real text PDF (small, selectable text) using built-in fonts.
// Hindi / Bengali: the phone's own text engine draws every page (it shapes conjuncts and vowel signs
// correctly), and the pages are packed into the PDF as images. This needs no font files, but the
// text of such a PDF cannot be selected or searched.
Future<Uint8List> _pdf(Map<String, dynamic> spec) async {
  final blocks = (spec['blocks'] as List?) ?? const [];
  final all = specAllText(spec);

  if (hasComplexScript(all) || RegExp(r'[^\u0000-\u00FF\u2018\u2019\u201C\u201D\u2013\u2014\u2022\u2026]').hasMatch(all)) {
    return _pdfRaster(blocks);
  }
  return _pdfText(blocks);
}

String _latin(String s) => s
    .replaceAll('\u2018', "'")
    .replaceAll('\u2019', "'")
    .replaceAll('\u201C', '"')
    .replaceAll('\u201D', '"')
    .replaceAll('\u2013', '-')
    .replaceAll('\u2014', '-')
    .replaceAll('\u2022', '-')
    .replaceAll('\u2026', '...')
    .replaceAll('\u00A0', ' ')
    .replaceAll(RegExp(r'[^\u0009\u000A\u0020-\u007E\u00A1-\u00FF]'), '?');

Future<Uint8List> _pdfText(List blocks) async {
  final regular = pw.Font.helvetica();
  final bold = pw.Font.helveticaBold();
  final italic = pw.Font.helveticaOblique();

  pw.TextStyle st(double size, {pw.Font? font, PdfColor? color}) =>
      pw.TextStyle(font: font ?? regular, fontSize: size, color: color ?? PdfColors.black, lineSpacing: 3);

  final widgets = <pw.Widget>[];

  for (final raw in blocks) {
    if (raw is! Map) continue;
    final text = _latin((raw['text'] ?? '').toString());

    switch (raw['t']) {
      case 'h1':
        widgets.add(pw.Padding(
          padding: const pw.EdgeInsets.only(top: 14, bottom: 8),
          child: pw.Text(text, style: st(22, font: bold, color: PdfColor.fromInt(0xFF1F2A44))),
        ));
        break;
      case 'h2':
        widgets.add(pw.Padding(
          padding: const pw.EdgeInsets.only(top: 12, bottom: 6),
          child: pw.Text(text, style: st(16.5, font: bold, color: PdfColor.fromInt(0xFF2B3A67))),
        ));
        break;
      case 'h3':
        widgets.add(pw.Padding(
          padding: const pw.EdgeInsets.only(top: 10, bottom: 5),
          child: pw.Text(text, style: st(13.5, font: bold, color: PdfColor.fromInt(0xFF3B4A7A))),
        ));
        break;
      case 'quote':
        widgets.add(pw.Padding(
          padding: const pw.EdgeInsets.only(left: 18, top: 4, bottom: 8),
          child: pw.Text(text, style: st(11.5, font: italic, color: PdfColors.grey700)),
        ));
        break;
      case 'ul':
      case 'ol':
        var n = 1;
        for (final item in (raw['items'] as List? ?? const [])) {
          final mark = raw['t'] == 'ul' ? '-' : '${n++}.';
          widgets.add(pw.Padding(
            padding: const pw.EdgeInsets.only(left: 14, bottom: 3),
            child: pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.SizedBox(width: 18, child: pw.Text(mark, style: st(11.5))),
                pw.Expanded(child: pw.Text(_latin(item.toString()), style: st(11.5))),
              ],
            ),
          ));
        }
        widgets.add(pw.SizedBox(height: 6));
        break;
      case 'table':
        final rows = (raw['rows'] as List? ?? const []).map((r) => (r as List).map((c) => _latin(c.toString())).toList()).toList();
        if (rows.isEmpty) break;
        var cols = 1;
        for (final r in rows) {
          if (r.length > cols) cols = r.length;
        }
        widgets.add(pw.Table(
          border: pw.TableBorder.all(width: 0.5, color: PdfColors.grey600),
          children: [
            for (var ri = 0; ri < rows.length; ri++)
              pw.TableRow(
                decoration: ri == 0 ? const pw.BoxDecoration(color: PdfColors.grey200) : null,
                children: [
                  for (var c = 0; c < cols; c++)
                    pw.Padding(
                      padding: const pw.EdgeInsets.all(4),
                      child: pw.Text(c < rows[ri].length ? rows[ri][c] : '', style: st(10.5, font: ri == 0 ? bold : regular)),
                    ),
                ],
              ),
          ],
        ));
        widgets.add(pw.SizedBox(height: 10));
        break;
      default:
        widgets.add(pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 8),
          child: pw.Text(text, style: st(11.5)),
        ));
    }
  }

  if (widgets.isEmpty) widgets.add(pw.Text(' '));

  final doc = pw.Document();
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.all(48),
    build: (ctx) => widgets,
    footer: (ctx) => pw.Align(
      alignment: pw.Alignment.centerRight,
      child: pw.Text('${ctx.pageNumber} / ${ctx.pagesCount}', style: st(9, color: PdfColors.grey600)),
    ),
  ));

  return Uint8List.fromList(await doc.save());
}

Future<Uint8List> _pdfRaster(List blocks) async {
  const pageW = 595.0;
  const pageH = 842.0;
  const margin = 48.0;
  const scale = 2.0;
  const contentW = pageW - margin * 2;
  const contentH = pageH - margin * 2;

  final pb = ui.ParagraphBuilder(ui.ParagraphStyle(textDirection: ui.TextDirection.ltr));

  void run(String text, double size, {bool bold = false, bool italic = false, int color = 0xFF111111, double height = 1.45}) {
    pb.pushStyle(ui.TextStyle(
      color: ui.Color(color),
      fontSize: size,
      fontWeight: bold ? ui.FontWeight.w700 : ui.FontWeight.w400,
      fontStyle: italic ? ui.FontStyle.italic : ui.FontStyle.normal,
      height: height,
    ));
    pb.addText(text);
    pb.pop();
  }

  void gap([double size = 6]) => run('\n', size, height: 1.0);

  for (final raw in blocks) {
    if (raw is! Map) continue;
    final text = (raw['text'] ?? '').toString();

    switch (raw['t']) {
      case 'h1':
        run('$text\n', 24, bold: true, color: 0xFF1F2A44, height: 1.3);
        gap(8);
        break;
      case 'h2':
        run('$text\n', 19, bold: true, color: 0xFF2B3A67, height: 1.3);
        gap(6);
        break;
      case 'h3':
        run('$text\n', 15.5, bold: true, color: 0xFF3B4A7A, height: 1.3);
        gap(4);
        break;
      case 'quote':
        run('    $text\n', 13, italic: true, color: 0xFF555555);
        gap();
        break;
      case 'ul':
        for (final i in (raw['items'] as List? ?? const [])) {
          run('\u2022  $i\n', 13);
        }
        gap();
        break;
      case 'ol':
        var n = 1;
        for (final i in (raw['items'] as List? ?? const [])) {
          run('${n++}.  $i\n', 13);
        }
        gap();
        break;
      case 'table':
        for (final r in (raw['rows'] as List? ?? const [])) {
          run('${(r as List).join('   |   ')}\n', 12.5);
        }
        gap();
        break;
      default:
        run('$text\n', 13);
        gap(5);
    }
  }

  final paragraph = pb.build();
  paragraph.layout(const ui.ParagraphConstraints(width: contentW));

  final lines = paragraph.computeLineMetrics();
  final ranges = <List<double>>[]; // [startY, endY]

  if (lines.isEmpty) {
    ranges.add([0.0, 10.0]);
  } else {
    var start = lines.first.baseline - lines.first.ascent;
    var lastBottom = start;

    for (var i = 0; i < lines.length; i++) {
      final top = lines[i].baseline - lines[i].ascent;
      final bottom = lines[i].baseline + lines[i].descent;

      if (bottom - start > contentH && lastBottom > start) {
        ranges.add([start, lastBottom]);
        start = top;
      }
      lastBottom = bottom;
    }
    ranges.add([start, lastBottom]);
  }

  final doc = pw.Document();

  for (final range in ranges) {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    canvas.scale(scale, scale);
    canvas.drawRect(const ui.Rect.fromLTWH(0, 0, pageW, pageH), ui.Paint()..color = const ui.Color(0xFFFFFFFF));
    canvas.save();
    canvas.clipRect(ui.Rect.fromLTWH(margin, margin, contentW, (range[1] - range[0]) + 1));
    canvas.translate(0, -range[0]);
    canvas.drawParagraph(paragraph, const ui.Offset(margin, margin));
    canvas.restore();

    final picture = recorder.endRecording();
    final image = await picture.toImage((pageW * scale).round(), (pageH * scale).round());
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    picture.dispose();

    if (data == null) throw 'The page could not be drawn.';

    final bytes = data.buffer.asUint8List();
    final mem = pw.MemoryImage(bytes);

    doc.addPage(pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: pw.EdgeInsets.zero,
      build: (ctx) => pw.Image(mem, fit: pw.BoxFit.fill),
    ));
  }

  paragraph.dispose();
  return Uint8List.fromList(await doc.save());
}

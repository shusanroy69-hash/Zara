import 'package:flutter/material.dart';

// A small, dependency-free syntax highlighter. It colours comments, strings, numbers, keywords and
// HTML/XML tags. It is deliberately simple: it never fails on odd input, it only colours less.

const _kw = <String>{
  'abstract','as','assert','async','await','break','case','catch','class','const','continue','def','default',
  'del','do','elif','else','enum','except','export','extends','extern','false','final','finally','for','from',
  'function','if','implements','import','in','int','is','late','let','lambda','new','none','null','nullptr','or',
  'and','not','package','pass','private','protected','public','raise','return','self','static','struct','super',
  'switch','this','throw','true','try','typedef','var','void','while','with','yield','using','namespace','include',
  'echo','foreach','fn','bool','double','float','char','string','long','short','unsigned','signed','interface',
  'None','True','False','print','require','define','endif','ifdef','template','typename','override','get','set',
};

class CodeHighlighter {
  static List<TextSpan> spans(String code, String ext, {required bool dark}) {
    final cText = dark ? const Color(0xFFE6E9F2) : const Color(0xFF1F2430);
    final cKw = dark ? const Color(0xFFFF8CC6) : const Color(0xFFB4236B);
    final cStr = dark ? const Color(0xFF9BE59B) : const Color(0xFF1E7A34);
    final cNum = dark ? const Color(0xFFF5C06B) : const Color(0xFFB36200);
    final cCom = dark ? const Color(0xFF7D869C) : const Color(0xFF7A8294);
    final cTag = dark ? const Color(0xFF7DB5FF) : const Color(0xFF1B5FC4);

    final markup = ext == 'html' || ext == 'xml';
    final hashComment = ext == 'py' || ext == 'php';
    final slashComment = !markup && ext != 'py' && ext != 'json';

    final out = <TextSpan>[];
    final n = code.length;
    var i = 0;
    final buf = StringBuffer();

    void flush() {
      if (buf.isNotEmpty) {
        out.add(TextSpan(text: buf.toString(), style: TextStyle(color: cText)));
        buf.clear();
      }
    }

    void add(String s, Color c) {
      flush();
      out.add(TextSpan(text: s, style: TextStyle(color: c)));
    }

    bool starts(String s) => code.startsWith(s, i);

    while (i < n) {
      final ch = code[i];

      if (markup && starts('<!--')) {
        var e = code.indexOf('-->', i + 4);
        e = e < 0 ? n : e + 3;
        add(code.substring(i, e), cCom);
        i = e;
        continue;
      }

      if (markup && ch == '<') {
        var e = code.indexOf('>', i);
        e = e < 0 ? n : e + 1;
        add(code.substring(i, e), cTag);
        i = e;
        continue;
      }

      if (slashComment && starts('//')) {
        var e = code.indexOf('\n', i);
        if (e < 0) e = n;
        add(code.substring(i, e), cCom);
        i = e;
        continue;
      }

      if (slashComment && starts('/*')) {
        var e = code.indexOf('*/', i + 2);
        e = e < 0 ? n : e + 2;
        add(code.substring(i, e), cCom);
        i = e;
        continue;
      }

      if (hashComment && ch == '#') {
        var e = code.indexOf('\n', i);
        if (e < 0) e = n;
        add(code.substring(i, e), cCom);
        i = e;
        continue;
      }

      if (ch == '"' || ch == "'" || (ch == '`' && ext == 'js')) {
        var j = i + 1;
        while (j < n && code[j] != ch && code[j] != '\n') {
          if (code[j] == '\\' && j + 1 < n) j++;
          j++;
        }
        if (j < n && code[j] == ch) j++;
        add(code.substring(i, j), cStr);
        i = j;
        continue;
      }

      if (RegExp(r'[0-9]').hasMatch(ch) && (i == 0 || !RegExp(r'[A-Za-z_]').hasMatch(code[i - 1]))) {
        var j = i;
        while (j < n && RegExp(r'[0-9A-Fa-fxX._]').hasMatch(code[j])) {
          j++;
        }
        add(code.substring(i, j), cNum);
        i = j;
        continue;
      }

      if (RegExp(r'[A-Za-z_]').hasMatch(ch)) {
        var j = i;
        while (j < n && RegExp(r'[A-Za-z0-9_]').hasMatch(code[j])) {
          j++;
        }
        final w = code.substring(i, j);
        if (ext != 'json' && _kw.contains(w)) {
          add(w, cKw);
        } else {
          buf.write(w);
        }
        i = j;
        continue;
      }

      buf.write(ch);
      i++;
    }

    flush();
    return out;
  }
}

// Code with line numbers. Long lines scroll sideways together; the text is selectable.
class CodeView extends StatelessWidget {
  final String code;
  final String ext;
  final double fontSize;

  const CodeView({super.key, required this.code, required this.ext, this.fontSize = 12.5});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final lines = code.split('\n');
    final gutterW = (lines.length.toString().length * 9.0) + 14;
    final style = TextStyle(fontFamily: 'monospace', fontSize: fontSize, height: 1.45);

    final nums = StringBuffer();
    for (var i = 1; i <= lines.length; i++) {
      nums.write(i == lines.length ? '$i' : '$i\n');
    }

    return Container(
      color: dark ? const Color(0xFF12151D) : const Color(0xFFF5F6FA),
      child: SingleChildScrollView(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(0, 10, 16, 16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: gutterW,
                  child: Text(
                    nums.toString(),
                    textAlign: TextAlign.right,
                    style: style.copyWith(color: dark ? const Color(0xFF5E6679) : const Color(0xFF9AA2B5)),
                  ),
                ),
                const SizedBox(width: 10),
                SelectableText.rich(
                  TextSpan(style: style, children: CodeHighlighter.spans(code, ext, dark: dark)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

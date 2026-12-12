import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'glass_ui.dart';

// Splits a chat message into normal text, code blocks and prompt blocks,
// and draws each code / prompt block in its own box with a Copy button.

enum BlockKind { text, code, prompt }

class MsgBlock {
  final BlockKind kind;
  final String lang;
  final String content;
  final bool open; // the closing fence has not arrived yet (still streaming)

  const MsgBlock(this.kind, this.content, {this.lang = '', this.open = false});
}

// A block starts with a line of 3 or more backticks (optionally followed by a
// language name) and ends with a line of at least as many backticks.
// The language "prompt" makes a Prompt Block; every other language is a Code Block.
List<MsgBlock> parseBlocks(String input) {
  // Ordinary messages (no fence at all) are returned untouched.
  if (!input.contains('```')) {
    return [MsgBlock(BlockKind.text, input)];
  }

  final text = input.replaceAll('\r\n', '\n');
  final out = <MsgBlock>[];
  final buf = <String>[];
  final openRe = RegExp(r'^(`{3,})\s*([^\s`]*)');

  var inFence = false;
  var fenceLen = 3;
  var fenceLang = '';

  void flushText() {
    final t = buf.join('\n').trim();
    buf.clear();
    if (t.isNotEmpty) out.add(MsgBlock(BlockKind.text, t));
  }

  void flushFence(bool open) {
    final c = buf.join('\n');
    buf.clear();
    final kind = fenceLang == 'prompt' ? BlockKind.prompt : BlockKind.code;
    out.add(MsgBlock(kind, c, lang: fenceLang, open: open));
  }

  for (final raw in text.split('\n')) {
    final line = raw.trimLeft();

    if (!inFence) {
      final m = openRe.firstMatch(line);
      if (m != null) {
        flushText();
        inFence = true;
        fenceLen = m.group(1)!.length;
        fenceLang = (m.group(2) ?? '').toLowerCase();
      } else {
        buf.add(raw);
      }
    } else {
      final closes = RegExp('^`{$fenceLen,}\\s*\$').hasMatch(line);
      if (closes) {
        flushFence(false);
        inFence = false;
        fenceLang = '';
      } else {
        buf.add(raw);
      }
    }
  }

  if (inFence) {
    flushFence(true);
  } else {
    flushText();
  }

  if (out.isEmpty) out.add(MsgBlock(BlockKind.text, input));
  return out;
}

// ---------- simple syntax colours (no extra package) ----------

const _cKeyword = Color(0xFFC792EA);
const _cString = Color(0xFFC3E88D);
const _cNumber = Color(0xFFF78C6C);
const _cComment = Color(0xFF7F8EA3);

const _plainLangs = <String>{
  '',
  'text',
  'txt',
  'plaintext',
  'markdown',
  'md',
  'prompt',
  'log',
  'csv',
};

const _hashLangs = <String>{
  'python',
  'py',
  'bash',
  'sh',
  'shell',
  'zsh',
  'yaml',
  'yml',
  'ruby',
  'rb',
  'toml',
  'r',
  'perl',
  'powershell',
  'ps1',
  'dockerfile',
  'makefile',
  'conf',
  'ini',
};

const _keywords =
    r'\b(?:abstract|as|async|await|break|case|catch|class|const|continue|def|default|do|else|elif|enum|export|extends|final|finally|for|from|function|if|implements|import|in|interface|is|lambda|let|new|null|nil|override|package|private|protected|public|return|static|struct|super|switch|this|throw|try|typedef|var|void|while|with|yield|true|false|None|True|False|fun|val|fn|pub|use|mod|impl|trait|match|select|from|where|insert|update|delete|create|table|into|values|set|and|or|not|int|string|bool|double|float|long|char|echo|fi|then|done)\b';

List<TextSpan> highlightCode(String code, String lang) {
  final l = lang.toLowerCase();
  if (_plainLangs.contains(l) || code.length > 20000) {
    return [TextSpan(text: code)];
  }

  String comment;
  if (_hashLangs.contains(l)) {
    comment = r'#[^\n]*';
  } else if (l == 'sql') {
    comment = r'--[^\n]*|/\*[\s\S]*?(?:\*/|$)';
  } else if (l == 'html' || l == 'xml' || l == 'svg') {
    comment = r'<!--[\s\S]*?(?:-->|$)';
  } else {
    comment = r'//[^\n]*|/\*[\s\S]*?(?:\*/|$)';
  }

  final dq3 = r'"""[\s\S]*?(?:"""|$)';
  final sq3 = r"'''[\s\S]*?(?:'''|$)";
  final dq = r'"(?:\\.|[^"\\\n])*"?';
  final sq = r"'(?:\\.|[^'\\\n])*'?";
  final bt = r'`(?:\\.|[^`\\])*`?';
  final strings = '$dq3|$sq3|$dq|$sq|$bt';
  const number = r'\b\d+(?:\.\d+)?\b';

  final re = RegExp('($comment)|($strings)|($number)|($_keywords)');

  final spans = <TextSpan>[];
  var last = 0;

  for (final m in re.allMatches(code)) {
    if (m.start > last) {
      spans.add(TextSpan(text: code.substring(last, m.start)));
    }

    final t = m.group(0) ?? '';
    Color color;
    FontStyle? fontStyle;

    if (m.group(1) != null) {
      color = _cComment;
      fontStyle = FontStyle.italic;
    } else if (m.group(2) != null) {
      color = _cString;
    } else if (m.group(3) != null) {
      color = _cNumber;
    } else {
      color = _cKeyword;
    }

    spans.add(TextSpan(
      text: t,
      style: TextStyle(color: color, fontStyle: fontStyle),
    ));
    last = m.end;
  }

  if (last < code.length) {
    spans.add(TextSpan(text: code.substring(last)));
  }

  return spans;
}

// ---------- widgets ----------

// The text of one chat message. Normal messages look exactly as before;
// code and prompts get their own boxes with a Copy button.
class MessageBody extends StatelessWidget {
  final String text;
  final Color fg;

  const MessageBody({super.key, required this.text, required this.fg});

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(color: fg, fontSize: 15.5, height: 1.35);
    final blocks = parseBlocks(text);

    if (blocks.length == 1 && blocks.first.kind == BlockKind.text) {
      return SelectableText(text, style: style);
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final b in blocks)
          if (b.kind == BlockKind.text)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: SelectableText(b.content, style: style),
            )
          else
            SizedBox(
              width: double.infinity,
              child: CodeBlockView(block: b),
            ),
      ],
    );
  }
}

class CodeBlockView extends StatefulWidget {
  final MsgBlock block;

  const CodeBlockView({super.key, required this.block});

  @override
  State<CodeBlockView> createState() => _CodeBlockViewState();
}

class _CodeBlockViewState extends State<CodeBlockView> {
  bool _copied = false;

  Future<void> _copy() async {
    // Copies the whole block exactly as written, with nothing missing.
    await Clipboard.setData(ClipboardData(text: widget.block.content));

    if (!mounted) return;
    setState(() => _copied = true);

    await Future.delayed(const Duration(milliseconds: 1600));

    if (mounted) setState(() => _copied = false);
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.block;
    final isPrompt = b.kind == BlockKind.prompt;
    final dark = isDark(context);

    final panel = isPrompt
        ? (dark ? const Color(0xFF241F4D) : const Color(0xFFEDE9FF))
        : const Color(0xFF0F172A);
    final header = isPrompt
        ? (dark ? const Color(0xFF30296B) : const Color(0xFFDCD5FF))
        : const Color(0xFF1E293B);
    final headerText = isPrompt
        ? (dark ? const Color(0xFFD9D4FF) : const Color(0xFF3B2F8F))
        : const Color(0xFF9FB0C8);
    final bodyText = isPrompt
        ? (dark ? Colors.white : const Color(0xFF1B1647))
        : const Color(0xFFE6EDF3);

    final label = isPrompt
        ? 'Prompt'
        : (b.lang.isEmpty ? 'Code' : b.lang);

    final Widget body;
    if (isPrompt) {
      body = Padding(
        padding: const EdgeInsets.all(12),
        child: SelectableText(
          b.content,
          style: TextStyle(color: bodyText, fontSize: 14.5, height: 1.4),
        ),
      );
    } else {
      final mono = TextStyle(
        fontFamily: 'monospace',
        fontSize: 13,
        height: 1.45,
        color: bodyText,
      );
      body = SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.all(12),
        child: SelectableText.rich(
          TextSpan(children: highlightCode(b.content, b.lang)),
          style: mono,
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        color: panel,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0x33FFFFFF)),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              color: header,
              padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
              child: Row(
                children: [
                  Icon(
                    isPrompt ? Icons.auto_awesome_rounded : Icons.code_rounded,
                    size: 16,
                    color: headerText,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      b.open ? '$label  (writing...)' : label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: headerText,
                      ),
                    ),
                  ),
                  Pop(
                    onTap: _copy,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0x22FFFFFF),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _copied ? Icons.check_rounded : Icons.copy_rounded,
                            size: 15,
                            color: headerText,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            _copied ? 'Copied' : 'Copy',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: headerText,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            body,
          ],
        ),
      ),
    );
  }
}

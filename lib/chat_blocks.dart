
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

enum BlockKind { text, code, prompt }

class MsgBlock {
  final BlockKind kind;
  final String content;
  final String language;

  const MsgBlock({
    required this.kind,
    required this.content,
    this.language = '',
  });
}

List<MsgBlock> parseBlocks(String input) {
  final blocks = <MsgBlock>[];
  final regex = RegExp(
    r'```([a-zA-Z0-9_+#.-]*)[ \t]*\r?\n([\s\S]*?)```',
  );

  int lastIndex = 0;

  for (final match in regex.allMatches(input)) {
    if (match.start > lastIndex) {
      final text = input.substring(lastIndex, match.start).trim();
      if (text.isNotEmpty) {
        blocks.add(MsgBlock(
          kind: BlockKind.text,
          content: text,
        ));
      }
    }

    final language = (match.group(1) ?? '').trim().toLowerCase();
    final content = (match.group(2) ?? '').trim();

    final isPrompt = language == 'prompt';

    blocks.add(MsgBlock(
      kind: isPrompt ? BlockKind.prompt : BlockKind.code,
      content: content,
      language: isPrompt ? 'prompt' : language,
    ));

    lastIndex = match.end;
  }

  if (lastIndex < input.length) {
    final text = input.substring(lastIndex).trim();
    if (text.isNotEmpty) {
      blocks.add(MsgBlock(
        kind: BlockKind.text,
        content: text,
      ));
    }
  }

  if (blocks.isEmpty && input.trim().isNotEmpty) {
    blocks.add(MsgBlock(
      kind: BlockKind.text,
      content: input.trim(),
    ));
  }

  return blocks;
}

class MessageBody extends StatelessWidget {
  final String text;
  final Color fg;

  const MessageBody({
    super.key,
    required this.text,
    required this.fg,
  });

  @override
  Widget build(BuildContext context) {
    final blocks = parseBlocks(text);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (int i = 0; i < blocks.length; i++) ...[
          if (i > 0) const SizedBox(height: 12),
          if (blocks[i].kind == BlockKind.text)
            SelectableText(
              blocks[i].content,
              style: TextStyle(
                color: fg,
                fontSize: 15,
                height: 1.5,
              ),
            )
          else if (blocks[i].kind == BlockKind.code)
            CodeBlockView(
              content: blocks[i].content,
              language: blocks[i].language,
              isPrompt: false,
            )
          else
            CodeBlockView(
              content: blocks[i].content,
              language: 'prompt',
              isPrompt: true,
            ),
        ],
      ],
    );
  }
}

class CodeBlockView extends StatelessWidget {
  final String content;
  final String language;
  final bool isPrompt;

  const CodeBlockView({
    super.key,
    required this.content,
    this.language = '',
    this.isPrompt = false,
  });

  Future<void> _copy(BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: content));

    if (!context.mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          isPrompt ? 'Prompt copied' : 'Code copied',
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final title = isPrompt
        ? 'Prompt'
        : (language.isEmpty ? 'Code' : language.toUpperCase());

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: const Color(0xFF111318),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isPrompt
              ? const Color(0xFFB58B42)
              : const Color(0xFF414650),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 9,
            ),
            child: Row(
              children: [
                Icon(
                  isPrompt ? Icons.auto_awesome : Icons.code,
                  size: 17,
                  color: isPrompt
                      ? const Color(0xFFE5BD72)
                      : Colors.lightBlueAccent,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.9),
                      fontWeight: FontWeight.w600,
                      fontSize: 12,
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: () => _copy(context),
                  icon: const Icon(Icons.copy, size: 15),
                  label: Text(isPrompt ? 'Copy Prompt' : 'Copy Code'),
                  style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFFE5BD72),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    visualDensity: VisualDensity.compact,
                  ),
                ),
              ],
            ),
          ),
          const Divider(
            height: 1,
            color: Color(0xFF343943),
          ),
          Padding(
            padding: const EdgeInsets.all(13),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SelectableText(
                content,
                style: const TextStyle(
                  color: Color(0xFFE6E8ED),
                  fontSize: 13,
                  height: 1.6,
                  fontFamily: 'monospace',
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

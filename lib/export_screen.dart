import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import 'attachment_models.dart';
import 'attachment_pipeline.dart';
import 'chat_store.dart';
import 'glass_ui.dart';

String _two(int n) => n.toString().padLeft(2, '0');

String _stamp(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  return '${d.year}-${_two(d.month)}-${_two(d.day)} ${_two(d.hour)}:${_two(d.minute)}';
}

String _day(DateTime d) => '${d.year}-${_two(d.month)}-${_two(d.day)}';

// ---------- building the ZIP ----------

class ChatExporter {
  static Map<String, dynamic> _msgJson(Msg m) => {
        'sender': m.isNotice
            ? 'notice'
            : m.isError
                ? 'error'
                : m.mine
                    ? 'user'
                    : 'zara',
        'time': m.ts > 0 ? DateTime.fromMillisecondsSinceEpoch(m.ts).toIso8601String() : null,
        'text': m.text,
        'pinned': m.isPinned,
        if (m.attachments.isNotEmpty)
          'attachments': [
            for (final a in m.attachments)
              {
                'name': a.name,
                'type': a.kind.name,
                'size_bytes': a.size,
                'status': a.status,
              }
          ],
      };

  static String _senderLabel(Msg m) => m.isNotice
      ? 'Notice'
      : m.isError
          ? 'Error'
          : m.mine
              ? 'You'
              : 'Zara';

  static String _chatTxt(Chat c) {
    final b = StringBuffer()
      ..writeln('Zara chat: ${c.title}')
      ..writeln('Last updated: ${_stamp(c.updated)}')
      ..writeln('Messages: ${c.msgs.length}')
      ..writeln('=' * 40)
      ..writeln();

    for (final m in c.msgs) {
      final time = m.ts > 0 ? '[${_stamp(m.ts)}] ' : '';
      b.writeln('$time${_senderLabel(m)}:');

      for (final a in m.attachments) {
        final size = humanSize(a.size);
        b.writeln('  [Attachment: ${a.name}${size.isEmpty ? '' : ' - $size'}]');
      }

      if (m.text.trim().isNotEmpty) b.writeln(m.text.trim());
      b.writeln();
    }

    return b.toString();
  }

  // Only the chat content is exported: no login tokens, keys or storage paths.
  static Uint8List buildZip(List<Chat> chats, DateTime now) {
    final archive = Archive();
    final pretty = const JsonEncoder.withIndent('  ');

    void add(String name, String content) {
      final bytes = utf8.encode(content);
      archive.addFile(ArchiveFile(name, bytes.length, bytes));
    }

    final summary = StringBuffer()
      ..writeln('Zara chat export')
      ..writeln('Export date: ${_day(now)} ${_two(now.hour)}:${_two(now.minute)}')
      ..writeln('Conversations exported: ${chats.length}')
      ..writeln()
      ..writeln('Files:');

    for (var i = 0; i < chats.length; i++) {
      final c = chats[i];
      final n = (i + 1).toString().padLeft(3, '0');

      add(
        'chat_$n.json',
        pretty.convert({
          'title': c.title,
          'last_updated': DateTime.fromMillisecondsSinceEpoch(c.updated).toIso8601String(),
          'message_count': c.msgs.length,
          'messages': c.msgs.map(_msgJson).toList(),
        }),
      );
      add('chat_$n.txt', _chatTxt(c));

      summary.writeln('chat_$n - ${c.title} (${c.msgs.length} messages)');
    }

    add('export_summary.txt', summary.toString());

    final out = ZipEncoder().encode(archive);
    if (out == null || out.isEmpty) throw 'The ZIP file could not be created.';

    return Uint8List.fromList(out);
  }
}

// ---------- Clear All (used by Settings and by the export screen) ----------

// Asks first, deletes only the signed-in user's chat history, and reports success
// only when the history is really gone. Profile and memories are never touched.
Future<bool> confirmAndClearAllChats(BuildContext context) async {
  final dark = isDark(context);

  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: dark ? const Color(0xEE1B2145) : const Color(0xEEFFFFFF),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      title: const Text('Clear all chat history?'),
      content: const Text(
        'Are you sure you want to delete all chat history? This action cannot be undone.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: const Color(0xFFE53935)),
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Clear All'),
        ),
      ],
    ),
  );

  if (ok != true) return false;

  String? failure;

  try {
    final paths = [
      for (final c in await ChatStore.loadAll())
        for (final m in c.msgs)
          for (final a in m.attachments)
            if (a.path != null) a.path!
    ];

    await ChatStore.clearAll();

    final left = await ChatStore.loadAll();
    if (left.isNotEmpty) {
      failure = 'Some chats could not be deleted. Please try again.';
    } else if (paths.isNotEmpty) {
      AttachmentPipeline.deleteRemote(paths); // uploaded files of those chats, best effort
    }
  } catch (_) {
    failure = 'Chat history could not be deleted. Please try again.';
  }

  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(failure ?? 'All chat history was deleted.'),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 3),
      ),
    );
  }

  return failure == null;
}

// ---------- the export screen ----------

class ChatExportScreen extends StatefulWidget {
  const ChatExportScreen({super.key});

  @override
  State<ChatExportScreen> createState() => _ChatExportScreenState();
}

class _ChatExportScreenState extends State<ChatExportScreen> {
  List<Chat> _chats = [];
  final Set<String> _selected = {};
  bool _loading = true;
  bool _working = false;
  String _status = '';
  bool _statusIsError = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final list = await ChatStore.loadAll();
    if (!mounted) return;

    setState(() {
      _chats = list;
      _selected.removeWhere((id) => !list.any((c) => c.id == id));
      _loading = false;
    });
  }

  void _toggle(Chat c) {
    setState(() {
      if (!_selected.add(c.id)) _selected.remove(c.id);
    });
  }

  void _selectAll() => setState(() => _selected.addAll(_chats.map((c) => c.id)));

  void _selectNone() => setState(() => _selected.clear());

  Future<void> _clearAll() async {
    final done = await confirmAndClearAllChats(context);
    if (done && mounted) {
      setState(() {
        _status = '';
        _selected.clear();
      });
      await _load();
    }
  }

  Future<void> _download() async {
    if (_working) return;

    if (_selected.isEmpty) {
      setState(() {
        _status = 'Select at least one conversation first.';
        _statusIsError = true;
      });
      return;
    }

    setState(() {
      _working = true;
      _status = 'Creating the ZIP file...';
      _statusIsError = false;
    });

    try {
      final chosen = _chats.where((c) => _selected.contains(c.id)).toList();
      final now = DateTime.now();
      final bytes = ChatExporter.buildZip(chosen, now);
      final fileName = 'Zara_Chat_Export_${_day(now)}.zip';

      if (mounted) setState(() => _status = 'Choose where to save the file...');

      final saved = await FilePicker.platform.saveFile(
        dialogTitle: 'Save chat export',
        fileName: fileName,
        bytes: bytes,
      );

      if (!mounted) return;

      setState(() {
        if (saved == null) {
          _status = 'Saving was cancelled. Nothing was saved.';
          _statusIsError = true;
        } else {
          _status = '$fileName saved (${chosen.length} conversation${chosen.length == 1 ? '' : 's'}). '
              'Open it from your phone\'s file manager.';
          _statusIsError = false;
        }
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _status = 'The export could not be saved: ${e is String ? e : 'please try again'}';
          _statusIsError = true;
        });
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fg = fgOf(context);
    final count = _selected.length;
    final allSelected = _chats.isNotEmpty && count == _chats.length;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Column(
        children: [
          SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
              child: Glass(
                radius: 26,
                blur: 20,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                child: Row(
                  children: [
                    GlassIconButton(
                      icon: Icons.arrow_back_rounded,
                      tip: 'Back',
                      onTap: () => Navigator.pop(context),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Export Chats',
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: fg),
                      ),
                    ),
                    TextButton(
                      onPressed: (_working || _chats.isEmpty) ? null : _clearAll,
                      child: const Text(
                        'Clear All',
                        style: TextStyle(color: Color(0xFFFF6B6B), fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (!_loading && _chats.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 10, 2),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      count == 1 ? '1 conversation selected' : '$count conversations selected',
                      style: TextStyle(color: fg.withAlpha(200), fontWeight: FontWeight.w600),
                    ),
                  ),
                  TextButton(
                    onPressed: _working ? null : (allSelected ? _selectNone : _selectAll),
                    child: Text(allSelected ? 'Deselect all' : 'Select all'),
                  ),
                ],
              ),
            ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _chats.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(28),
                          child: Text(
                            'There are no saved conversations to export yet.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: fg.withAlpha(190), fontSize: 15),
                          ),
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
                        itemCount: _chats.length,
                        itemBuilder: (_, i) {
                          final c = _chats[i];
                          final on = _selected.contains(c.id);

                          return Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: _working ? null : () => _toggle(c),
                              child: GlassBox(
                                radius: 18,
                                tint: on ? const Color(0xFF4F8DFF) : null,
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                child: Row(
                                  children: [
                                    Checkbox(
                                      value: on,
                                      onChanged: _working ? null : (_) => _toggle(c),
                                    ),
                                    const SizedBox(width: 4),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            c.title,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: fg,
                                              fontSize: 15,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            '${_stamp(c.updated)}  ·  ${c.msgs.length} messages',
                                            style: TextStyle(color: fg.withAlpha(150), fontSize: 12),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_status.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        _status,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13,
                          color: _statusIsError ? const Color(0xFFFF6B6B) : fg.withAlpha(210),
                        ),
                      ),
                    ),
                  Pop(
                    onTap: (_working || _chats.isEmpty) ? null : _download,
                    child: Opacity(
                      opacity: (count == 0 || _chats.isEmpty) ? 0.5 : 1,
                      child: Container(
                        height: 52,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(26),
                          gradient: const LinearGradient(
                            colors: [Color(0xFF3F7BFF), Color(0xFF6C5CFF)],
                          ),
                        ),
                        child: _working
                            ? const SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white),
                              )
                            : const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.download_rounded, color: Colors.white),
                                  SizedBox(width: 8),
                                  Text(
                                    'Download Selected Chats',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 16.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ],
                              ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'code_highlight.dart';
import 'gen_engine.dart';
import 'gen_io.dart';
import 'gen_models.dart';

// Preview + edit page for one generated file.
// The preview is drawn from the file's content (the same content the real file is built from).
class FilePreviewScreen extends StatefulWidget {
  final Map<String, dynamic> spec;
  final void Function(Map<String, dynamic> updated) onSave;
  final void Function(Map<String, dynamic> created) onSaveAsNew;

  const FilePreviewScreen({
    super.key,
    required this.spec,
    required this.onSave,
    required this.onSaveAsNew,
  });

  @override
  State<FilePreviewScreen> createState() => _FilePreviewScreenState();
}

class _FilePreviewScreenState extends State<FilePreviewScreen> {
  late Map<String, dynamic> _spec;
  bool _editing = false;
  bool _busy = false;
  String _status = '';
  bool _statusIsError = false;

  // edit state
  final TextEditingController _text = TextEditingController();
  List<TextEditingController> _sheetCtrls = [];
  int _sheetIndex = 0;
  late List<Map<String, dynamic>> _entries; // zip entries while editing

  @override
  void initState() {
    super.initState();
    _spec = cloneSpec(widget.spec);
  }

  @override
  void dispose() {
    _text.dispose();
    for (final c in _sheetCtrls) {
      c.dispose();
    }
    super.dispose();
  }

  String get _name => (_spec['name'] ?? 'file').toString();
  String get _ext => extOf(_name);
  String get _kind => (_spec['kind'] ?? '').toString();

  void _say(String s, {bool error = false}) {
    if (!mounted) return;
    setState(() {
      _status = s;
      _statusIsError = error;
    });
  }

  // ---------- actions ----------

  Future<Uint8List> _bytes() async {
    final spec = _editing ? _collect() : _spec;
    return GenEngine.build(spec);
  }

  Future<void> _download() async {
    if (_busy) return;
    setState(() => _busy = true);
    _say('Generating File');
    try {
      final bytes = await _bytes();
      _say('Downloading');
      final ok = await GenIO.download(_name, bytes);
      _say(ok ? 'File saved' : 'Saving was cancelled');
    } catch (e) {
      _say('Could not create this file: $e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _share() async {
    if (_busy) return;
    setState(() => _busy = true);
    _say('Generating File');
    try {
      final bytes = await _bytes();
      await GenIO.share(_name, bytes, GenEngine.mime(_spec));
      _say('');
    } catch (e) {
      _say('Could not share this file: $e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _plainCode() {
    if (_kind == 'code') {
      return _editing ? _text.text : (_spec['content'] ?? '').toString();
    }
    return '';
  }

  Future<void> _copyCode() async {
    await Clipboard.setData(ClipboardData(text: _plainCode()));
    _say('Code copied');
  }

  // ---------- editing ----------

  void _startEdit() {
    for (final c in _sheetCtrls) {
      c.dispose();
    }
    _sheetCtrls = [];
    _entries = [];

    switch (_kind) {
      case 'document':
        _text.text = blocksToText((_spec['blocks'] as List?) ?? const []);
        break;
      case 'slides':
        _text.text = slidesToText((_spec['slides'] as List?) ?? const []);
        break;
      case 'sheet':
        final sheets = (_spec['sheets'] as List?) ?? const [];
        _sheetCtrls = sheets.map((s) => TextEditingController(text: csvEncode((s as Map)['rows'] as List? ?? const []))).toList();
        _sheetIndex = 0;
        break;
      case 'zip':
        _entries = ((_spec['entries'] as List?) ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
        break;
      default:
        _text.text = (_spec['content'] ?? '').toString();
    }

    setState(() {
      _editing = true;
      _status = '';
    });
  }

  // Builds a new spec from what is typed in the editor (does not change the original).
  Map<String, dynamic> _collect() {
    final s = cloneSpec(_spec);

    switch (_kind) {
      case 'document':
        s['blocks'] = textToBlocks(_text.text);
        break;
      case 'slides':
        s['slides'] = textToSlides(_text.text);
        break;
      case 'sheet':
        final old = (_spec['sheets'] as List?) ?? const [];
        final out = <Map<String, dynamic>>[];
        for (var i = 0; i < _sheetCtrls.length; i++) {
          out.add({
            'name': (old[i] as Map)['name'],
            'rows': csvDecode(_sheetCtrls[i].text),
          });
        }
        s['sheets'] = out;
        break;
      case 'zip':
        s['entries'] = _entries.map((e) => Map<String, dynamic>.from(e)).toList();
        break;
      default:
        s['content'] = _text.text;
    }

    return s;
  }

  bool _hasContent(Map<String, dynamic> s) {
    switch (_kind) {
      case 'document':
        return (s['blocks'] as List).isNotEmpty;
      case 'slides':
        return (s['slides'] as List).isNotEmpty;
      case 'sheet':
        return (s['sheets'] as List).isNotEmpty;
      case 'zip':
        return (s['entries'] as List).isNotEmpty;
      default:
        return (s['content'] ?? '').toString().isNotEmpty;
    }
  }

  void _save() {
    final s = _collect();
    if (!_hasContent(s)) {
      _say('Nothing to save: the content is empty.', error: true);
      return;
    }
    widget.onSave(s);
    setState(() {
      _spec = s;
      _editing = false;
      _status = 'Changes saved';
      _statusIsError = false;
    });
  }

  Future<void> _saveAsNew() async {
    final s = _collect();
    if (!_hasContent(s)) {
      _say('Nothing to save: the content is empty.', error: true);
      return;
    }

    final ctrl = TextEditingController(text: '${baseOf(_name)}_edited.$_ext');
    final chosen = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Save as new file'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'File name'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: const Text('Save')),
        ],
      ),
    );
    ctrl.dispose();

    if (chosen == null || !mounted) return;

    var name = safeFileName(chosen, fallbackExt: _ext);
    if (extOf(name) != _ext) name = '${baseOf(name)}.$_ext';

    s['name'] = name;
    widget.onSaveAsNew(s);
    _say('Saved as $name. The original file is unchanged.');
  }

  void _cancelEdit() {
    setState(() {
      _editing = false;
      _status = '';
    });
  }

  // ---------- UI ----------

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fg = dark ? Colors.white : const Color(0xFF1F2430);

    return PopScope(
      canPop: !_editing,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _editing) _cancelEdit();
      },
      child: Scaffold(
        backgroundColor: dark ? const Color(0xFF0E1118) : const Color(0xFFF2F4F9),
        body: SafeArea(
          child: Column(
            children: [
              _toolbar(fg),
              if (_status.isNotEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  color: _statusIsError ? const Color(0x33FF6B6B) : const Color(0x226C8CFF),
                  child: Text(_status, style: TextStyle(fontSize: 12.5, color: fg)),
                ),
              if (_editing) _editBanner(fg),
              Expanded(child: _editing ? _editor(dark) : _viewer(dark)),
              if (_editing) _editBar(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _toolbar(Color fg) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 4, 2, 4),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Close',
            icon: Icon(Icons.close_rounded, color: fg),
            onPressed: () => _editing ? _cancelEdit() : Navigator.of(context).pop(),
          ),
          Expanded(
            child: Text(
              _name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: fg, fontSize: 15, fontWeight: FontWeight.w600),
            ),
          ),
          if (_kind == 'code')
            IconButton(
              tooltip: 'Copy code',
              visualDensity: VisualDensity.compact,
              icon: Icon(Icons.content_copy_rounded, color: fg, size: 20),
              onPressed: _copyCode,
            ),
          if (!_editing)
            IconButton(
              tooltip: 'Edit',
              visualDensity: VisualDensity.compact,
              icon: Icon(Icons.edit_rounded, color: fg, size: 20),
              onPressed: _busy ? null : _startEdit,
            ),
          IconButton(
            tooltip: 'Download',
            visualDensity: VisualDensity.compact,
            icon: Icon(Icons.download_rounded, color: fg, size: 22),
            onPressed: _busy ? null : _download,
          ),
          IconButton(
            tooltip: 'Share',
            visualDensity: VisualDensity.compact,
            icon: Icon(Icons.share_rounded, color: fg, size: 20),
            onPressed: _busy ? null : _share,
          ),
        ],
      ),
    );
  }

  Widget _editBanner(Color fg) {
    final extra = _ext == 'pdf'
        ? ' A PDF is rebuilt from this text; highlights, drawings and form fields are not supported.'
        : _ext == 'pptx'
            ? ' Separate slides with a line of three dashes (---). Start speaker notes with "Notes:".'
            : '';
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
      color: const Color(0x22F5A623),
      child: Text('Editing.$extra', style: TextStyle(fontSize: 12, color: fg.withAlpha(200))),
    );
  }

  Widget _editBar() {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      child: Row(
        children: [
          Expanded(
            child: OutlinedButton(onPressed: _saveAsNew, child: const Text('Save as New File')),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: FilledButton(onPressed: _save, child: const Text('Save')),
          ),
        ],
      ),
    );
  }

  // ---------- editors ----------

  Widget _field(TextEditingController c, {String? hint, bool mono = false}) {
    return Padding(
      padding: const EdgeInsets.all(10),
      child: TextField(
        controller: c,
        expands: true,
        maxLines: null,
        minLines: null,
        textAlignVertical: TextAlignVertical.top,
        keyboardType: TextInputType.multiline,
        style: TextStyle(fontSize: 14, fontFamily: mono ? 'monospace' : null, height: 1.4),
        decoration: InputDecoration(
          hintText: hint,
          border: const OutlineInputBorder(),
          filled: true,
        ),
      ),
    );
  }

  Widget _editor(bool dark) {
    switch (_kind) {
      case 'sheet':
        final sheets = (_spec['sheets'] as List?) ?? const [];
        return Column(
          children: [
            if (sheets.length > 1)
              SizedBox(
                height: 44,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  children: [
                    for (var i = 0; i < sheets.length; i++)
                      Padding(
                        padding: const EdgeInsets.all(4),
                        child: ChoiceChip(
                          label: Text((sheets[i] as Map)['name'].toString()),
                          selected: _sheetIndex == i,
                          onSelected: (_) => setState(() => _sheetIndex = i),
                        ),
                      ),
                  ],
                ),
              ),
            Expanded(
              child: _sheetCtrls.isEmpty
                  ? const SizedBox()
                  : _field(_sheetCtrls[_sheetIndex.clamp(0, _sheetCtrls.length - 1)],
                      hint: 'One row per line, cells separated by commas', mono: true),
            ),
          ],
        );
      case 'zip':
        return _zipList(editable: true);
      case 'code':
        return _field(_text, mono: true);
      default:
        return _field(_text);
    }
  }

  // ---------- viewers ----------

  Widget _viewer(bool dark) {
    switch (_kind) {
      case 'sheet':
        return _SheetView(sheets: ((_spec['sheets'] as List?) ?? const []).whereType<Map>().toList(), dark: dark);
      case 'slides':
        return _SlidesView(slides: ((_spec['slides'] as List?) ?? const []).whereType<Map>().toList(), dark: dark);
      case 'zip':
        return _zipList(editable: false);
      case 'code':
        return CodeView(code: (_spec['content'] ?? '').toString(), ext: _ext);
      default:
        return _DocView(blocks: ((_spec['blocks'] as List?) ?? const []).whereType<Map>().toList(), dark: dark, isPdf: _ext == 'pdf');
    }
  }

  Widget _zipList({required bool editable}) {
    final entries = editable ? _entries : ((_spec['entries'] as List?) ?? const []).whereType<Map>().toList();

    return ListView.separated(
      padding: const EdgeInsets.all(10),
      itemCount: entries.length + 1,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (_, i) {
        if (i == 0) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(6, 4, 6, 10),
            child: Text(
              '${entries.length} file${entries.length == 1 ? '' : 's'} inside. Tap a file to ${editable ? 'edit' : 'view'} it.',
              style: const TextStyle(fontSize: 12.5),
            ),
          );
        }
        final e = entries[i - 1];
        final path = (e['path'] ?? '').toString();
        final content = (e['content'] ?? '').toString();
        return ListTile(
          dense: true,
          leading: const Icon(Icons.insert_drive_file_outlined),
          title: Text(path, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text('${content.length} characters'),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () async {
            final result = await Navigator.of(context).push<String>(
              MaterialPageRoute(
                builder: (_) => _ZipEntryPage(path: path, content: content, editable: editable),
              ),
            );
            if (editable && result != null && mounted) {
              setState(() => _entries[i - 1]['content'] = result);
            }
          },
        );
      },
    );
  }
}

// ---------- document ----------

class _DocView extends StatelessWidget {
  final List<Map> blocks;
  final bool dark;
  final bool isPdf;

  const _DocView({required this.blocks, required this.dark, required this.isPdf});

  @override
  Widget build(BuildContext context) {
    final paper = dark ? const Color(0xFF1A1F2B) : Colors.white;
    final ink = dark ? const Color(0xFFE8EBF3) : const Color(0xFF1F2430);

    final children = <Widget>[];

    for (final b in blocks) {
      final t = (b['text'] ?? '').toString();
      switch (b['t']) {
        case 'h1':
          children.add(Padding(
            padding: const EdgeInsets.only(top: 10, bottom: 8),
            child: SelectableText(t, style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: ink, height: 1.25)),
          ));
          break;
        case 'h2':
          children.add(Padding(
            padding: const EdgeInsets.only(top: 10, bottom: 6),
            child: SelectableText(t, style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: ink, height: 1.3)),
          ));
          break;
        case 'h3':
          children.add(Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 4),
            child: SelectableText(t, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: ink)),
          ));
          break;
        case 'quote':
          children.add(Container(
            margin: const EdgeInsets.symmetric(vertical: 6),
            padding: const EdgeInsets.only(left: 12),
            decoration: const BoxDecoration(border: Border(left: BorderSide(color: Color(0xFF6C8CFF), width: 3))),
            child: SelectableText(t, style: TextStyle(fontSize: 14.5, fontStyle: FontStyle.italic, color: ink.withAlpha(200), height: 1.5)),
          ));
          break;
        case 'ul':
        case 'ol':
          var n = 1;
          for (final item in (b['items'] as List? ?? const [])) {
            final mark = b['t'] == 'ul' ? '\u2022' : '${n++}.';
            children.add(Padding(
              padding: const EdgeInsets.only(left: 6, bottom: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: 24, child: Text(mark, style: TextStyle(fontSize: 14.5, color: ink))),
                  Expanded(child: SelectableText(item.toString(), style: TextStyle(fontSize: 14.5, color: ink, height: 1.5))),
                ],
              ),
            ));
          }
          children.add(const SizedBox(height: 6));
          break;
        case 'table':
          final rows = (b['rows'] as List? ?? const []).map((r) => (r as List).map((c) => c.toString()).toList()).toList();
          if (rows.isEmpty) break;
          var cols = 1;
          for (final r in rows) {
            if (r.length > cols) cols = r.length;
          }
          children.add(Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Table(
                defaultColumnWidth: const IntrinsicColumnWidth(),
                border: TableBorder.all(color: ink.withAlpha(70), width: 0.6),
                children: [
                  for (var ri = 0; ri < rows.length; ri++)
                    TableRow(
                      decoration: BoxDecoration(color: ri == 0 ? const Color(0x226C8CFF) : null),
                      children: [
                        for (var c = 0; c < cols; c++)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                            child: Text(
                              c < rows[ri].length ? rows[ri][c] : '',
                              style: TextStyle(fontSize: 13, color: ink, fontWeight: ri == 0 ? FontWeight.w700 : FontWeight.w400),
                            ),
                          ),
                      ],
                    ),
                ],
              ),
            ),
          ));
          break;
        default:
          children.add(Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: SelectableText(t, style: TextStyle(fontSize: 14.5, color: ink, height: 1.55)),
          ));
      }
    }

    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        if (isPdf)
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Text(
              'PDF content preview. The downloaded file is a real PDF.',
              style: TextStyle(fontSize: 11.5, color: Color(0xFF8B93A7)),
            ),
          ),
        Container(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
          decoration: BoxDecoration(
            color: paper,
            borderRadius: BorderRadius.circular(10),
            boxShadow: const [BoxShadow(color: Color(0x22000000), blurRadius: 8, offset: Offset(0, 2))],
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
        ),
      ],
    );
  }
}

// ---------- spreadsheet ----------

class _SheetView extends StatefulWidget {
  final List<Map> sheets;
  final bool dark;
  const _SheetView({required this.sheets, required this.dark});

  @override
  State<_SheetView> createState() => _SheetViewState();
}

class _SheetViewState extends State<_SheetView> {
  int _i = 0;

  @override
  Widget build(BuildContext context) {
    if (widget.sheets.isEmpty) return const Center(child: Text('Empty sheet'));
    final idx = _i.clamp(0, widget.sheets.length - 1);
    final sheet = widget.sheets[idx];
    final rows = (sheet['rows'] as List? ?? const []).map((r) => (r as List).map((c) => c.toString()).toList()).toList();

    var cols = 1;
    for (final r in rows) {
      if (r.length > cols) cols = r.length;
    }

    const colW = 130.0;
    final ink = widget.dark ? const Color(0xFFE8EBF3) : const Color(0xFF1F2430);
    final line = ink.withAlpha(50);

    return Column(
      children: [
        if (widget.sheets.length > 1)
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              children: [
                for (var k = 0; k < widget.sheets.length; k++)
                  Padding(
                    padding: const EdgeInsets.all(4),
                    child: ChoiceChip(
                      label: Text(widget.sheets[k]['name'].toString()),
                      selected: idx == k,
                      onSelected: (_) => setState(() => _i = k),
                    ),
                  ),
              ],
            ),
          ),
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: (cols * colW) + 44,
              child: ListView.builder(
                itemCount: rows.length,
                itemBuilder: (_, r) {
                  final head = r == 0;
                  return Container(
                    decoration: BoxDecoration(
                      color: head ? const Color(0x226C8CFF) : null,
                      border: Border(bottom: BorderSide(color: line, width: 0.6)),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 44,
                          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                          alignment: Alignment.center,
                          child: Text('${r + 1}', style: TextStyle(fontSize: 11, color: ink.withAlpha(120))),
                        ),
                        for (var c = 0; c < cols; c++)
                          Container(
                            width: colW,
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                            decoration: BoxDecoration(border: Border(left: BorderSide(color: line, width: 0.6))),
                            child: Text(
                              c < rows[r].length ? rows[r][c] : '',
                              style: TextStyle(fontSize: 13, color: ink, fontWeight: head ? FontWeight.w700 : FontWeight.w400),
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// ---------- slides ----------

class _SlidesView extends StatelessWidget {
  final List<Map> slides;
  final bool dark;
  const _SlidesView({required this.slides, required this.dark});

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: slides.length,
      itemBuilder: (_, i) {
        final s = slides[i];
        final title = (s['title'] ?? '').toString();
        final bullets = (s['bullets'] as List? ?? const []).map((e) => e.toString()).toList();
        final notes = (s['notes'] ?? '').toString();
        final onlyTitle = bullets.isEmpty;

        return Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Slide ${i + 1} of ${slides.length}', style: const TextStyle(fontSize: 11.5, color: Color(0xFF8B93A7))),
              const SizedBox(height: 4),
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: FittedBox(
                    fit: BoxFit.contain,
                    child: Container(
                      width: 640,
                      height: 360,
                      color: Colors.white,
                      child: Stack(
                        children: [
                          Container(height: 12, color: const Color(0xFF3B8CFF)),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(32, 28, 32, 20),
                            child: onlyTitle
                                ? Center(
                                    child: Text(title,
                                        textAlign: TextAlign.center,
                                        style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w800, color: Color(0xFF1F2A44))),
                                  )
                                : Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: Color(0xFF1F2A44))),
                                      const SizedBox(height: 14),
                                      Expanded(
                                        child: ClipRect(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              for (final b in bullets)
                                                Padding(
                                                  padding: const EdgeInsets.only(bottom: 7),
                                                  child: Row(
                                                    crossAxisAlignment: CrossAxisAlignment.start,
                                                    children: [
                                                      const Text('\u2022  ', style: TextStyle(fontSize: 17, color: Color(0xFF2B2F3A))),
                                                      Expanded(child: Text(b, style: const TextStyle(fontSize: 17, color: Color(0xFF2B2F3A), height: 1.25))),
                                                    ],
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if (notes.trim().isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text('Notes: $notes', style: const TextStyle(fontSize: 12, color: Color(0xFF8B93A7))),
                ),
            ],
          ),
        );
      },
    );
  }
}

// ---------- one file inside a ZIP ----------

class _ZipEntryPage extends StatefulWidget {
  final String path;
  final String content;
  final bool editable;
  const _ZipEntryPage({required this.path, required this.content, required this.editable});

  @override
  State<_ZipEntryPage> createState() => _ZipEntryPageState();
}

class _ZipEntryPageState extends State<_ZipEntryPage> {
  late final TextEditingController _c = TextEditingController(text: widget.content);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ext = extOf(widget.path);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.path, style: const TextStyle(fontSize: 15), overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: 'Copy',
            icon: const Icon(Icons.content_copy_rounded, size: 20),
            onPressed: () => Clipboard.setData(ClipboardData(text: _c.text)),
          ),
          if (widget.editable)
            TextButton(onPressed: () => Navigator.pop(context, _c.text), child: const Text('Done')),
        ],
      ),
      body: widget.editable
          ? Padding(
              padding: const EdgeInsets.all(10),
              child: TextField(
                controller: _c,
                expands: true,
                maxLines: null,
                minLines: null,
                textAlignVertical: TextAlignVertical.top,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                decoration: const InputDecoration(border: OutlineInputBorder(), filled: true),
              ),
            )
          : CodeView(code: widget.content, ext: ext),
    );
  }
}

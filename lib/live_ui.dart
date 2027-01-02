import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:url_launcher/url_launcher.dart';

import 'device_service.dart';
import 'glass_ui.dart';
import 'music_player.dart';

// ======================================================================
//  LIVE TASK PREVIEW
//  A small card in the chat while Zara works on your phone / mail, and a full-screen view
//  (tap the card) that shows what she is doing step by step. Close it with the X.
// ======================================================================

// Tells open live screens that a task changed (the task data is a shared Map inside the message).
class LiveBus extends ChangeNotifier {
  static final LiveBus instance = LiveBus._();
  LiveBus._();
  void ping() => notifyListeners();
}

IconData _iconFor(String kind) {
  switch (kind) {
    case 'email':
      return Icons.mail_outline_rounded;
    case 'photos':
      return Icons.photo_library_outlined;
    case 'contacts':
      return Icons.contacts_outlined;
    case 'calendar':
      return Icons.event_rounded;
    case 'tasks':
      return Icons.checklist_rounded;
    case 'drive':
      return Icons.folder_open_rounded;
    case 'youtube':
      return Icons.smart_display_outlined;
    case 'telegram':
      return Icons.send_rounded;
    default:
      return Icons.bolt_rounded;
  }
}

List<String> _steps(Map<String, dynamic> live) =>
    (live['steps'] is List) ? (live['steps'] as List).map((e) => e.toString()).toList() : <String>[];

String _status(Map<String, dynamic> live) => (live['status'] ?? 'done').toString();

// ---------------------------------------------------------------- the small card in the chat
class LiveCard extends StatelessWidget {
  final Map<String, dynamic> live;
  const LiveCard({super.key, required this.live});

  @override
  Widget build(BuildContext context) {
    final fg = fgOf(context);
    final d = isDark(context);
    final steps = _steps(live);
    final st = _status(live);
    final running = st == 'running';
    final waiting = st == 'waiting';
    final bad = st == 'error';

    final last = steps.isEmpty ? (running ? 'Starting...' : 'Done') : steps.last;

    return Pop(
      onTap: () => Navigator.of(context).push(
        PageRouteBuilder(
          opaque: true,
          transitionDuration: const Duration(milliseconds: 220),
          pageBuilder: (_, __, ___) => LiveScreen(live: live),
          transitionsBuilder: (_, a, __, child) => FadeTransition(
            opacity: a,
            child: SlideTransition(
              position: Tween(begin: const Offset(0, 0.04), end: Offset.zero).animate(a),
              child: child,
            ),
          ),
        ),
      ),
      child: Container(
        margin: const EdgeInsets.only(top: 2, bottom: 6),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(
          color: Zt.surface(d),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Zt.line(d)),
        ),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(color: Zt.raised(d), borderRadius: BorderRadius.circular(12)),
              child: Icon(_iconFor((live['kind'] ?? '').toString()), size: 20, color: fg),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    (live['title'] ?? 'Task').toString(),
                    style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: fg),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    last,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, color: fg.withAlpha(210)),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (running)
              const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
            else
              Icon(
                bad
                    ? Icons.error_outline_rounded
                    : waiting
                        ? Icons.hourglass_bottom_rounded
                        : Icons.check_circle_rounded,
                size: 20,
                color: bad
                    ? const Color(0xFFE5484D)
                    : waiting
                        ? const Color(0xFFF5A524)
                        : const Color(0xFF2BB673),
              ),
            const SizedBox(width: 4),
            Icon(Icons.open_in_full_rounded, size: 16, color: fg.withAlpha(180)),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- full screen view
class LiveScreen extends StatefulWidget {
  final Map<String, dynamic> live;
  const LiveScreen({super.key, required this.live});

  @override
  State<LiveScreen> createState() => _LiveScreenState();
}

class _LiveScreenState extends State<LiveScreen> {
  int _shown = 0; // how many steps are revealed (replays when opened after the task finished)
  Timer? _t;

  @override
  void initState() {
    super.initState();
    final n = _steps(widget.live).length;
    _shown = _status(widget.live) == 'running' ? n : 0;
    _t = Timer.periodic(const Duration(milliseconds: 520), (_) {
      final total = _steps(widget.live).length;
      if (_shown < total && mounted) setState(() => _shown++);
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  Widget _stepRow(String text, bool active, Color fg) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 22,
            height: 22,
            child: active
                ? const Padding(padding: EdgeInsets.all(3), child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.check_circle_rounded, size: 20, color: Color(0xFF2BB673)),
          ),
          const SizedBox(width: 12),
          Expanded(child: Text(text, style: TextStyle(fontSize: 14.5, height: 1.3, color: fg))),
        ],
      ),
    );
  }

  Widget _label(String t, Color fg) => Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 6),
        child: Text(t, style: TextStyle(fontSize: 12, letterSpacing: 0.6, color: fg.withAlpha(200), fontWeight: FontWeight.w700)),
      );

  Widget _emailView(Map<String, dynamic> l, Color fg, bool d) {
    final to = (l['to'] ?? '').toString();
    final subject = (l['subject'] ?? '').toString();
    final body = (l['body'] ?? '').toString();
    final from = (l['from'] ?? '').toString();
    final readSubject = (l['readSubject'] ?? '').toString();

    Widget row(String k, String v) => Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 64, child: Text(k, style: TextStyle(fontSize: 13, color: fg.withAlpha(200)))),
              Expanded(child: Text(v, style: TextStyle(fontSize: 14, color: fg, fontWeight: FontWeight.w600))),
            ],
          ),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (from.isNotEmpty || readSubject.isNotEmpty) ...[
          _label('READING', fg),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Zt.surface(d),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Zt.line(d)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [row('From', from), row('Subject', readSubject)],
            ),
          ),
        ],
        if (to.isNotEmpty || body.isNotEmpty) ...[
          _label('EMAIL', fg),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Zt.surface(d),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Zt.line(d)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                row('To', to),
                if ((l['cc'] ?? '').toString().isNotEmpty) row('Cc', l['cc'].toString()),
                row('Subject', subject),
                Divider(color: Zt.line(d)),
                _Typewriter(text: body, style: TextStyle(fontSize: 14.5, height: 1.4, color: fg)),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _deleteShown(Map<String, dynamic> l) async {
    final ids = (l['ids'] is List) ? (l['ids'] as List).map((e) => e.toString()).toList() : <String>[];
    if (ids.isEmpty) return;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this photo?'),
        content: const Text('Android will ask you to confirm once more.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFE5484D)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;

    final n = await DeviceService.deletePhotosByIds(ids);
    if (!mounted) return;
    if (n > 0) {
      (l['steps'] as List).add('Photo deleted from your gallery');
      l['paths'] = <String>[];
      l['ids'] = <String>[];
      LiveBus.instance.ping();
      setState(() => _shown = (l['steps'] as List).length);
    }
  }

  Widget _photosView(Map<String, dynamic> l, Color fg) {
    final paths = (l['paths'] is List) ? (l['paths'] as List).map((e) => e.toString()).toList() : <String>[];
    if (paths.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _label('PHOTOS', fg),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final p in paths)
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: Image.file(
                  File(p),
                  width: paths.length == 1 ? double.infinity : 150,
                  height: paths.length == 1 ? 340 : 150,
                  fit: BoxFit.cover,
                  cacheWidth: 700,
                  errorBuilder: (_, __, ___) => Container(
                    width: 150,
                    height: 150,
                    color: fg.withAlpha(20),
                    child: const Icon(Icons.broken_image_outlined),
                  ),
                ),
              ),
          ],
        ),
        if ((l['ids'] is List) && (l['ids'] as List).isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFFE5484D),
                side: const BorderSide(color: Color(0xFFE5484D)),
              ),
              onPressed: () => _deleteShown(l),
              icon: const Icon(Icons.delete_outline_rounded),
              label: const Text('Delete this photo'),
            ),
          ),
      ],
    );
  }

  // Events, tasks, files, videos: a list of {title, sub, url}.
  Widget _detailsView(Map<String, dynamic> l, Color fg, bool d) {
    final rows = (l['details'] as List).whereType<Map>().toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _label('DETAILS', fg),
        for (final r in rows)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Zt.surface(d),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Zt.line(d)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text((r['title'] ?? '').toString(), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: fg)),
                      if ((r['sub'] ?? '').toString().isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: Text(r['sub'].toString(), style: TextStyle(fontSize: 13, color: fg.withAlpha(220))),
                        ),
                    ],
                  ),
                ),
                if (youtubeIdFromUrl((r['url'] ?? '').toString()) != null)
                  IconButton(
                    tooltip: 'Play in Zara',
                    icon: const Icon(Icons.play_circle_fill_rounded, size: 28),
                    onPressed: () {
                      final vids = <Map<String, String>>[];
                      var start = 0;
                      for (final x in rows) {
                        final id = youtubeIdFromUrl((x['url'] ?? '').toString());
                        if (id == null) continue;
                        if (identical(x, r)) start = vids.length;
                        vids.add({'id': id, 'title': (x['title'] ?? '').toString()});
                      }
                      MusicController.instance.playList(vids, start);
                      Navigator.of(context).maybePop();
                    },
                  ),
                if ((r['url'] ?? '').toString().startsWith('http'))
                  IconButton(
                    tooltip: 'Open',
                    icon: const Icon(Icons.open_in_new_rounded, size: 20),
                    onPressed: () async {
                      try {
                        await launchUrl(Uri.parse(r['url'].toString()), mode: LaunchMode.externalApplication);
                      } catch (_) {}
                    },
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _contactsView(Map<String, dynamic> l, Color fg, bool d) {
    final items = (l['items'] is List) ? (l['items'] as List).whereType<Map>().toList() : <Map>[];
    if (items.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _label('CONTACTS', fg),
        for (final c in items)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Zt.surface(d),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Zt.line(d)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  (c['n'] != null ? '${c['n']}. ' : '') + (c['name'] ?? '').toString(),
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: fg),
                ),
                const SizedBox(height: 6),
                for (final ph in (c['phones'] is List ? c['phones'] as List : const []))
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Row(
                      children: [
                        Expanded(child: Text(ph.toString(), style: TextStyle(fontSize: 14.5, color: fg))),
                        TextButton.icon(
                          onPressed: () => DeviceService.dial(ph.toString()),
                          icon: const Icon(Icons.call_rounded, size: 18),
                          label: const Text('Call'),
                        ),
                      ],
                    ),
                  ),
                for (final em in (c['emails'] is List ? c['emails'] as List : const []))
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(em.toString(), style: TextStyle(fontSize: 13.5, color: fg.withAlpha(220))),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final fg = fgOf(context);
    final d = isDark(context);

    return Scaffold(
      backgroundColor: Zt.bg(d),
      body: SafeArea(
        child: AnimatedBuilder(
          animation: LiveBus.instance,
          builder: (context, _) {
            final l = widget.live;
            final steps = _steps(l);
            final st = _status(l);
            final running = st == 'running';
            final shown = _shown.clamp(0, steps.length);
            final stillReplaying = shown < steps.length;
            final kind = (l['kind'] ?? '').toString();

            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(6, 4, 14, 0),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: 'Close',
                        icon: Icon(Icons.close_rounded, color: fg),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                      Expanded(
                        child: Text(
                          (l['title'] ?? 'Task').toString(),
                          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: fg),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(color: Zt.raised(d), borderRadius: BorderRadius.circular(12)),
                        child: Text(
                          running || stillReplaying ? 'LIVE' : (st == 'error' ? 'FAILED' : (st == 'waiting' ? 'WAITING' : 'DONE')),
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.8,
                            color: running || stillReplaying
                                ? const Color(0xFFE5484D)
                                : (st == 'error'
                                    ? const Color(0xFFE5484D)
                                    : (st == 'waiting' ? const Color(0xFFF5A524) : const Color(0xFF2BB673))),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
                    children: [
                      _label('WHAT ZARA IS DOING', fg),
                      for (var i = 0; i < shown; i++)
                        _stepRow(
                          steps[i],
                          i == shown - 1 && (running || stillReplaying),
                          fg,
                        ),
                      if (steps.isEmpty && running) _stepRow('Starting...', true, fg),
                      if (kind == 'email') _emailView(l, fg, d),
                      if (kind == 'photos') _photosView(l, fg),
                      if (kind == 'contacts') _contactsView(l, fg, d),
                      if (l['details'] is List && (l['details'] as List).isNotEmpty) _detailsView(l, fg, d),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

// Text that appears letter by letter (like Zara is typing it).
class _Typewriter extends StatefulWidget {
  final String text;
  final TextStyle style;
  const _Typewriter({required this.text, required this.style});

  @override
  State<_Typewriter> createState() => _TypewriterState();
}

class _TypewriterState extends State<_Typewriter> {
  int _n = 0;
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(milliseconds: 28), (_) {
      if (_n < widget.text.length && mounted) setState(() => _n = (_n + 3).clamp(0, widget.text.length));
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final n = _n.clamp(0, widget.text.length);
    return Text(widget.text.substring(0, n), style: widget.style);
  }
}

// ---------------------------------------------------------------- photo finder (find / delete)
// mode 'find'  : scans, then shows one candidate at a time: "Is this the photo?"  -> returns [chosen]
// mode 'delete': shows the candidates, you tick the ones to delete                 -> returns the ticked
class PhotoFinderScreen extends StatefulWidget {
  final List<AssetEntity> candidates;
  final String mode;
  final String heading;
  const PhotoFinderScreen({super.key, required this.candidates, this.mode = 'find', this.heading = ''});

  @override
  State<PhotoFinderScreen> createState() => _PhotoFinderScreenState();
}

class _PhotoFinderScreenState extends State<PhotoFinderScreen> {
  bool _scanning = true;
  int _scanAt = 0;
  int _cur = 0;
  Timer? _t;
  final Set<int> _picked = {};

  @override
  void initState() {
    super.initState();
    if (widget.mode == 'delete') {
      _picked.addAll(List.generate(widget.candidates.length, (i) => i));
    }
    final n = widget.candidates.length.clamp(1, 12);
    _t = Timer.periodic(const Duration(milliseconds: 170), (tm) {
      if (!mounted) return;
      if (_scanAt >= n * 2 - 1) {
        tm.cancel();
        setState(() => _scanning = false);
      } else {
        setState(() => _scanAt++);
      }
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  Widget _scanStrip(Color fg) {
    final list = widget.candidates.take(12).toList();
    return SizedBox(
      height: 96,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: list.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          final on = (_scanAt % list.length) == i;
          return AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            width: 96,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: on ? fg : Colors.transparent, width: 2.5),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(11),
              child: Opacity(opacity: on ? 1 : 0.55, child: _Thumb(asset: list[i], size: 200)),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final fg = fgOf(context);
    final d = isDark(context);
    final del = widget.mode == 'delete';
    final list = widget.candidates;

    return Scaffold(
      backgroundColor: Zt.bg(d),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 4, 14, 0),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Close',
                    icon: Icon(Icons.close_rounded, color: fg),
                    onPressed: () => Navigator.of(context).pop(null),
                  ),
                  Expanded(
                    child: Text(
                      del ? 'Delete photos' : 'Find photo',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: fg),
                    ),
                  ),
                ],
              ),
            ),
            if (_scanning) ...[
              const Spacer(),
              _scanStrip(fg),
              const SizedBox(height: 22),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                  const SizedBox(width: 10),
                  Text('Looking through your gallery...', style: TextStyle(color: fg.withAlpha(190), fontSize: 15)),
                ],
              ),
              const Spacer(),
            ] else if (del) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 6, 18, 8),
                child: Text(
                  widget.heading.isEmpty ? 'Tap a photo to keep it. Selected photos will be deleted.' : widget.heading,
                  style: TextStyle(color: fg.withAlpha(190), fontSize: 14.5),
                ),
              ),
              Expanded(
                child: GridView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    crossAxisSpacing: 8,
                    mainAxisSpacing: 8,
                  ),
                  itemCount: list.length,
                  itemBuilder: (_, i) {
                    final on = _picked.contains(i);
                    return GestureDetector(
                      onTap: () => setState(() => on ? _picked.remove(i) : _picked.add(i)),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          ClipRRect(borderRadius: BorderRadius.circular(14), child: _Thumb(asset: list[i], size: 500)),
                          if (on)
                            Container(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(14),
                                color: const Color(0xFFE5484D).withAlpha(70),
                                border: Border.all(color: const Color(0xFFE5484D), width: 3),
                              ),
                              child: const Align(
                                alignment: Alignment.topRight,
                                child: Padding(
                                  padding: EdgeInsets.all(8),
                                  child: Icon(Icons.delete_rounded, color: Colors.white),
                                ),
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(onPressed: () => Navigator.pop(context, null), child: const Text('Cancel')),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton(
                        style: FilledButton.styleFrom(backgroundColor: const Color(0xFFE5484D)),
                        onPressed: _picked.isEmpty
                            ? null
                            : () => Navigator.pop(context, [for (final i in (_picked.toList()..sort())) list[i]]),
                        child: Text('Delete ${_picked.length}'),
                      ),
                    ),
                  ],
                ),
              ),
            ] else ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 10),
                child: Text(
                  'Is this the photo you are looking for?',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: fg),
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: _Thumb(asset: list[_cur], size: 1000, fit: BoxFit.contain),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
                child: Text(
                  '${_cur + 1} of ${list.length}  ·  ${list[_cur].createDateTime.toString().substring(0, 16)}',
                  style: TextStyle(fontSize: 12.5, color: fg.withAlpha(200)),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () {
                          if (_cur + 1 < list.length) {
                            setState(() => _cur++);
                          } else {
                            Navigator.pop(context, null);
                          }
                        },
                        child: Text(_cur + 1 < list.length ? 'No, next' : 'No more'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton(
                        onPressed: () => Navigator.pop(context, [list[_cur]]),
                        child: const Text('Yes, this one'),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// A photo thumbnail loaded from the gallery.
class _Thumb extends StatefulWidget {
  final AssetEntity asset;
  final int size;
  final BoxFit fit;
  const _Thumb({required this.asset, required this.size, this.fit = BoxFit.cover});

  @override
  State<_Thumb> createState() => _ThumbState();
}

class _ThumbState extends State<_Thumb> {
  late final Future<Uint8List?> _f;

  @override
  void initState() {
    super.initState();
    _f = widget.asset.thumbnailDataWithSize(ThumbnailSize.square(widget.size));
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List?>(
      future: _f,
      builder: (_, snap) {
        final b = snap.data;
        if (b == null) {
          return Container(color: fgOf(context).withAlpha(16));
        }
        return Image.memory(b, fit: widget.fit, gaplessPlayback: true);
      },
    );
  }
}

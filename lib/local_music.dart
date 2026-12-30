import 'dart:async';

import 'package:flutter/material.dart';

import 'glass_ui.dart';
import 'music_player.dart';
import 'zara_player.dart';

// Songs that are already on the phone: a searchable list and a small control bar.
class LocalMusic {
  static final RegExp _where = RegExp(
    r'\b(phone|fon|mobile|local|offline|download(ed)?|my)\b|फ़ोन|फोन|मोबाइल|डाउनलोड|मेरे गान',
    caseSensitive: false,
  );
  static final RegExp _song = RegExp(r'\b(gaan\w*|gan[ae]\w*|songs?|music|audio)\b|गान|संगीत|गीत', caseSensitive: false);
  static final RegExp _verb = RegExp(
    r'\b(chala\w*|baja\w*|play|suna\w*|dikha\w*|show|list|open)\b|चला|बजा|सुना|दिखा|खोल|लिस्ट',
    caseSensitive: false,
  );

  static bool looks(String t) =>
      t.length < 90 && !t.toLowerCase().contains('youtube') && !t.contains('यूट्यूब') && _where.hasMatch(t) && _song.hasMatch(t) && _verb.hasMatch(t);

  static Future<void> open(BuildContext context) async {
    final songs = await ZPlayer.instance.songs();
    if (!context.mounted) return;
    if (songs == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('गाने देखने की अनुमति नहीं मिली। Settings → Apps → Zara → Permissions → Music and audio चालू करें।')));
      return;
    }
    if (songs.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('फ़ोन में कोई गाना नहीं मिला।')));
      return;
    }
    var query = '';
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) {
          final q = query.toLowerCase();
          final shown = [
            for (final s in songs)
              if ('${s['title']} ${s['artist']}'.toLowerCase().contains(q)) s
          ];
          void play(List<Map<String, String>> list, int i) {
            MusicController.instance.stop(); // never two songs at once
            ZPlayer.instance.load(list, index: i, kind: 'music');
            Navigator.pop(ctx);
          }

          return SafeArea(
            child: Padding(
              padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
              child: SizedBox(
                height: MediaQuery.of(ctx).size.height * 0.7,
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: TextField(
                              decoration: InputDecoration(hintText: 'Search ${songs.length} songs'),
                              onChanged: (v) => set(() => query = v),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Shuffle',
                            icon: const Icon(Icons.shuffle_rounded),
                            onPressed: shown.isEmpty ? null : () => play([...shown]..shuffle(), 0),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: ListView.builder(
                        itemCount: shown.length,
                        itemBuilder: (_, i) => ListTile(
                          leading: const Icon(Icons.music_note_rounded),
                          title: Text(shown[i]['title'] ?? '', maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text(shown[i]['artist'] ?? '', maxLines: 1, overflow: TextOverflow.ellipsis),
                          onTap: () => play(shown, i),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class LocalMusicBar extends StatefulWidget {
  const LocalMusicBar({super.key});

  @override
  State<LocalMusicBar> createState() => _LocalMusicBarState();
}

class _LocalMusicBarState extends State<LocalMusicBar> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    ZPlayer.instance.refresh();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      final s = ZPlayer.instance.state.value;
      if (s.active && s.kind == 'music') ZPlayer.instance.refresh();
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<PlayerState2>(
        valueListenable: ZPlayer.instance.state,
        builder: (context, s, _) {
          if (!s.active || s.kind != 'music') return const SizedBox.shrink();
          final d = isDark(context);
          final total = s.dur > 0 ? s.dur.toDouble() : 1.0;
          return Container(
            margin: const EdgeInsets.fromLTRB(12, 4, 12, 6),
            padding: const EdgeInsets.fromLTRB(12, 8, 6, 2),
            decoration: BoxDecoration(
              color: Zt.surface(d),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: Zt.line(d)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                    ),
                    IconButton(tooltip: 'Previous', icon: const Icon(Icons.skip_previous_rounded), onPressed: () => ZPlayer.instance.control('prev')),
                    IconButton(
                      tooltip: s.playing ? 'Pause' : 'Play',
                      icon: Icon(s.playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
                      onPressed: () => ZPlayer.instance.control('toggle'),
                    ),
                    IconButton(tooltip: 'Next', icon: const Icon(Icons.skip_next_rounded), onPressed: () => ZPlayer.instance.control('next')),
                    IconButton(tooltip: 'Close', icon: const Icon(Icons.close_rounded), onPressed: () => ZPlayer.instance.stop()),
                  ],
                ),
                Slider(
                  value: s.pos.toDouble().clamp(0.0, total).toDouble(),
                  max: total,
                  onChanged: (v) => ZPlayer.instance.control('seek', v.round()),
                ),
              ],
            ),
          );
        },
      );
}

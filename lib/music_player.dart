import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';

import 'extra_service.dart';
import 'glass_ui.dart';
import 'media_control.dart';

// ======================================================================
//  IN-APP YOUTUBE PLAYER
//  A compact player card in the chat (thumbnail, live timeline, play/pause, previous/next),
//  keeps the screen on while something plays, and a touch lock (tap the lock icon 3 times to
//  unlock). It uses YouTube's official embedded player, which stops when the app is in the
//  background or the screen is off. Ads cannot be skipped from outside the player, so the
//  "show video" button reveals the player where the ad's own Skip button can be tapped.
// ======================================================================

String? youtubeIdFromUrl(String url) {
  final u = Uri.tryParse(url);
  if (u == null) return null;
  final host = u.host.toLowerCase();
  if (host.contains('youtu.be')) {
    return u.pathSegments.isNotEmpty ? u.pathSegments.first : null;
  }
  if (host.contains('youtube.com')) {
    final v = u.queryParameters['v'];
    if (v != null && v.length >= 6) return v;
    if (u.pathSegments.length >= 2 && (u.pathSegments.first == 'shorts' || u.pathSegments.first == 'embed')) {
      return u.pathSegments[1];
    }
  }
  return null;
}

class MusicController extends ChangeNotifier {
  static final MusicController instance = MusicController._();
  MusicController._();

  YoutubePlayerController? _yt;
  YoutubePlayerController? get yt => _yt;

  List<Map<String, String>> queue = [];
  int index = -1;
  bool playing = false;
  bool showVideo = false;
  bool locked = false;
  Duration pos = Duration.zero;
  Duration dur = Duration.zero;
  String liveTitle = '';
  String errorText = '';
  String note = ''; // short status such as 'Waiting - an ad may be playing'
  Timer? _watch;
  Duration _lastPos = Duration.zero;
  int _stall = 0;
  bool _adHint = false;

  bool get active => index >= 0 && index < queue.length;
  Map<String, String> get current => active ? queue[index] : const {};

  void _setup(YoutubePlayerController c) {
    c.listen((v) {
      final st = v.playerState;
      final nowPlaying = st == PlayerState.playing || st == PlayerState.buffering;
      var changed = false;
      if (nowPlaying != playing) {
        playing = nowPlaying;
        changed = true;
      }
      final bad = v.error != YoutubeError.none ? 'This video cannot be played inside Zara.' : '';
      if (bad != errorText) {
        errorText = bad;
        changed = true;
        // this song cannot play inside Zara: open exactly this song in the YouTube app (no other song)
        if (bad.isNotEmpty && index >= 0 && index < queue.length) {
          final id = current['id'] ?? '';
          if (id.isNotEmpty) {
            MediaControl.markExternal();
            launchUrl(Uri.parse('https://www.youtube.com/watch?v=$id'), mode: LaunchMode.externalApplication);
            note = 'Opened in YouTube (this song cannot be played inside Zara).';
          }
        }
      }
      final d = v.metaData.duration;
      if (d != dur) {
        dur = d;
        changed = true;
      }
      final t = v.metaData.title;
      if (t.isNotEmpty && t != liveTitle) {
        liveTitle = t;
        changed = true;
      }
      if (st == PlayerState.ended) {
        next(auto: true);
        return;
      }
      if (changed) {
        _awake();
        notifyListeners();
      }
    });
    c.videoStateStream.listen((s) {
      pos = s.position;
      notifyListeners();
    });
  }

  void _startWatch() {
    _watch ??= Timer.periodic(const Duration(seconds: 1), (_) {
      if (!active || errorText.isNotEmpty) return;
      if (playing && pos == _lastPos) {
        _stall++;
      } else {
        _stall = 0;
      }
      _lastPos = pos;
      final hint = playing && _stall >= 4;
      if (hint != _adHint) {
        _adHint = hint;
        note = hint
            ? 'Waiting... an ad may be playing. Tap Skip on the video below.'
            : (pos.inSeconds > 0 ? 'Ad finished or skipped.' : '');
        notifyListeners();
        if (!hint && note.isNotEmpty) {
          Timer(const Duration(seconds: 4), () {
            if (!_adHint && note == 'Ad finished or skipped.') {
              note = '';
              notifyListeners();
            }
          });
        }
      }
    });
  }

  void _awake() {
    try {
      WakelockPlus.toggle(enable: playing);
    } catch (_) {}
  }

  // items: [{id, title}]
  void playList(List<Map<String, String>> items, int start) {
    final list = items.where((e) => (e['id'] ?? '').isNotEmpty).toList();
    if (list.isEmpty) return;
    queue = list;
    index = start.clamp(0, list.length - 1);
    pos = Duration.zero;
    dur = Duration.zero;
    liveTitle = '';
    errorText = '';
    _load();
    notifyListeners();
  }

  void _load() {
    final id = queue[index]['id']!;
    if (_yt == null) {
      final c = YoutubePlayerController.fromVideoId(
        videoId: id,
        autoPlay: true,
        params: const YoutubePlayerParams(
          showControls: false,
          showFullscreenButton: false,
          enableCaption: false,
          strictRelatedVideos: true,
          origin: 'https://com.example.my_agent',
        ),
      );
      _yt = c;
      _setup(c);
    } else {
      _yt!.loadVideoById(videoId: id);
    }
    playing = false;
    note = '';
    _stall = 0;
    _adHint = false;
    _startWatch();
    _awake();
  }

  void toggle() {
    final c = _yt;
    if (c == null || !active) return;
    if (playing) {
      c.pauseVideo();
    } else {
      c.playVideo();
    }
  }

  void next({bool auto = false}) {
    if (!active) return;
    if (index + 1 < queue.length) {
      index++;
      pos = Duration.zero;
      dur = Duration.zero;
      liveTitle = '';
      errorText = '';
      _load();
    } else {
      _more();
    }
    notifyListeners();
  }

  bool _fetching = false;

  // At the end of the list: find more songs like the current one and continue.
  Future<void> _more() async {
    if (_fetching || !active) return;
    _fetching = true;
    note = 'Finding the next song...';
    notifyListeners();
    final title = liveTitle.isNotEmpty ? liveTitle : (current['title'] ?? '');
    final base = title.split(RegExp(r'[|\-(\[]')).first.trim();
    // other uploads of the SAME song (lyric video, official video...) must not count as "next"
    String norm(String t) => t.split(RegExp(r'[|\-(\[]')).first.toLowerCase().replaceAll(RegExp(r'[^a-z0-9\u0900-\u097F]'), '');
    final played = {for (final e in queue) norm(e['title'] ?? ''), norm(title)}..remove('');
    final raw = await ExtraService.ytQueue('$base similar songs', [for (final e in queue) e['id'] ?? '']);
    final items = [
      for (final x in raw)
        if (!played.contains(norm(x['title'] ?? ''))) x
    ];
    _fetching = false;
    if (!active) return;
    if (items.isEmpty) {
      note = 'No more songs found.';
      playing = false;
      _awake();
      notifyListeners();
      return;
    }
    queue.addAll(items);
    next();
  }

  void previous() {
    if (!active) return;
    if (index == 0) {
      _yt?.seekTo(seconds: 0, allowSeekAhead: true);
    } else {
      index--;
      pos = Duration.zero;
      dur = Duration.zero;
      liveTitle = '';
      errorText = '';
      _load();
    }
    notifyListeners();
  }

  void seek(double seconds) {
    _yt?.seekTo(seconds: seconds, allowSeekAhead: true);
    pos = Duration(seconds: seconds.round());
    notifyListeners();
  }

  void stop() {
    try {
      _yt?.pauseVideo();
    } catch (_) {}
    _watch?.cancel();
    _watch = null;
    note = '';
    index = -1;
    playing = false;
    locked = false;
    showVideo = false;
    _awake();
    notifyListeners();
  }

  void toggleVideo() {
    showVideo = !showVideo;
    notifyListeners();
  }

  void setLocked(bool v) {
    locked = v;
    notifyListeners();
  }
}

String _fmt(Duration d) {
  final m = d.inMinutes;
  final s = d.inSeconds % 60;
  return '$m:${s.toString().padLeft(2, '0')}';
}

// The card shown between the chat list and the message box.
class MusicBar extends StatelessWidget {
  const MusicBar({super.key});

  @override
  Widget build(BuildContext context) {
    final m = MusicController.instance;
    return ListenableBuilder(
      listenable: m,
      builder: (context, _) {
        if (!m.active || m.yt == null) return const SizedBox.shrink();
        final d = isDark(context);
        final fg = fgOf(context);
        final id = m.current['id'] ?? '';
        final title = m.liveTitle.isNotEmpty ? m.liveTitle : (m.current['title'] ?? '');
        final total = m.dur.inSeconds > 0 ? m.dur.inSeconds.toDouble() : 1.0;
        final at = m.pos.inSeconds.toDouble().clamp(0.0, total).toDouble();
        return Container(
          margin: const EdgeInsets.fromLTRB(12, 4, 12, 6),
          padding: const EdgeInsets.fromLTRB(10, 10, 6, 6),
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
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: SizedBox(
                      width: 64,
                      height: 48,
                      child: Image.network(
                        'https://i.ytimg.com/vi/$id/hqdefault.jpg',
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => Container(
                          color: Zt.raised(d),
                          child: Icon(Icons.music_note_rounded, color: fg.withAlpha(160)),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: fg),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          m.errorText.isNotEmpty ? m.errorText : (m.note.isNotEmpty ? m.note : (m.playing ? 'Playing' : 'Paused')),
                          style: TextStyle(fontSize: 11.5, color: fg.withAlpha(150)),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Lock touch',
                    icon: const Icon(Icons.lock_outline_rounded, size: 22),
                    onPressed: () => m.setLocked(true),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    icon: const Icon(Icons.close_rounded, size: 22),
                    onPressed: m.stop,
                  ),
                ],
              ),
              Row(
                children: [
                  Text(_fmt(m.pos), style: TextStyle(fontSize: 11, color: fg.withAlpha(150))),
                  Expanded(
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 3,
                        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                        overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
                      ),
                      child: Slider(
                        value: at,
                        min: 0,
                        max: total,
                        onChanged: m.dur.inSeconds > 0 ? (v) => m.seek(v) : null,
                      ),
                    ),
                  ),
                  Text(_fmt(m.dur), style: TextStyle(fontSize: 11, color: fg.withAlpha(150))),
                ],
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    tooltip: 'Previous',
                    iconSize: 30,
                    icon: const Icon(Icons.skip_previous_rounded),
                    onPressed: m.previous,
                  ),
                  IconButton(
                    tooltip: m.playing ? 'Pause' : 'Play',
                    iconSize: 40,
                    icon: Icon(m.playing ? Icons.pause_circle_filled_rounded : Icons.play_circle_fill_rounded),
                    onPressed: m.toggle,
                  ),
                  IconButton(
                    tooltip: 'Next',
                    iconSize: 30,
                    icon: const Icon(Icons.skip_next_rounded),
                    onPressed: m.next,
                  ),
                  IconButton(
                    tooltip: 'Open in YouTube',
                    icon: const Icon(Icons.open_in_new_rounded),
                    onPressed: () async {
                      try {
                        await launchUrl(Uri.parse('https://www.youtube.com/watch?v=$id'), mode: LaunchMode.externalApplication);
                      } catch (_) {}
                    },
                  ),
                ],
              ),
              // YouTube only plays in a player at least 200 px high, so it stays visible. Ads show
              // their own Skip button here.
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: LayoutBuilder(
                  builder: (context, c) => SizedBox(
                    height: 200,
                    child: YoutubePlayer(controller: m.yt!, aspectRatio: c.maxWidth / 200),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

// Full-screen touch lock. Touches are swallowed; tap the lock icon 3 times to unlock.
class TouchLockOverlay extends StatefulWidget {
  const TouchLockOverlay({super.key});

  @override
  State<TouchLockOverlay> createState() => _TouchLockOverlayState();
}

class _TouchLockOverlayState extends State<TouchLockOverlay> {
  int _taps = 0;
  Timer? _reset;

  @override
  void dispose() {
    _reset?.cancel();
    super.dispose();
  }

  void _tap() {
    _taps++;
    _reset?.cancel();
    _reset = Timer(const Duration(milliseconds: 1500), () {
      if (mounted) setState(() => _taps = 0);
    });
    if (_taps >= 3) {
      _taps = 0;
      MusicController.instance.setLocked(false);
      return;
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {},
        onPanUpdate: (_) {},
        child: Container(
          color: Colors.black.withAlpha(170),
          child: SafeArea(
            child: Align(
              alignment: Alignment.topCenter,
              child: Padding(
                padding: const EdgeInsets.only(top: 18),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    GestureDetector(
                      onTap: _tap,
                      child: Container(
                        width: 64,
                        height: 64,
                        decoration: const BoxDecoration(color: Colors.white24, shape: BoxShape.circle),
                        child: const Icon(Icons.lock_rounded, color: Colors.white, size: 30),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      _taps == 0 ? 'Touch locked. Tap the lock 3 times to unlock.' : 'Tap ${3 - _taps} more time(s)',
                      style: const TextStyle(color: Colors.white, fontSize: 13),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

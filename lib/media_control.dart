import 'package:flutter/services.dart';

import 'music_player.dart';

// ======================================================================
//  VOICE / TEXT CONTROL OF MUSIC
//  "pause", "next", "stop" ... control Zara's own player when it is playing, otherwise they are
//  sent as media keys to whatever app is playing (for example YouTube). Android allows this
//  without a special permission. Zara cannot force-close another app, so "close" only stops it.
// ======================================================================

class MediaControl {
  static const _ch = MethodChannel('zara/media');

  // Android key codes
  static const _playPause = 85;
  static const _stop = 86;
  static const _next = 87;
  static const _prev = 88;
  static const _play = 126;
  static const _pause = 127;

  // set when Zara opened YouTube for a song, so later "pause / next" go to YouTube
  static DateTime? _extAt;
  static bool get externalMusicLikely => _extAt != null && DateTime.now().difference(_extAt!).inHours < 3;
  static void markExternal() => _extAt = DateTime.now();

  static String? commandFor(String text) {
    final t = text.toLowerCase().trim();
    if (t.isEmpty || t.split(RegExp(r'\s+')).length > 6) return null;
    bool has(String p) => RegExp(p, caseSensitive: false).hasMatch(t) || RegExp(p).hasMatch(text);
    if (has(r'\b(next|agla|agle|skip)\b|अगला|अगले')) return 'next';
    if (has(r'\b(previous|prev|pichla|pichle|back song)\b|पिछला|पिछले')) return 'previous';
    if (has(r'\b(stop|close|band|bandh|ruk)\b|बंद|रुक|स्टॉप|क्लोज')) return 'stop';
    if (has(r'\b(pause|ruko|roko)\b|पॉज|रोको|रुको')) return 'pause';
    if (has(r'\b(resume|continue|play again|chalu)\b|फिर से चला|चालू')) return 'resume';
    return null;
  }

  static Future<String> run(String cmd) async {
    final m = MusicController.instance;
    if (m.active) {
      switch (cmd) {
        case 'next':
          m.next();
          return 'Next song.';
        case 'previous':
          m.previous();
          return 'Previous song.';
        case 'stop':
          m.stop();
          return 'Stopped.';
        case 'pause':
          if (m.playing) m.toggle();
          return 'Paused.';
        case 'resume':
          if (!m.playing) m.toggle();
          return 'Playing.';
      }
    }
    final code = {
      'next': _next,
      'previous': _prev,
      'stop': _stop,
      'pause': _pause,
      'resume': _play,
    }[cmd];
    if (code == null) return '';
    try {
      await _ch.invokeMethod('key', {'code': code});
      return {
        'next': 'Sent "next" to the music app.',
        'previous': 'Sent "previous" to the music app.',
        'stop': 'Sent "stop" to the music app. (Zara cannot force-close another app.)',
        'pause': 'Sent "pause" to the music app.',
        'resume': 'Sent "play" to the music app.',
      }[cmd]!;
    } catch (_) {
      return 'Could not control the other app on this build.';
    }
  }
}

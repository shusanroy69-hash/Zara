import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

// Talks to Zara's own Android player (ZaraPlayerService). It keeps playing when Zara is in
// the background and shows play / pause / stop in the notification panel.
// Used for "read aloud" and for songs stored on the phone.

class PlayerState2 {
  final bool active;
  final bool playing;
  final String kind; // 'tts' or 'music'
  final int index;
  final String title;
  final int pos; // ms
  final int dur; // ms
  const PlayerState2({
    this.active = false,
    this.playing = false,
    this.kind = '',
    this.index = 0,
    this.title = '',
    this.pos = 0,
    this.dur = 0,
  });

  static PlayerState2 from(Object? m) {
    if (m is! Map) return const PlayerState2();
    int n(String k) => (m[k] as num?)?.toInt() ?? 0;
    return PlayerState2(
      active: m['active'] == true,
      playing: m['playing'] == true,
      kind: (m['kind'] ?? '').toString(),
      index: n('index'),
      title: (m['title'] ?? '').toString(),
      pos: n('pos'),
      dur: n('dur'),
    );
  }
}

class ZPlayer {
  ZPlayer._() {
    _ch.setMethodCallHandler((call) async {
      if (call.method == 'state') {
        state.value = PlayerState2.from(call.arguments);
      } else if (call.method == 'done' || call.method == 'stopped') {
        _events.add('${call.method}:${call.arguments}');
      }
    });
  }
  static final ZPlayer instance = ZPlayer._();

  static const _ch = MethodChannel('zara/player');
  final ValueNotifier<PlayerState2> state = ValueNotifier(const PlayerState2());
  final StreamController<String> _events = StreamController<String>.broadcast();

  // "done:tts", "stopped:tts", "done:music" ...
  Stream<String> get events => _events.stream;

  Future<bool> load(List<Map<String, String>> items, {int index = 0, required String kind, bool more = false}) async {
    try {
      state.value = PlayerState2(active: true, playing: true, kind: kind, index: index, title: items[index]['title'] ?? '');
      return await _ch.invokeMethod('load', {'items': items, 'index': index, 'kind': kind, 'more': more}) == true;
    } catch (_) {
      return false;
    }
  }

  Future<void> append(List<Map<String, String>> items, {required bool more}) async {
    try {
      await _ch.invokeMethod('append', {'items': items, 'more': more});
    } catch (_) {}
  }

  // play, pause, toggle, next, prev, seek (value = ms)
  Future<void> control(String action, [int value = 0]) async {
    try {
      await _ch.invokeMethod('control', {'action': action, 'value': value});
    } catch (_) {}
  }

  // With [kind], only that kind is stopped (so stopping the voice never stops music).
  Future<void> stop([String kind = '']) async {
    try {
      await _ch.invokeMethod('stop', {'kind': kind});
    } catch (_) {}
  }

  Future<void> refresh() async {
    try {
      state.value = PlayerState2.from(await _ch.invokeMethod('state'));
    } catch (_) {}
  }

  // Songs stored on the phone. null = permission not given.
  Future<List<Map<String, String>>?> songs() async {
    try {
      final r = await _ch.invokeMethod('songs');
      if (r is! List) return null;
      return [
        for (final m in r)
          if (m is Map) m.map((k, v) => MapEntry(k.toString(), v.toString()))
      ];
    } catch (_) {
      return null;
    }
  }
}

import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'attachment_pipeline.dart';
import 'config.dart';
import 'zara_player.dart';

// ======================================================================
//  Natural voice for "Read aloud".
//  The backend picks a working voice provider (with automatic failover).
//  Long text is cut at sentence ends and played piece after piece; the next
//  piece is fetched while the current one plays. Finished audio is cached on
//  the phone. If nothing works, the caller falls back to the phone's own voice.
// ======================================================================

class NaturalTts {
  NaturalTts._();
  static final NaturalTts instance = NaturalTts._();

  int _gen = 0;
  Completer<String>? _wait;

  static const int _chunk = 520;

  static String langOf(String t) {
    if (RegExp(r'[\u0980-\u09FF]').hasMatch(t)) return 'bn-IN';
    if (RegExp(r'[\u0900-\u097F]').hasMatch(t)) return 'hi-IN';
    return 'en-IN';
  }

  // Plain text that is pleasant to hear (no links, symbols or emoji).
  static String clean(String t) => t
      .replaceAll(RegExp(r'https?://\S+'), ' ')
      .replaceAll(RegExp(r'[\u{1F000}-\u{1FAFF}\u{2600}-\u{27BF}\u{FE0F}\u{200D}]', unicode: true), '')
      .replaceAll(RegExp(r'^\s*[-*•]\s+', multiLine: true), '')
      .replaceAll(RegExp(r'[*_`>~#|]'), ' ');

  static List<String> split(String text) {
    final clean = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (clean.isEmpty) return [];
    final parts = clean.split(RegExp(r'(?<=[.!?।॥])\s+'));
    final out = <String>[];
    var cur = '';
    void flush() {
      if (cur.trim().isNotEmpty) out.add(cur.trim());
      cur = '';
    }

    for (final p in parts) {
      if (p.length > _chunk) {
        flush();
        var s = p;
        while (s.length > _chunk) {
          var cut = s.lastIndexOf(RegExp(r'[,;:\s]'), _chunk);
          if (cut < 100) cut = _chunk;
          out.add(s.substring(0, cut).trim());
          s = s.substring(cut).trim();
        }
        cur = s;
        continue;
      }
      if (cur.isNotEmpty && cur.length + p.length + 1 > _chunk) flush();
      cur = cur.isEmpty ? p : '$cur $p';
    }
    flush();
    return out.where((e) => e.isNotEmpty).toList();
  }

  static String _key(String t, String lang) {
    var h = 0x4bf29ce484222325;
    for (final c in '$lang|$t'.codeUnits) {
      h ^= c;
      h = (h * 0x100000001b3) & 0x7fffffffffffffff;
    }
    return h.toRadixString(16);
  }

  Future<Directory> _dir() async {
    final base = await getTemporaryDirectory();
    final d = Directory('${base.path}/zara_tts');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  Future<void> _trim(Directory d) async {
    try {
      final files = d.listSync().whereType<File>().toList();
      if (files.length <= 80) return;
      files.sort((a, b) => a.lastModifiedSync().compareTo(b.lastModifiedSync()));
      for (final f in files.take(files.length - 60)) {
        f.deleteSync();
      }
    } catch (_) {}
  }

  // Returns the audio file of one piece, or null when no provider could do it.
  Future<File?> _fetch(String text, String lang) async {
    try {
      final d = await _dir();
      final f = File('${d.path}/${_key(text, lang)}.mp3');
      if (await f.exists() && await f.length() > 200) return f;

      final token = await AttachmentPipeline.accessToken();
      final r = await http
          .post(
            Uri.parse('$backendUrl/tts'),
            headers: {
              'content-type': 'application/json',
              if (token.isNotEmpty) 'authorization': 'Bearer $token',
            },
            body: '{"text":${_j(text)},"lang":"$lang"}',
          )
          .timeout(const Duration(seconds: 40));
      if (r.statusCode != 200 || r.bodyBytes.length < 200) return null;
      await f.writeAsBytes(r.bodyBytes, flush: true);
      _trim(d);
      return f;
    } catch (_) {
      return null;
    }
  }

  static String _j(String s) {
    final b = StringBuffer('"');
    for (final r in s.runes) {
      if (r == 0x22) {
        b.write('\\"');
      } else if (r == 0x5c) {
        b.write('\\\\');
      } else if (r < 0x20) {
        b.write('\\u${r.toRadixString(16).padLeft(4, '0')}');
      } else {
        b.writeCharCode(r);
      }
    }
    b.write('"');
    return b.toString();
  }

  Future<void> stop() async {
    _gen++;
    final w = _wait;
    if (w != null && !w.isCompleted) w.complete('stopped');
    await ZPlayer.instance.stop('tts');
  }

  static Map<String, String> _item(File f) => {'uri': f.path, 'title': 'Reading aloud'};

  /// Speaks [text]. Calls [fallback] with the not-yet-spoken rest when a piece fails,
  /// and [done] when everything was spoken here (or stopped from the notification).
  /// Playing happens in ZaraPlayerService, so it goes on when Zara is in the background.
  Future<void> speak(
    String text,
    String lang, {
    required Future<void> Function(String rest) fallback,
    required void Function() done,
  }) async {
    await stop();
    final gen = ++_gen;
    final parts = split(text);
    if (parts.isEmpty) {
      done();
      return;
    }

    final first = await _fetch(parts[0], lang);
    if (gen != _gen) return;
    if (first == null) {
      await fallback(parts.join(' '));
      return;
    }

    final end = Completer<String>();
    _wait = end;
    final sub = ZPlayer.instance.events.listen((e) {
      if ((e == 'done:tts' || e == 'stopped:tts') && !end.isCompleted) end.complete(e.split(':').first);
    });
    try {
      if (!await ZPlayer.instance.load([_item(first)], kind: 'tts', more: parts.length > 1)) {
        if (gen == _gen) await fallback(parts.join(' '));
        return;
      }
      var failedAt = -1;
      for (var i = 1; i < parts.length; i++) {
        // fetch only one piece ahead, so stopping early does not use up the voice quota
        while (!end.isCompleted && gen == _gen && ZPlayer.instance.state.value.index < i - 1) {
          await Future.delayed(const Duration(milliseconds: 300));
        }
        if (end.isCompleted || gen != _gen) break;
        final f = await _fetch(parts[i], lang);
        if (gen != _gen || end.isCompleted) break;
        if (f == null) {
          failedAt = i;
          await ZPlayer.instance.append([], more: false);
          break;
        }
        await ZPlayer.instance.append([_item(f)], more: i < parts.length - 1);
      }
      final how = await end.future.timeout(const Duration(minutes: 30), onTimeout: () => 'stopped');
      if (gen != _gen) return;
      if (how == 'done' && failedAt > 0) {
        await fallback(parts.sublist(failedAt).join(' '));
        return;
      }
      done();
    } finally {
      await sub.cancel();
    }
  }
}

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:record/record.dart';

import 'attachment_pipeline.dart';
import 'config.dart';

// ======================================================================
//  VOICE INPUT
//  The microphone records your voice (it never stops by itself when you pause).
//  While you speak, a live wave moves. The recording is turned into text by the
//  backend (Whisper): live drafts while the internet is fast, and the final, most
//  accurate text when you stop. Slow internet: it just records, then converts.
// ======================================================================

class VoiceInput {
  final AudioRecorder _rec = AudioRecorder();
  StreamSubscription<Uint8List>? _sub;
  final BytesBuilder _pcm = BytesBuilder(copy: false);
  static const int _rate = 16000;
  static const int maxSeconds = 300;

  final ValueNotifier<List<double>> wave = ValueNotifier<List<double>>(List<double>.filled(44, 0));
  double _smooth = 0;
  bool recording = false;
  double rms = 0; // loudness of the latest piece, used to notice when you stop talking
  void Function()? onMax;
  Timer? _maxTimer;

  int get seconds => _pcm.length ~/ (_rate * 2);

  Future<bool> start() async {
    if (recording) return true;
    try {
      if (!await _rec.hasPermission()) return false;
      _pcm.clear();
      _smooth = 0;
      rms = 0;
      wave.value = List<double>.filled(44, 0);
      final stream = await _rec.startStream(const RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: _rate,
        numChannels: 1,
        autoGain: true,
        noiseSuppress: true,
        echoCancel: true,
      ));
      recording = true;
      _sub = stream.listen(_onData, onError: (_) {});
      _maxTimer?.cancel();
      _maxTimer = Timer(const Duration(seconds: maxSeconds), () => onMax?.call());
      return true;
    } catch (_) {
      recording = false;
      return false;
    }
  }

  void _onData(Uint8List d) {
    _pcm.add(d);
    // loudness of this piece -> wave height (quiet = almost flat line)
    final n = d.lengthInBytes ~/ 2;
    if (n == 0) return;
    final bd = ByteData.sublistView(d);
    double sum = 0;
    for (var i = 0; i < n; i++) {
      final v = bd.getInt16(i * 2, Endian.little).toDouble();
      sum += v * v;
    }
    rms = math.sqrt(sum / n);
    var lvl = (rms / 5500).clamp(0.0, 1.0);
    lvl = math.pow(lvl, 0.6).toDouble();
    _smooth = _smooth * 0.35 + lvl * 0.65;
    final next = List<double>.from(wave.value);
    next.removeAt(0);
    next.add(_smooth);
    wave.value = next;
  }

  Uint8List snapshot() => _wav(_pcm.toBytes());

  // Stops recording and returns the whole recording as WAV (or null if nothing was recorded).
  Future<Uint8List?> stop() async {
    _maxTimer?.cancel();
    if (!recording) return null;
    recording = false;
    try {
      await _rec.stop();
    } catch (_) {}
    await _sub?.cancel();
    _sub = null;
    wave.value = List<double>.filled(44, 0);
    final b = _pcm.toBytes();
    if (b.length < _rate) return null; // under half a second
    return _wav(b);
  }

  Future<void> dispose() async {
    _maxTimer?.cancel();
    try {
      await _sub?.cancel();
      if (recording) await _rec.stop();
      await _rec.dispose();
    } catch (_) {}
  }

  static Uint8List _wav(Uint8List pcm) {
    final h = ByteData(44);
    void s(int o, String t) {
      for (var i = 0; i < t.length; i++) {
        h.setUint8(o + i, t.codeUnitAt(i));
      }
    }

    s(0, 'RIFF');
    h.setUint32(4, 36 + pcm.length, Endian.little);
    s(8, 'WAVE');
    s(12, 'fmt ');
    h.setUint32(16, 16, Endian.little);
    h.setUint16(20, 1, Endian.little);
    h.setUint16(22, 1, Endian.little);
    h.setUint32(24, _rate, Endian.little);
    h.setUint32(28, _rate * 2, Endian.little);
    h.setUint16(32, 2, Endian.little);
    h.setUint16(34, 16, Endian.little);
    s(36, 'data');
    h.setUint32(40, pcm.length, Endian.little);
    final out = Uint8List(44 + pcm.length);
    out.setRange(0, 44, h.buffer.asUint8List());
    out.setRange(44, out.length, pcm);
    return out;
  }
}

class Stt {
  // Returns the text, or null when it could not be converted (slow / offline / busy).
  static Future<String?> transcribe(
    Uint8List wav, {
    bool live = false,
    String lang = 'auto',
    String hint = '',
  }) async {
    try {
      var token = '';
      try {
        token = await AttachmentPipeline.accessToken();
      } catch (_) {}
      final r = await http
          .post(
            Uri.parse('$backendUrl/stt?lang=$lang${live ? '&live=1' : ''}'),
            headers: {
              'content-type': 'audio/wav',
              if (token.isNotEmpty) 'authorization': 'Bearer $token',
              if (hint.isNotEmpty) 'x-stt-hint': Uri.encodeComponent(hint),
            },
            body: wav,
          )
          .timeout(live ? const Duration(seconds: 7) : const Duration(seconds: 90));
      if (r.statusCode != 200) return null;
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      if (j is! Map) return null;
      return (j['text'] ?? '').toString().trim();
    } catch (_) {
      return null;
    }
  }
}

// The live moving wave inside the text pill.
class LiveWave extends StatelessWidget {
  final ValueListenable<List<double>> levels;
  final Color color;
  final double height;
  const LiveWave({super.key, required this.levels, required this.color, this.height = 30});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      width: double.infinity,
      child: ValueListenableBuilder<List<double>>(
        valueListenable: levels,
        builder: (_, v, __) => CustomPaint(painter: _WavePainter(v, color)),
      ),
    );
  }
}

class _WavePainter extends CustomPainter {
  final List<double> v;
  final Color c;
  _WavePainter(this.v, this.c);

  @override
  void paint(Canvas canvas, Size size) {
    final n = v.length;
    if (n == 0) return;
    final slot = size.width / n;
    final w = math.max(2.0, slot * 0.55);
    final mid = size.height / 2;
    for (var i = 0; i < n; i++) {
      // quiet = a short steady line, speech = tall bars (newest on the right)
      final h = 3.0 + v[i] * (size.height - 3.0);
      final a = 90 + (v[i] * 165).round();
      final p = Paint()
        ..color = c.withAlpha(a.clamp(0, 255))
        ..strokeWidth = w
        ..strokeCap = StrokeCap.round;
      final x = slot * i + slot / 2;
      canvas.drawLine(Offset(x, mid - h / 2), Offset(x, mid + h / 2), p);
    }
  }

  @override
  bool shouldRepaint(covariant _WavePainter old) => true;
}

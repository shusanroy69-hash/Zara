import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_to_text.dart';

import 'glass_ui.dart';
import 'mascot.dart';

// Result of one spoken turn, handed back by the chat screen.
class LiveReply {
  final String text;
  final bool isError;
  const LiveReply(this.text, this.isError);
}

// Asks the existing chat backend. [lang] is 'hi', 'en' or 'bn'.
// [onPartial] receives the whole reply so far while it streams in.
typedef LiveAsk = Future<LiveReply> Function(
  String text,
  String lang,
  void Function(String partial) onPartial,
);

enum _Phase { starting, listening, thinking, speaking }

// The mood tag the backend puts at the start of a reply, e.g. "[happy] ...".
final RegExp _moodRe = RegExp(
  r'^\s*\[(normal|happy|excited|curious|empathetic|calm|serious|sad)\]\s*',
  caseSensitive: false,
);

// Supported voice controls only (speech rate and pitch). This changes the delivery a little;
// it is not a full emotional voice.
const _moodVoice = <String, List<double>>{
  // mood: [pitch, rate]
  'normal': [1.10, 0.50],
  'happy': [1.20, 0.52],
  'excited': [1.25, 0.56],
  'curious': [1.17, 0.50],
  'empathetic': [1.04, 0.44],
  'calm': [1.05, 0.45],
  'serious': [1.00, 0.47],
  'sad': [1.00, 0.42],
};

class _LiveLang {
  final String code; // sent to the backend
  final String label;
  final String locale; // speech recognition
  final String tts; // speech output
  const _LiveLang(this.code, this.label, this.locale, this.tts);
}

const _liveLangs = [
  _LiveLang('hi', 'हिंदी', 'hi_IN', 'hi-IN'),
  _LiveLang('en', 'English', 'en_IN', 'en-IN'),
  _LiveLang('bn', 'বাংলা', 'bn_IN', 'bn-IN'),
];

// Live voice chat: you speak, Zara answers aloud, like a call.
// Uses the phone's speech recognition + text-to-speech and the normal Zara backend.
class LiveScreen extends StatefulWidget {
  final LiveAsk onAsk;
  final String initialLang;

  // The phone has ONE speech recogniser shared by the whole app, so the chat screen
  // owns it and forwards its status/error events to this screen while the call is open.
  final SpeechToText speech;
  final Future<bool> Function(
    void Function(String status) onStatus,
    void Function(SpeechRecognitionError error) onError,
  ) initSpeech;
  final void Function() releaseSpeech;

  const LiveScreen({
    super.key,
    required this.onAsk,
    required this.speech,
    required this.initSpeech,
    required this.releaseSpeech,
    this.initialLang = 'hi',
  });

  @override
  State<LiveScreen> createState() => _LiveScreenState();
}

class _LiveScreenState extends State<LiveScreen> with WidgetsBindingObserver {
  SpeechToText get _speech => widget.speech;
  final _tts = FlutterTts();

  final ValueNotifier<double> _level = ValueNotifier<double>(0);

  late _LiveLang _lang = _liveLangs.firstWhere(
    (l) => l.code == widget.initialLang,
    orElse: () => _liveLangs[0],
  );

  _Phase _phase = _Phase.starting;
  bool _muted = false;
  bool _closed = false;
  bool _speechReady = false;
  bool _listenActive = false;
  String _heard = '';
  String _said = '';
  String _error = '';

  int _turn = 0; // changes on every new question, so old answers can be ignored
  Timer? _fakeWave;
  Timer? _restart;

  // Reply speaking queue.
  final List<String> _queue = [];
  int _fedChars = 0; // how much of the streaming reply is already queued
  bool _replyDone = false;
  bool _pumping = false;
  DateTime _speakStart = DateTime.now();

  String _emotion = 'normal';
  bool _speakerOn = true;
  bool _paused = false; // app is in the background
  int _errCount = 0;

  String _voiceLang = '';
  Map<String, String>? _voice;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _boot();
  }

  @override
  void dispose() {
    _closed = true;
    WidgetsBinding.instance.removeObserver(this);
    _fakeWave?.cancel();
    _restart?.cancel();
    _speech.cancel();
    widget.releaseSpeech();
    _tts.stop();
    _level.dispose();
    super.dispose();
  }

  Future<void> _boot() async {
    try {
      await _tts.awaitSpeakCompletion(true);
    } catch (_) {}

    // Zara's wave follows the words as the phone speaks them.
    _tts.setProgressHandler((text, start, end, word) {
      if (_phase != _Phase.speaking || !_speakerOn) return;
      final len = (end - start).clamp(1, 14);
      final kick = (0.4 + len / 18).clamp(0.0, 1.0).toDouble();
      if (kick > _level.value) _level.value = kick;
    });

    try {
      _speechReady = await widget.initSpeech(
        _onStatus,
        (SpeechRecognitionError e) {
          _listenActive = false;
          final msg = e.errorMsg.toLowerCase();

          if (msg.contains('permission')) {
            if (mounted) {
              setState(() {
                _phase = _Phase.starting;
                _error = 'Microphone permission is needed. Allow it in the phone settings and try again.';
              });
            }
            return;
          }

          // "no match" / "speech timeout" are normal silences; anything else is counted.
          if (!msg.contains('no_match') && !msg.contains('speech_timeout')) {
            _errCount++;
            if (_errCount >= 4 && mounted) {
              setState(() => _error = 'Connection problem. Reconnecting...');
            }
          }
          _scheduleListen(Duration(milliseconds: _errCount >= 4 ? 2000 : 700));
        },
      );
    } catch (_) {
      _speechReady = false;
    }

    if (_closed || !mounted) return;

    if (!_speechReady) {
      setState(() => _error =
          'Microphone is not available. Please allow microphone permission and try again.');
      return;
    }

    _listen();
  }

  // ---------- listening ----------

  void _onStatus(String s) {
    if (s == 'done' || s == 'notListening') {
      _listenActive = false;
      // Nothing was heard (or the recogniser timed out): start again.
      if (_phase == _Phase.listening) {
        _scheduleListen(const Duration(milliseconds: 350));
      }
    }
  }

  void _scheduleListen(Duration d) {
    _restart?.cancel();
    _restart = Timer(d, () {
      if (!_closed && mounted && !_muted && !_paused && _phase == _Phase.listening) _listen();
    });
  }

  Future<void> _listen() async {
    if (_closed || !mounted || _muted || !_speechReady || _listenActive) return;

    _listenActive = true;

    if (_phase != _Phase.speaking) {
      setState(() => _phase = _Phase.listening);
    }

    try {
      await _speech.listen(
        localeId: _lang.locale,
        listenFor: const Duration(seconds: 40),
        pauseFor: const Duration(milliseconds: 1400),
        onSoundLevelChange: (lv) {
          // Android reports roughly -2 .. 10.
          final n = ((lv + 2) / 12).clamp(0.0, 1.0).toDouble();
          // Your voice drives the wave only while it is your turn.
          if (_phase == _Phase.listening && !_muted) _level.value = n;
        },
        onResult: (r) {
          if (_closed || !mounted || _muted) return;

          final words = r.recognizedWords.trim();
          if (words.isEmpty) return;
          _errCount = 0;
          if (_error.startsWith('Connection problem')) setState(() => _error = '');

          // You started talking while Zara was speaking: she stops and listens.
          if (_phase == _Phase.speaking) {
            if (DateTime.now().difference(_speakStart).inMilliseconds < 900) return;
            _interrupt();
          }

          setState(() => _heard = words);

          if (r.finalResult && _phase != _Phase.thinking) {
            _ask(words);
          }
        },
      );
    } catch (_) {
      _listenActive = false;
      _scheduleListen(const Duration(seconds: 1));
    }
  }

  Future<void> _stopListening() async {
    _restart?.cancel();
    _listenActive = false;
    try {
      await _speech.cancel();
    } catch (_) {}
  }

  // ---------- asking ----------

  Future<void> _ask(String words) async {
    final turn = ++_turn;

    await _stopListening();
    await _stopSpeakingNow();

    if (_closed || !mounted) return;

    setState(() {
      _phase = _Phase.thinking;
      _said = '';
      _error = '';
    });
    _level.value = 0;

    _queue.clear();
    _fedChars = 0;
    _replyDone = false;

    LiveReply r;
    try {
      r = await widget.onAsk(words, _lang.code, (partial) {
        if (turn != _turn || _closed) return;
        _feed(partial, false);
      });
    } catch (_) {
      r = const LiveReply('', true);
    }

    if (turn != _turn || _closed || !mounted) return;

    if (r.isError || r.text.trim().isEmpty) {
      setState(() {
        _error = r.isError && r.text.trim().isNotEmpty
            ? r.text
            : 'Zara could not answer right now. Please try again.';
        _phase = _Phase.listening;
      });
      _scheduleListen(const Duration(milliseconds: 600));
      return;
    }

    _feed(r.text, true);
  }

  // Cuts the streaming reply into sentences and speaks each as soon as it is complete,
  // so the voice starts before the whole answer has arrived.
  void _feed(String full, bool done) {
    var raw = full;
    final mood = _moodRe.firstMatch(raw);
    if (mood != null) {
      _emotion = mood.group(1)!.toLowerCase();
      raw = raw.substring(mood.end);
    } else if (!done && RegExp(r'^\s*\[[a-zA-Z]{0,10}$').hasMatch(raw)) {
      return; // the tag is still arriving
    }

    final cleaned = _speakable(raw);
    if (cleaned.length < _fedChars) _fedChars = 0;

    final fresh = cleaned.substring(_fedChars);
    final re = RegExp(r'[^.!?।॥\n]+[.!?।॥]+["”’)]*\s*|[^.!?।॥\n]+\n');

    var used = 0;
    for (final m in re.allMatches(fresh)) {
      final s = m.group(0)!.trim();
      used = m.end;
      if (s.isNotEmpty) _queue.add(s);
    }
    _fedChars += used;

    if (done) {
      final rest = cleaned.substring(_fedChars).trim();
      if (rest.isNotEmpty) _queue.add(rest);
      _fedChars = cleaned.length;
      _replyDone = true;
    }

    _pump();
  }

  // Removes everything that should not be read aloud.
  String _speakable(String t) {
    var s = t;
    s = s.replaceAll(RegExp(r'```[\s\S]*?```'), ' ');
    s = s.replaceAll(RegExp(r'https?://\S+'), ' ');
    s = s.replaceAll(RegExp(r'\[([^\]]+)\]\([^)]*\)'), r'\1');
    s = s.replaceAll(RegExp(r'[*#`_~>|]'), '');
    s = s.replaceAll(RegExp(
        r'[\u{1F300}-\u{1FAFF}\u{2600}-\u{27BF}\u{FE0F}\u{200D}]',
        unicode: true), '');
    s = s.replaceAll(RegExp(r'[ \t]+'), ' ');
    return s;
  }

  // ---------- speaking ----------

  Future<void> _pump() async {
    if (_pumping || _closed) return;
    _pumping = true;

    try {
      while (!_closed && mounted && _queue.isNotEmpty) {
        final turn = _turn;
        final s = _queue.removeAt(0);

        if (_phase != _Phase.speaking) {
          _speakStart = DateTime.now();
          setState(() => _phase = _Phase.speaking);
          _startFakeWave();
          // Keep the microphone open so you can interrupt by speaking.
          if (!_muted) {
            _listenActive = false;
            _listen();
          }
        }

        setState(() => _said = s);
        await _speakSentence(s);

        if (turn != _turn) return;
      }
    } finally {
      _pumping = false;
    }

    if (_closed || !mounted) return;

    if (_replyDone && _queue.isEmpty && _phase == _Phase.speaking) {
      _stopFakeWave();
      setState(() {
        _phase = _Phase.listening;
        _heard = '';
      });
      await _stopListening();
      _scheduleListen(const Duration(milliseconds: 250));
    }
  }

  Future<void> _speakSentence(String s) async {
    final lang = _langFor(s);
    await _prepareVoice(lang);

    // A little life in the voice: questions lift, exclamations are brighter.
    final base = _moodVoice[_emotion] ?? _moodVoice['normal']!;
    var pitch = base[0];
    var rate = base[1];
    if (s.contains('!')) pitch += 0.04;
    if (s.contains('?')) pitch += 0.03;
    pitch = pitch.clamp(0.9, 1.3).toDouble();
    rate = rate.clamp(0.38, 0.6).toDouble();

    if (!_speakerOn) {
      // Speaker muted: the words still appear on screen, with a short natural pause.
      await Future<void>.delayed(Duration(milliseconds: 300 + s.length * 28));
      return;
    }

    try {
      await _tts.setPitch(pitch);
      await _tts.setSpeechRate(rate);
      await _tts.speak(s);
    } catch (_) {
      if (mounted && _error.isEmpty) {
        setState(() => _error = 'The phone could not play the voice. Check the text-to-speech settings.');
      }
    }
  }

  // Zara answers in the language of the text (script), falling back to the chosen one.
  String _langFor(String s) {
    if (RegExp(r'[ঀ-৿]').hasMatch(s)) return 'bn-IN';
    if (RegExp(r'[ऀ-ॿ]').hasMatch(s)) return 'hi-IN';
    return 'en-IN';
  }

  // Sets the language and picks a female voice if the phone has one.
  Future<void> _prepareVoice(String lang) async {
    if (_voiceLang == lang) return;
    _voiceLang = lang;

    try {
      await _tts.setLanguage(lang);

      final raw = await _tts.getVoices;
      if (raw is! List) return;

      final want = lang.toLowerCase().replaceAll('_', '-');
      Map<String, String>? best;
      var bestScore = -100;

      for (final v in raw) {
        if (v is! Map) continue;
        final name = (v['name'] ?? '').toString();
        final locale = (v['locale'] ?? '').toString().toLowerCase().replaceAll('_', '-');
        if (locale != want) continue;

        final n = name.toLowerCase();
        var score = 0;
        if (n.contains('female')) score += 10;
        if (RegExp(r'(^|[^a-z])male').hasMatch(n) && !n.contains('female')) score -= 10;
        // Common Google voice codes: these are female / male variants.
        for (final f in const ['-hia', '-hic', '-bnf', '-ena', '-enc', '-btb', '-ene']) {
          if (n.contains(f)) score += 6;
        }
        for (final m in const ['-hid', '-hie', '-bnm', '-end', '-enb', '-btc']) {
          if (n.contains(m)) score -= 6;
        }
        if (n.contains('network') == false && n.contains('local')) score += 1;

        if (score > bestScore) {
          bestScore = score;
          best = {'name': name, 'locale': (v['locale'] ?? '').toString()};
        }
      }

      _voice = best;
      if (best != null) await _tts.setVoice(best);
    } catch (_) {}
  }

  Future<void> _stopSpeakingNow() async {
    _stopFakeWave();
    try {
      await _tts.stop();
    } catch (_) {}
  }

  // You spoke over Zara.
  void _interrupt() {
    _turn++; // drop the rest of the old answer
    _queue.clear();
    _replyDone = true;
    _stopSpeakingNow();
    if (mounted) {
      setState(() {
        _phase = _Phase.listening;
        _said = '';
      });
    }
  }

  void _startFakeWave() {
    // The word events raise the level; this timer lets it fall back, so pauses look calm.
    _fakeWave?.cancel();
    _fakeWave = Timer.periodic(const Duration(milliseconds: 60), (_) {
      _level.value = _level.value * 0.82;
    });
  }

  void _stopFakeWave() {
    _fakeWave?.cancel();
    _fakeWave = null;
    _level.value = 0;
  }

  // ---------- buttons ----------

  Future<void> _toggleMute() async {
    if (_muted) {
      setState(() => _muted = false);
      if (_phase == _Phase.listening || _phase == _Phase.speaking) {
        _listenActive = false;
        _listen();
      }
    } else {
      setState(() => _muted = true);
      _level.value = 0;
      await _stopListening();
    }
  }

  Future<void> _toggleSpeaker() async {
    final on = !_speakerOn;
    setState(() => _speakerOn = on);
    try {
      await _tts.setVolume(on ? 1.0 : 0.0);
      if (!on) await _tts.stop();
    } catch (_) {}
    if (!on) _level.value = 0;
  }

  // Background: stop the microphone and the voice; foreground: carry on listening.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_closed) return;

    if (state == AppLifecycleState.paused || state == AppLifecycleState.inactive) {
      if (_paused) return;
      _paused = true;
      _turn++;
      _queue.clear();
      _stopListening();
      _stopSpeakingNow();
      if (mounted) setState(() => _phase = _Phase.listening);
    } else if (state == AppLifecycleState.resumed && _paused) {
      _paused = false;
      _scheduleListen(const Duration(milliseconds: 500));
    }
  }

  Future<void> _close() async {
    _closed = true;
    _fakeWave?.cancel();
    await _stopListening();
    await _stopSpeakingNow();
    if (mounted) Navigator.of(context).maybePop();
  }

  Future<void> _setLang(_LiveLang l) async {
    if (l.code == _lang.code) return;

    _turn++;
    _queue.clear();
    await _stopListening();
    await _stopSpeakingNow();

    if (!mounted) return;

    setState(() {
      _lang = l;
      _phase = _Phase.listening;
      _heard = '';
      _said = '';
    });
    _voiceLang = '';
    _scheduleListen(const Duration(milliseconds: 300));
  }

  // ---------- UI ----------

  String get _status {
    if (_error.isNotEmpty && _phase == _Phase.starting) return _error;
    if (_muted) return 'Microphone is muted';
    if (_error.startsWith('Connection problem')) return 'Reconnecting...';
    switch (_phase) {
      case _Phase.starting:
        return 'Connecting...';
      case _Phase.listening:
        return 'Listening...';
      case _Phase.thinking:
        return 'Thinking...';
      case _Phase.speaking:
        return 'Zara is speaking';
    }
  }

  @override
  Widget build(BuildContext context) {
    final fg = fgOf(context);
    final zaraTurn = _phase == _Phase.speaking || _phase == _Phase.thinking;
    final waveColor = zaraTurn ? const Color(0xFF9B7BFF) : const Color(0xFF3B8CFF);

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
          child: Column(
            children: [
              // Language choice: Hindi, English or Bengali.
              Glass(
                radius: 24,
                blur: 18,
                padding: const EdgeInsets.all(5),
                child: Row(
                  children: [
                    for (final l in _liveLangs)
                      Expanded(
                        child: Pop(
                          onTap: () => _setLang(l),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            padding: const EdgeInsets.symmetric(vertical: 11),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(19),
                              gradient: l.code == _lang.code
                                  ? const LinearGradient(
                                      colors: [Color(0xFF3B8CFF), Color(0xFF7B61FF)],
                                    )
                                  : null,
                            ),
                            child: Text(
                              l.label,
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: l.code == _lang.code
                                    ? Colors.white
                                    : fg.withAlpha(190),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),

              const Spacer(flex: 2),

              // Mascot with a glow that follows the voice.
              ValueListenableBuilder<double>(
                valueListenable: _level,
                builder: (_, v, child) => Container(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: waveColor.withAlpha((60 + 120 * v).round()),
                        blurRadius: 30 + 40 * v,
                        spreadRadius: 2 + 10 * v,
                      ),
                    ],
                  ),
                  child: child,
                ),
                child: const ZaraMascot(size: 132),
              ),

              const SizedBox(height: 22),
              Text(
                _status,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: fg),
              ),

              const SizedBox(height: 18),

              // Voice wave: blue for you, violet for Zara.
              SizedBox(
                height: 96,
                width: double.infinity,
                child: _LiveWave(level: _level, color: waveColor, muted: _muted),
              ),

              const SizedBox(height: 14),
              SizedBox(
                height: 74,
                child: Center(
                  child: Text(
                    _error.isNotEmpty && _phase != _Phase.starting
                        ? _error
                        : (zaraTurn ? _said : _heard),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 14.5,
                      height: 1.3,
                      color: (_error.isNotEmpty && _phase != _Phase.starting)
                          ? const Color(0xFFFF6B6B)
                          : fg.withAlpha(170),
                    ),
                  ),
                ),
              ),

              const Spacer(flex: 2),

              // Mute and end call.
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Pop(
                    onTap: _toggleMute,
                    child: Tooltip(
                      message: _muted ? 'Unmute' : 'Mute',
                      child: Container(
                        width: 66,
                        height: 66,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: _muted ? Colors.white : fg.withAlpha(24),
                          border: Border.all(color: fg.withAlpha(60)),
                        ),
                        child: Icon(
                          _muted ? Icons.mic_off_rounded : Icons.mic_rounded,
                          size: 30,
                          color: _muted ? const Color(0xFF1F1F1F) : fg,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 22),
                  Pop(
                    onTap: _toggleSpeaker,
                    child: Tooltip(
                      message: _speakerOn ? 'Mute Zara' : 'Unmute Zara',
                      child: Container(
                        width: 66,
                        height: 66,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: _speakerOn ? fg.withAlpha(24) : Colors.white,
                          border: Border.all(color: fg.withAlpha(60)),
                        ),
                        child: Icon(
                          _speakerOn ? Icons.volume_up_rounded : Icons.volume_off_rounded,
                          size: 30,
                          color: _speakerOn ? fg : const Color(0xFF1F1F1F),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 22),
                  Pop(
                    onTap: _close,
                    child: Tooltip(
                      message: 'End',
                      child: Container(
                        width: 66,
                        height: 66,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: const LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [Color(0xFFFF5252), Color(0xFFE53935)],
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFFE53935).withAlpha(110),
                              blurRadius: 16,
                              offset: const Offset(0, 5),
                            ),
                          ],
                        ),
                        child: const Icon(Icons.close_rounded, size: 32, color: Colors.white),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// Moving sine waves: the louder the voice, the higher they jump.
class _LiveWave extends StatefulWidget {
  final ValueNotifier<double> level;
  final Color color;
  final bool muted;
  const _LiveWave({required this.level, required this.color, required this.muted});

  @override
  State<_LiveWave> createState() => _LiveWaveState();
}

class _LiveWaveState extends State<_LiveWave> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(seconds: 2))..repeat();
  double _amp = 0;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (_, __) {
        final target = widget.muted ? 0.0 : widget.level.value;
        // Rise quickly, fall slowly.
        _amp += (target - _amp) * (target > _amp ? 0.35 : 0.12);

        return CustomPaint(
          painter: _WavePainter(_c.value, _amp, widget.color),
          size: Size.infinite,
        );
      },
    );
  }
}

class _WavePainter extends CustomPainter {
  final double t;
  final double amp;
  final Color color;
  _WavePainter(this.t, this.amp, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final mid = size.height / 2;
    final maxH = size.height / 2 - 4;

    for (var layer = 0; layer < 3; layer++) {
      final path = Path();
      final phase = t * 2 * math.pi * (1 + layer * 0.45) + layer * 1.3;
      final freq = 2.0 + layer * 0.9;
      final height = maxH * (0.06 + amp * (1 - layer * 0.25));

      for (var x = 0.0; x <= size.width; x += 3) {
        final p = x / size.width;
        // Taper to zero at both ends.
        final env = math.sin(p * math.pi);
        final y = mid + math.sin(p * freq * 2 * math.pi + phase) * height * env;
        if (x == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }

      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = layer == 0 ? 3.4 : 2.0
        ..color = color.withAlpha(layer == 0 ? 255 : (150 - layer * 40));
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _WavePainter old) => true;
}

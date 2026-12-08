import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_to_text.dart';

// Each request tries these in order if Google is busy or a feature fails.
// search = use Google Search, fast = low thinking (quicker first words)
class Cfg {
  final String model;
  final bool search;
  final bool fast;
  const Cfg(this.model, this.search, this.fast);
}

const configs = [
  Cfg('gemini-flash-latest', true, true),
  Cfg('gemini-flash-latest', false, true),
  Cfg('gemini-flash-lite-latest', false, true),
  Cfg('gemini-flash-latest', false, false),
];

const systemPrompt =
    'You are a smart, friendly personal AI assistant inside a mobile app, '
    'similar to ChatGPT, Gemini or Claude. Help with any everyday topic: '
    'questions, math, writing, translation, summaries, advice, coding and news. '
    'The user may write in English, Hindi or Bengali. '
    'Always reply in the same language and script the user used. '
    'Your replies are shown on a phone and read aloud, so use plain text only: '
    'no markdown, no asterisks, no # headings, no tables. '
    'Use simple numbered lines for steps. '
    'Answer directly, without long introductions. '
    'Be concise by default, but give full detail when the user asks for it, '
    'for example step by step math, long writing or code.';

void main() => runApp(const MyApp());

class MyApp extends StatelessWidget {
  const MyApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'My Agent',
        theme: ThemeData(colorSchemeSeed: Colors.blueGrey, useMaterial3: true),
        home: const ChatScreen(),
      );
}

class Msg {
  String text;
  final bool mine;
  final bool isError;
  Msg(this.text, this.mine, {this.isError = false});

  Map<String, dynamic> toJson() => {'t': text, 'm': mine, 'e': isError};
  factory Msg.fromJson(Map<String, dynamic> j) =>
      Msg(j['t'], j['m'], isError: j['e'] ?? false);
}

class Reply {
  final String text;
  final bool isError;
  Reply(this.text, this.isError);
}

// Three bouncing dots, shown while the AI is thinking
class TypingDots extends StatefulWidget {
  const TypingDots({super.key});
  @override
  State<TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<TypingDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1000))
    ..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (_, __) => Row(
          mainAxisSize: MainAxisSize.min,
          children: List.generate(3, (i) {
            final t = (_c.value - i * 0.15) % 1.0;
            final y = t < 0.4 ? -6 * sin(pi * t / 0.4) : 0.0;
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 6),
              child: Transform.translate(
                offset: Offset(0, y),
                child: Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(
                      color: Colors.blueGrey.shade600, shape: BoxShape.circle),
                ),
              ),
            );
          }),
        ),
      );
}

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});
  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final List<Msg> _msgs = [];
  final _ctrl = TextEditingController();
  final _scroll = ScrollController();
  final _speech = SpeechToText();
  final _tts = FlutterTts();
  bool _speechReady = false;
  bool _listening = false;
  bool _loading = false;
  Msg? _bot; // the reply that is being written right now
  // Language used for the microphone (speech to text)
  String _micLocale = 'hi_IN';

  @override
  void initState() {
    super.initState();
    _load();
  }

  // ---------- saved chat ----------
  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    final saved = p.getString('chat');
    if (saved != null) {
      try {
        for (final e in jsonDecode(saved) as List) {
          _msgs.add(Msg.fromJson(e));
        }
      } catch (_) {}
    }
    _micLocale = p.getString('mic_locale') ?? _micLocale;
    if (mounted) {
      setState(() {});
      _scrollDown();
    }
  }

  Future<void> _saveChat() async {
    final p = await SharedPreferences.getInstance();
    final recent =
        _msgs.length > 100 ? _msgs.sublist(_msgs.length - 100) : _msgs;
    await p.setString(
        'chat', jsonEncode(recent.map((m) => m.toJson()).toList()));
  }

  Future<void> _newChat() async {
    await _tts.stop();
    setState(() => _msgs.clear());
    _saveChat();
  }

  void _scrollDown({bool jump = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      final end = _scroll.position.maxScrollExtent;
      if (jump) {
        _scroll.jumpTo(end);
      } else {
        _scroll.animateTo(end,
            duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
      }
    });
  }

  // ---------- voice ----------
  // Pick the voice language from the script of the reply
  String _ttsLang(String t) {
    if (RegExp(r'[\u0980-\u09FF]').hasMatch(t)) return 'bn-IN';
    if (RegExp(r'[\u0900-\u097F]').hasMatch(t)) return 'hi-IN';
    return 'en-IN';
  }

  String _speakable(String t) => t.replaceAll(RegExp(r'[*#`_]'), '');

  Future<void> _initSpeech() async {
    _speechReady = await _speech.initialize(
      onStatus: (s) {
        // The phone stops listening by itself after a pause: send then
        if ((s == 'done' || s == 'notListening') && _listening) {
          if (mounted) setState(() => _listening = false);
          _send();
        }
      },
      onError: (_) {
        if (mounted) setState(() => _listening = false);
      },
    );
  }

  Future<void> _toggleMic() async {
    if (_listening) {
      await _speech.stop();
      setState(() => _listening = false);
      _send();
      return;
    }
    await _tts.stop();
    if (!_speechReady) await _initSpeech();
    if (!_speechReady) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text(
                'Microphone is not available. Please allow microphone permission.')));
      }
      return;
    }
    _ctrl.clear();
    setState(() => _listening = true);
    _speech.listen(
      localeId: _micLocale,
      listenFor: const Duration(seconds: 60),
      pauseFor: const Duration(seconds: 4),
      onResult: (r) => setState(() => _ctrl.text = r.recognizedWords),
    );
  }

  // ---------- sending ----------
  Future<void> _send() async {
    final text = _ctrl.text.trim();
    if (text.isEmpty || _loading) return;
    _ctrl.clear();
    await _tts.stop();
    setState(() {
      _msgs.add(Msg(text, true));
      _loading = true;
      _bot = null;
    });
    _scrollDown();

    final r = await _askGemini((t) {
      if (!mounted) return;
      setState(() {
        if (_bot == null) {
          _bot = Msg(t, false);
          _msgs.add(_bot!);
        } else {
          _bot!.text = t;
        }
      });
      _scrollDown(jump: true);
    });

    setState(() {
      if (r.isError) {
        _msgs.add(Msg(r.text, false, isError: true));
      } else if (_bot != null) {
        _bot!.text = r.text;
      } else {
        _msgs.add(Msg(r.text, false));
      }
      _bot = null;
      _loading = false;
    });
    _scrollDown();
    _saveChat();
    if (!r.isError) {
      await _tts.setLanguage(_ttsLang(r.text));
      _tts.speak(_speakable(r.text));
    }
  }

  // Last 20 messages, without error messages, alternating user/model
  List<Map<String, dynamic>> _history() {
    final ok = _msgs.where((m) => !m.isError).toList();
    final recent = ok.length > 20 ? ok.sublist(ok.length - 20) : ok;
    final out = <Map<String, dynamic>>[];
    for (final m in recent) {
      final role = m.mine ? 'user' : 'model';
      if (out.isNotEmpty && out.last['role'] == role) {
        out.last['parts'][0]['text'] += '\n${m.text}';
      } else {
        out.add({
          'role': role,
          'parts': [
            {'text': m.text}
          ]
        });
      }
    }
    while (out.isNotEmpty && out.first['role'] != 'user') {
      out.removeAt(0);
    }
    return out;
  }

  String _buildBody(Cfg c, List<Map<String, dynamic>> hist) {
    // The AI has no clock, so we tell it the current date and time
    final now = DateTime.now();
    var prompt = '$systemPrompt '
        'Current local date and time of the user: $now '
        '(${now.timeZoneName}, UTC offset ${now.timeZoneOffset}).';
    if (c.search) {
      prompt += ' For news or recent facts, use Google Search.';
    }
    return jsonEncode({
      'systemInstruction': {
        'parts': [
          {'text': prompt}
        ]
      },
      if (c.search)
        'tools': [
          {'google_search': {}}
        ],
      if (c.fast)
        'generationConfig': {
          'thinkingConfig': {'thinkingLevel': 'low'}
        },
      'contents': hist,
    });
  }

  // Streams the answer: onText gets the text written so far
  Future<Reply> _askGemini(void Function(String) onText) async {
    final prefs = await SharedPreferences.getInstance();
    final key = (prefs.getString('api_key') ?? '').trim();
    if (key.isEmpty) {
      return Reply('Please add your Gemini API key in Settings first.', true);
    }

    final hist = _history();
    String firstError = '';
    for (final c in configs) {
      for (var attempt = 0; attempt < 2; attempt++) {
        final client = http.Client();
        var full = '';
        try {
          final req = http.Request(
              'POST',
              Uri.parse(
                  'https://generativelanguage.googleapis.com/v1beta/models/${c.model}:streamGenerateContent?alt=sse&key=$key'));
          req.headers['Content-Type'] = 'application/json';
          req.body = _buildBody(c, hist);
          final res =
              await client.send(req).timeout(const Duration(seconds: 30));

          if (res.statusCode != 200) {
            final raw = await res.stream.bytesToString();
            var msg = raw;
            try {
              msg = jsonDecode(raw)['error']?['message'] ?? raw;
            } catch (_) {}
            if (firstError.isEmpty) {
              firstError = 'Error ${res.statusCode}: $msg';
            }
            // 503/500: Google is busy, wait and retry once. Others: next option.
            if (res.statusCode == 503 || res.statusCode == 500) {
              await Future.delayed(const Duration(seconds: 1));
              continue;
            }
            break;
          }

          var buffer = '';
          await for (final chunk in res.stream
              .transform(utf8.decoder)
              .timeout(const Duration(seconds: 45))) {
            buffer += chunk;
            int nl;
            while ((nl = buffer.indexOf('\n')) >= 0) {
              final line = buffer.substring(0, nl).trim();
              buffer = buffer.substring(nl + 1);
              if (!line.startsWith('data:')) continue;
              final js = line.substring(5).trim();
              if (js.isEmpty) continue;
              final data = jsonDecode(js);
              final cands = data['candidates'];
              if (cands is List && cands.isNotEmpty) {
                final parts = cands[0]['content']?['parts'];
                if (parts is List) {
                  for (final p in parts) {
                    final t = p['text'];
                    if (t is String) {
                      full += t;
                      onText(full);
                    }
                  }
                }
              }
            }
          }
          if (full.trim().isNotEmpty) return Reply(full.trim(), false);
          if (firstError.isEmpty) {
            firstError =
                'The AI did not return an answer (it may have been blocked). Try rephrasing.';
          }
          break;
        } catch (e) {
          // Connection dropped after some text: keep what we already have
          if (full.trim().isNotEmpty) return Reply(full.trim(), false);
          if (firstError.isEmpty) firstError = 'Error: $e';
          break;
        } finally {
          client.close();
        }
      }
    }
    return Reply(firstError, true);
  }

  // ---------- screen ----------
  Widget _bubble(Widget child, {required bool mine, bool error = false}) =>
      Align(
        alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 4),
          padding: const EdgeInsets.all(10),
          constraints: BoxConstraints(
              maxWidth: MediaQuery.of(context).size.width * 0.85),
          decoration: BoxDecoration(
            color: error
                ? Colors.red.shade50
                : mine
                    ? Colors.blueGrey.shade100
                    : Colors.grey.shade200,
            borderRadius: BorderRadius.circular(12),
          ),
          child: child,
        ),
      );

  @override
  Widget build(BuildContext context) {
    final typing = _loading && _bot == null;
    return Scaffold(
      appBar: AppBar(
        title: const Text('My Agent'),
        actions: [
          IconButton(
            icon: const Icon(Icons.add_comment_outlined),
            tooltip: 'New chat',
            onPressed: _newChat,
          ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.language),
            tooltip: 'Microphone language',
            initialValue: _micLocale,
            onSelected: (v) async {
              setState(() => _micLocale = v);
              final p = await SharedPreferences.getInstance();
              p.setString('mic_locale', v);
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'en_IN', child: Text('English')),
              PopupMenuItem(value: 'hi_IN', child: Text('हिंदी')),
              PopupMenuItem(value: 'bn_IN', child: Text('বাংলা')),
            ],
          ),
          IconButton(
            icon: const Icon(Icons.settings),
            onPressed: () => Navigator.push(context,
                MaterialPageRoute(builder: (_) => const SettingsScreen())),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView.builder(
              controller: _scroll,
              padding: const EdgeInsets.all(12),
              itemCount: _msgs.length + (typing ? 1 : 0),
              itemBuilder: (_, i) {
                if (i == _msgs.length) {
                  return _bubble(const TypingDots(), mine: false);
                }
                final m = _msgs[i];
                return _bubble(SelectableText(m.text),
                    mine: m.mine, error: m.isError);
              },
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Row(
                children: [
                  IconButton(
                    icon: Icon(_listening ? Icons.stop : Icons.mic),
                    color: _listening ? Colors.red : null,
                    onPressed: _toggleMic,
                  ),
                  Expanded(
                    child: TextField(
                      controller: _ctrl,
                      minLines: 1,
                      maxLines: 4,
                      keyboardType: TextInputType.multiline,
                      textInputAction: TextInputAction.send,
                      decoration: const InputDecoration(
                          hintText: 'Speak or type...',
                          border: OutlineInputBorder()),
                      onSubmitted: (_) => _send(),
                    ),
                  ),
                  IconButton(icon: const Icon(Icons.send), onPressed: _send),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _keyCtrl = TextEditingController();
  final apps = ['Gmail', 'WhatsApp', 'Instagram', 'Facebook', 'YouTube', 'Gallery'];

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance()
        .then((p) => _keyCtrl.text = p.getString('api_key') ?? '');
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('api_key', _keyCtrl.text.trim());
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('API key saved successfully')));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Settings')),
        body: ListView(
          padding: const EdgeInsets.all(12),
          children: [
            TextField(
              controller: _keyCtrl,
              obscureText: true,
              decoration: const InputDecoration(
                  labelText: 'Gemini API key', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 8),
            ElevatedButton(onPressed: _save, child: const Text('Save')),
            const Divider(height: 32),
            const Text('Connections',
                style: TextStyle(fontWeight: FontWeight.bold)),
            // Structure only for now; each app will be added one by one later
            ...apps.map((a) => ListTile(
                  title: Text(a),
                  trailing: const Text('Coming soon'),
                )),
          ],
        ),
      );
}

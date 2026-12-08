import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_to_text.dart';

import 'chat_store.dart';
import 'glass_ui.dart';
import 'news_service.dart';

// One way of asking Gemini. wait = seconds to wait for the answer to start,
// then we quickly move on to the next option instead of making you wait.
class Cfg {
  final String model;
  final bool search; // use Google Search
  final bool fast; // low thinking
  final int wait;
  final bool code; // let the AI run code for exact math
  const Cfg(this.model, this.search, this.fast, this.wait, {this.code = false});
}

// Other fresh facts (prices, scores, weather, "who is")
bool _needsSearch(String t) =>
    RegExp(r'\b(latest|weather|price|score|stock|stocks|results?|who is|who are|who won)\b',
            caseSensitive: false)
        .hasMatch(t) ||
    RegExp('मौसम|भाव|कीमत|আবহাওয়া|দাম|স্কোর').hasMatch(t);

// Hard math: big numbers or algebra/calculus words. The AI runs real code for these.
bool _needsCalc(String t) =>
    RegExp(r'\d{5,}').hasMatch(t) ||
    RegExp(r'\b(solve|integral|integrate|derivative|differentiate|equation|determinant|matrix|factorize|factorise|prime factors?|limit|simplify|compound interest|probability|permutations?|combinations?)\b',
            caseSensitive: false)
        .hasMatch(t) ||
    RegExp('समीकरण|हल करो|इंटीग्रल|गुणनखंड').hasMatch(t);

// Short, casual messages (like "hii") go to the fastest model
bool _isSimple(String t) =>
    t.length <= 40 &&
    !RegExp(r'[0-9=+*/^%]').hasMatch(t) &&
    !RegExp(r'\b(solve|calculate|integral|derivative|equation|limit|prove|code|program|essay|letter|email)\b',
            caseSensitive: false)
        .hasMatch(t);

List<Cfg> _plan(String text) {
  final news = isNews(text);
  final search = !news && _needsSearch(text);
  final calc = !news && !search && _needsCalc(text);
  final simple = !news && !search && !calc && _isSimple(text);
  final lite = news || simple;
  return [
    // Google Search is free only on Gemini 2.5 models (not on Gemini 3.x)
    if (search) const Cfg('gemini-2.5-flash', true, false, 10),
    if (calc) const Cfg('gemini-flash-latest', false, true, 15, code: true),
    if (lite) const Cfg('gemini-flash-lite-latest', false, true, 5),
    const Cfg('gemini-flash-latest', false, true, 8),
    if (!lite) const Cfg('gemini-flash-lite-latest', false, true, 5),
    const Cfg('gemini-flash-latest', false, false, 15),
  ];
}

const systemPrompt =
    'Your name is SR Agent. You are a smart, friendly personal AI assistant inside a mobile app, '
    'similar to ChatGPT, Gemini or Claude. Help with any everyday topic: '
    'questions, math, writing, translation, summaries, advice, coding and news. '
    'The user may write in English, Hindi or Bengali. '
    'Always reply in the same language and script the user used. '
    'Your replies are shown on a phone and can be read aloud, so use plain text only: '
    'no markdown, no asterisks, no # headings, no tables. '
    'Use simple numbered lines for steps. '
    'Answer directly, without long introductions. '
    'Accuracy matters more than sounding confident: if you are not sure about a fact, say so. '
    'Never invent names, numbers, dates, links or quotes. '
    'If a question needs live or very recent data that you were not given, say you do not have it. '
    'For math problems, solve step by step and verify the answer by '
    'substituting it back before replying. '
    'Be concise by default, but give full detail when the user asks for it, '
    'for example step by step math, long writing or code.';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final p = await SharedPreferences.getInstance();
  darkMode.value = p.getBool('dark') ?? false;
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
        valueListenable: darkMode,
        builder: (_, dark, __) => MaterialApp(
          title: 'SR Agent',
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            useMaterial3: true,
            brightness: dark ? Brightness.dark : Brightness.light,
            colorSchemeSeed: const Color(0xFF5B7CFA),
            scaffoldBackgroundColor: Colors.transparent,
          ),
          // The glass background sits behind every screen
          builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
            value: SystemUiOverlayStyle(
              statusBarColor: Colors.transparent,
              statusBarIconBrightness:
                  dark ? Brightness.light : Brightness.dark,
              systemNavigationBarColor:
                  dark ? const Color(0xFF0B1020) : const Color(0xFFE8F0FF),
              systemNavigationBarIconBrightness:
                  dark ? Brightness.light : Brightness.dark,
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                GlassBackground(dark: dark),
                if (child != null) child,
              ],
            ),
          ),
          home: const ChatScreen(),
        ),
      );
}

class Reply {
  final String text;
  final bool isError;
  final String? info;
  Reply(this.text, this.isError, [this.info]);
}

const _langs = [
  ['English', 'en_IN'],
  ['हिंदी', 'hi_IN'],
  ['বাংলা', 'bn_IN'],
];

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});
  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  // The app always opens with a new, empty chat
  Chat _chat = Chat(id: ChatStore.newId());
  List<Chat> _chats = []; // saved chats shown in the history drawer
  final _ctrl = TextEditingController();
  final _scroll = ScrollController();
  final _speech = SpeechToText();
  final _tts = FlutterTts();
  http.Client _client = http.Client();
  bool _speechReady = false;
  bool _listening = false;
  bool _micSent = false; // ignore late speech results after sending
  bool _loading = false;
  Msg? _bot; // the reply that is being written right now
  Msg? _speaking; // the reply that is being read aloud right now
  // Language used for the microphone (speech to text)
  String _micLocale = 'hi_IN';

  @override
  void initState() {
    super.initState();
    // Open the connection to Google early, so the first message is faster
    _client
        .get(Uri.parse('https://generativelanguage.googleapis.com/'))
        .catchError((_) => http.Response('', 0));
    _tts.setCompletionHandler(() {
      if (mounted && _speaking != null) setState(() => _speaking = null);
    });
    _tts.setErrorHandler((_) {
      if (mounted && _speaking != null) setState(() => _speaking = null);
    });
    SharedPreferences.getInstance().then((p) {
      _micLocale = p.getString('mic_locale') ?? _micLocale;
      if (mounted) setState(() {});
    });
  }

  void _note(String text) => ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
          content: Text(text),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2)));

  // ---------- theme ----------
  Future<void> _toggleTheme() async {
    darkMode.value = !darkMode.value;
    final p = await SharedPreferences.getInstance();
    await p.setBool('dark', darkMode.value);
  }

  // ---------- chats ----------
  Future<void> _refreshChats() async {
    final l = await ChatStore.loadAll();
    if (mounted) setState(() => _chats = l);
  }

  Future<void> _newChat() async {
    if (_loading) return _note('Please wait for the reply to finish.');
    await _stopSpeaking();
    setState(() => _chat = Chat(id: ChatStore.newId()));
  }

  Future<void> _openChat(Chat c) async {
    if (_loading) return _note('Please wait for the reply to finish.');
    Navigator.pop(context); // close the drawer
    if (c.id == _chat.id) return;
    await _stopSpeaking();
    setState(() => _chat = c);
    _scrollDown(jump: true);
  }

  Future<void> _deleteChat(Chat c) async {
    if (_loading && c.id == _chat.id) {
      return _note('Please wait for the reply to finish.');
    }
    final dark = isDark(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor:
            dark ? const Color(0xEE1B2145) : const Color(0xEEFFFFFF),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: const Text('Delete this chat?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    await ChatStore.delete(c.id);
    if (!mounted) return;
    if (c.id == _chat.id) {
      await _stopSpeaking();
      setState(() => _chat = Chat(id: ChatStore.newId()));
    }
    _refreshChats();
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
  // Pick the voice language from the script of the text
  String _ttsLang(String t) {
    if (RegExp(r'[\u0980-\u09FF]').hasMatch(t)) return 'bn-IN';
    if (RegExp(r'[\u0900-\u097F]').hasMatch(t)) return 'hi-IN';
    return 'en-IN';
  }

  String _speakable(String t) => t.replaceAll(RegExp(r'[*#`_]'), '');

  Future<void> _stopSpeaking() async {
    await _tts.stop();
    if (mounted && _speaking != null) setState(() => _speaking = null);
  }

  // Play button under a reply: reads it aloud, press again to stop
  Future<void> _togglePlay(Msg m) async {
    if (identical(_speaking, m)) {
      await _stopSpeaking();
      return;
    }
    await _stopSpeaking();
    setState(() => _speaking = m);
    await _tts.setLanguage(_ttsLang(m.text));
    await _tts.speak(_speakable(m.text));
  }

  Future<void> _copy(Msg m) async {
    await Clipboard.setData(ClipboardData(text: m.text));
    if (mounted) _note('Copied');
  }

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
      setState(() => _listening = false);
      await _speech.stop();
      // wait a moment so the last spoken words are included
      await Future.delayed(const Duration(milliseconds: 350));
      _send();
      return;
    }
    await _stopSpeaking();
    if (!_speechReady) await _initSpeech();
    if (!_speechReady) {
      if (mounted) {
        _note('Microphone is not available. Please allow microphone permission.');
      }
      return;
    }
    _ctrl.clear();
    _micSent = false;
    setState(() => _listening = true);
    _speech.listen(
      localeId: _micLocale,
      listenFor: const Duration(seconds: 60),
      pauseFor: const Duration(seconds: 4),
      onResult: (r) {
        if (_micSent) return;
        setState(() => _ctrl.text = r.recognizedWords);
      },
    );
  }

  void _pickLanguage() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Glass(
            radius: 28,
            blur: 24,
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Microphone language',
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: fgOf(ctx))),
                const SizedBox(height: 12),
                for (final l in _langs)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Pop(
                      onTap: () async {
                        Navigator.pop(ctx);
                        setState(() => _micLocale = l[1]);
                        final p = await SharedPreferences.getInstance();
                        await p.setString('mic_locale', l[1]);
                      },
                      child: GlassBox(
                        highlight: _micLocale == l[1],
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(l[0],
                                  style: TextStyle(
                                      fontSize: 16, color: fgOf(ctx))),
                            ),
                            if (_micLocale == l[1])
                              Icon(Icons.check_rounded, color: fgOf(ctx)),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ---------- sending ----------
  Future<void> _send() async {
    final text = _ctrl.text.trim();
    if (text.isEmpty || _loading) return;
    _ctrl.clear();
    _micSent = true;
    await _stopSpeaking();
    final chat = _chat;
    if (chat.title == kNewChatTitle) {
      chat.title = text.length > 40 ? '${text.substring(0, 40)}...' : text;
    }
    setState(() {
      chat.msgs.add(Msg(text, true));
      _loading = true;
      _bot = null;
    });
    _scrollDown();

    final r = await _askGemini(chat, text, (t) {
      if (!mounted) return;
      setState(() {
        if (_bot == null) {
          _bot = Msg(t, false);
          chat.msgs.add(_bot!);
        } else {
          _bot!.text = t;
        }
      });
      _scrollDown(jump: true);
    });

    setState(() {
      if (r.isError) {
        chat.msgs.add(Msg(r.text, false, isError: true));
      } else if (_bot != null) {
        _bot!.text = r.text;
        _bot!.info = r.info;
      } else {
        chat.msgs.add(Msg(r.text, false, info: r.info));
      }
      _bot = null;
      _loading = false;
    });
    _scrollDown();
    chat.updated = DateTime.now().millisecondsSinceEpoch;
    ChatStore.save(chat);
    // The reply is not read aloud automatically: use the play button.
  }

  // Last 20 messages, without error messages, alternating user/model
  List<Map<String, dynamic>> _context(Chat chat) {
    final ok = chat.msgs.where((m) => !m.isError).toList();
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

  String _buildBody(Cfg c, List<Map<String, dynamic>> hist, String extra) {
    // The AI has no clock, so we tell it the current date and time
    final now = DateTime.now();
    var prompt = '$systemPrompt '
        'Current local date and time of the user: $now '
        '(${now.timeZoneName}, UTC offset ${now.timeZoneOffset}).';
    if (c.search) {
      prompt += ' For recent facts, use Google Search.';
    }
    if (c.code) {
      prompt += ' For exact calculations, write and run code, then explain the result in plain text.';
    }
    if (extra.isNotEmpty) prompt += ' $extra';
    return jsonEncode({
      'systemInstruction': {
        'parts': [
          {'text': prompt}
        ]
      },
      if (c.search)
        'tools': [
          {'google_search': {}}
        ]
      else if (c.code)
        'tools': [
          {'code_execution': {}}
        ],
      if (c.fast)
        'generationConfig': {
          'thinkingConfig': {'thinkingLevel': 'low'}
        },
      'contents': hist,
    });
  }

  // Streams the answer: onText gets the text written so far
  Future<Reply> _askGemini(
      Chat chat, String userText, void Function(String) onText) async {
    final prefs = await SharedPreferences.getInstance();
    final key = (prefs.getString('api_key') ?? '').trim();
    if (key.isEmpty) {
      return Reply('Please add your Gemini API key in Settings first.', true);
    }

    final hist = _context(chat);
    final sw = Stopwatch()..start();
    // For news questions: today's headlines (last 24 hours), free
    final extra =
        isNews(userText) ? await headlinesContext(_client, userText) : '';
    int? firstMs;
    var tries = 0;
    String firstError = '';

    // Small caption under the reply: which model, and how fast
    String info(Cfg c) {
      final name =
          c.model.replaceFirst('gemini-', '').replaceFirst('-latest', '');
      final first =
          ((firstMs ?? sw.elapsedMilliseconds) / 1000).toStringAsFixed(1);
      final total = (sw.elapsedMilliseconds / 1000).toStringAsFixed(1);
      final tags = '${c.search ? '+search' : ''}${c.code ? '+calc' : ''}';
      return '$name$tags · first ${first}s · total ${total}s${tries > 1 ? ' · try $tries' : ''}${extra.startsWith('Latest') ? ' · news' : ''}';
    }

    for (final c in _plan(userText)) {
      tries++;
      var full = '';
      try {
        final req = http.Request(
            'POST',
            Uri.parse(
                'https://generativelanguage.googleapis.com/v1beta/models/${c.model}:streamGenerateContent?alt=sse&key=$key'));
        req.headers['Content-Type'] = 'application/json';
        req.body = _buildBody(c, hist, extra);
        // If Google does not start answering in time, try the next option
        final res = await _client.send(req).timeout(Duration(seconds: c.wait));

        if (res.statusCode != 200) {
          final raw = await res.stream.bytesToString();
          var msg = raw;
          try {
            msg = jsonDecode(raw)['error']?['message'] ?? raw;
          } catch (_) {}
          if (firstError.isEmpty) {
            firstError = 'Error ${res.statusCode}: $msg';
          }
          continue; // next option
        }

        var buffer = '';
        await for (final chunk in res.stream
            .transform(utf8.decoder)
            .timeout(const Duration(seconds: 25))) {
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
                    firstMs ??= sw.elapsedMilliseconds;
                    full += t;
                    onText(full);
                  }
                }
              }
            }
          }
        }
        if (full.trim().isNotEmpty) return Reply(full.trim(), false, info(c));
        if (firstError.isEmpty) {
          firstError =
              'The AI did not return an answer (it may have been blocked). Try rephrasing.';
        }
      } catch (e) {
        // Drop the stuck connection and open a fresh one
        _client.close();
        _client = http.Client();
        // Connection dropped after some text: keep what we already have
        if (full.trim().isNotEmpty) return Reply(full.trim(), false, info(c));
        if (firstError.isEmpty) {
          firstError = e is TimeoutException
              ? 'Google is busy right now (no answer in time). Please try again.'
              : 'Error: $e';
        }
      }
    }
    return Reply(firstError, true);
  }

  // ---------- screen ----------
  Widget _header(bool dark) => SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
          child: Glass(
            radius: 26,
            blur: 20,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
            child: Row(
              children: [
                GlassIconButton(
                  icon: Icons.menu_rounded,
                  tip: 'Chat history',
                  onTap: () => _scaffoldKey.currentState?.openDrawer(),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('SR Agent',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: fgOf(context))),
                ),
                GlassIconButton(
                    icon: Icons.add_comment_outlined,
                    tip: 'New chat',
                    onTap: _newChat),
                const SizedBox(width: 4),
                GlassIconButton(
                    icon: Icons.language_rounded,
                    tip: 'Microphone language',
                    onTap: _pickLanguage),
                const SizedBox(width: 4),
                GlassIconButton(
                  icon: Icons.settings_outlined,
                  tip: 'Settings',
                  onTap: () => Navigator.push(context,
                      MaterialPageRoute(builder: (_) => const SettingsScreen())),
                ),
                const SizedBox(width: 6),
                ThemePill(dark: dark, onTap: _toggleTheme),
              ],
            ),
          ),
        ),
      );

  Widget _item(Msg m) {
    final fg = fgOf(context);
    // Copy and Play buttons appear under a finished reply
    final showActions = !m.mine && !m.isError && !identical(m, _bot);
    final playing = identical(_speaking, m);
    final tint = m.isError
        ? const Color(0xFFFF6B6B)
        : m.mine
            ? const Color(0xFF6C8CFF)
            : null;
    return Column(
      crossAxisAlignment:
          m.mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        Align(
          alignment: m.mine ? Alignment.centerRight : Alignment.centerLeft,
          child: ConstrainedBox(
            constraints: BoxConstraints(
                maxWidth: MediaQuery.of(context).size.width * 0.86),
            child: GlassBox(
              tint: tint,
              child: SelectableText(m.text,
                  style: TextStyle(color: fg, fontSize: 15.5, height: 1.35)),
            ),
          ),
        ),
        if (showActions)
          Padding(
            padding: const EdgeInsets.only(top: 6, left: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                GlassIconButton(
                    icon: Icons.copy_rounded,
                    size: 30,
                    tip: 'Copy',
                    onTap: () => _copy(m)),
                const SizedBox(width: 8),
                GlassIconButton(
                    icon: playing
                        ? Icons.stop_rounded
                        : Icons.volume_up_rounded,
                    size: 30,
                    tip: playing ? 'Stop' : 'Listen',
                    onTap: () => _togglePlay(m)),
                if (m.info != null)
                  Flexible(
                    child: Padding(
                      padding: const EdgeInsets.only(left: 10),
                      child: Text(m.info!,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 11, color: fg.withAlpha(130))),
                    ),
                  ),
              ],
            ),
          ),
        const SizedBox(height: 8),
      ],
    );
  }

  Widget _emptyState() {
    final fg = fgOf(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          GlassBox(
            radius: 40,
            padding: const EdgeInsets.all(20),
            highlight: true,
            child: Icon(Icons.auto_awesome_rounded, size: 34, color: fg),
          ),
          const SizedBox(height: 16),
          Text('How can I help you today?',
              style: TextStyle(
                  fontSize: 19, fontWeight: FontWeight.w600, color: fg)),
        ],
      ),
    );
  }

  Widget _inputBar() {
    final fg = fgOf(context);
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
        child: Glass(
          radius: 30,
          blur: 20,
          padding: const EdgeInsets.fromLTRB(6, 5, 6, 5),
          child: Row(
            children: [
              GlassIconButton(
                icon: _listening ? Icons.stop_rounded : Icons.mic_rounded,
                size: 40,
                color: _listening ? const Color(0xFFFF5252) : null,
                tip: 'Speak',
                onTap: _toggleMic,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: TextField(
                  controller: _ctrl,
                  minLines: 1,
                  maxLines: 4,
                  keyboardType: TextInputType.multiline,
                  textInputAction: TextInputAction.send,
                  style: TextStyle(color: fg, fontSize: 16),
                  cursorColor: fg,
                  decoration: InputDecoration(
                    hintText: 'Speak or type...',
                    hintStyle: TextStyle(color: fg.withAlpha(130)),
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
                  ),
                  onSubmitted: (_) => _send(),
                ),
              ),
              const SizedBox(width: 6),
              Pop(
                onTap: _send,
                child: Opacity(
                  opacity: _loading ? 0.5 : 1,
                  child: Container(
                    width: 40,
                    height: 40,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                          colors: [Color(0xFF6C8CFF), Color(0xFF8E5CFF)]),
                    ),
                    child: const Icon(Icons.arrow_upward_rounded,
                        color: Colors.white, size: 22),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _drawer() {
    final fg = fgOf(context);
    return Drawer(
      backgroundColor: Colors.transparent,
      elevation: 0,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Glass(
            radius: 28,
            blur: 24,
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                Pop(
                  onTap: () {
                    if (_loading) {
                      return _note('Please wait for the reply to finish.');
                    }
                    Navigator.pop(context);
                    _newChat();
                  },
                  child: GlassBox(
                    highlight: true,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 12),
                    child: Row(
                      children: [
                        Icon(Icons.add_rounded, color: fg),
                        const SizedBox(width: 10),
                        Text('New chat',
                            style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                                color: fg)),
                      ],
                    ),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(4, 16, 4, 8),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text('Chat history',
                        style: TextStyle(fontWeight: FontWeight.w700)),
                  ),
                ),
                Expanded(
                  child: _chats.isEmpty
                      ? Center(
                          child: Text('No chats yet',
                              style: TextStyle(color: fg.withAlpha(150))))
                      : ListView(
                          padding: EdgeInsets.zero,
                          children: _chats.map((c) {
                            final d =
                                DateTime.fromMillisecondsSinceEpoch(c.updated);
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Pop(
                                onTap: () => _openChat(c),
                                child: GlassBox(
                                  highlight: c.id == _chat.id,
                                  padding: const EdgeInsets.fromLTRB(
                                      14, 8, 6, 8),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(c.title,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                    fontSize: 15,
                                                    fontWeight: FontWeight.w600,
                                                    color: fg)),
                                            Text(
                                                '${d.day}/${d.month}/${d.year}',
                                                style: TextStyle(
                                                    fontSize: 12,
                                                    color: fg.withAlpha(150))),
                                          ],
                                        ),
                                      ),
                                      GlassIconButton(
                                        icon: Icons.delete_outline_rounded,
                                        size: 32,
                                        onTap: () => _deleteChat(c),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dark = isDark(context);
    final typing = _loading && _bot == null;
    final msgs = _chat.msgs;
    return Scaffold(
      key: _scaffoldKey,
      backgroundColor: Colors.transparent,
      drawer: _drawer(),
      onDrawerChanged: (open) {
        if (open) _refreshChats();
      },
      body: Column(
        children: [
          _header(dark),
          Expanded(
            child: msgs.isEmpty && !_loading
                ? _emptyState()
                : ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
                    itemCount: msgs.length + (typing ? 1 : 0),
                    itemBuilder: (_, i) {
                      if (i == msgs.length) {
                        return const Align(
                          alignment: Alignment.centerLeft,
                          child: GlassBox(child: TypingDots()),
                        );
                      }
                      return _item(msgs[i]);
                    },
                  ),
          ),
          _inputBar(),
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
  final apps = const {
    'Gmail': Icons.mail_outline_rounded,
    'WhatsApp': Icons.chat_bubble_outline_rounded,
    'Instagram': Icons.camera_alt_outlined,
    'Facebook': Icons.groups_outlined,
    'YouTube': Icons.play_circle_outline_rounded,
    'Gallery': Icons.photo_library_outlined,
  };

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
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('API key saved successfully'),
          behavior: SnackBarBehavior.floating));
    }
  }

  @override
  Widget build(BuildContext context) {
    final fg = fgOf(context);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Column(
        children: [
          SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
              child: Glass(
                radius: 26,
                blur: 20,
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                child: Row(
                  children: [
                    GlassIconButton(
                      icon: Icons.arrow_back_rounded,
                      tip: 'Back',
                      onTap: () => Navigator.pop(context),
                    ),
                    const SizedBox(width: 10),
                    Text('Settings',
                        style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: fg)),
                  ],
                ),
              ),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 20),
              children: [
                Glass(
                  radius: 24,
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Gemini API key',
                          style: TextStyle(
                              fontWeight: FontWeight.w700, color: fg)),
                      const SizedBox(height: 10),
                      GlassBox(
                        radius: 16,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: TextField(
                          controller: _keyCtrl,
                          obscureText: true,
                          style: TextStyle(color: fg),
                          cursorColor: fg,
                          decoration: InputDecoration(
                            hintText: 'Paste your key here',
                            hintStyle: TextStyle(color: fg.withAlpha(130)),
                            border: InputBorder.none,
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Pop(
                        onTap: _save,
                        child: Container(
                          height: 46,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(23),
                            gradient: const LinearGradient(colors: [
                              Color(0xFF6C8CFF),
                              Color(0xFF8E5CFF)
                            ]),
                          ),
                          child: const Text('Save',
                              style: TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 16)),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Glass(
                  radius: 24,
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Connections',
                          style: TextStyle(
                              fontWeight: FontWeight.w700, color: fg)),
                      const SizedBox(height: 10),
                      // Structure only for now; each app will be added one by one later
                      for (final e in apps.entries)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: GlassBox(
                            radius: 16,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 12),
                            child: Row(
                              children: [
                                Icon(e.value, color: fg, size: 22),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(e.key,
                                      style:
                                          TextStyle(fontSize: 15, color: fg)),
                                ),
                                Text('Coming soon',
                                    style: TextStyle(
                                        fontSize: 12,
                                        color: fg.withAlpha(150))),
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
        ],
      ),
    );
  }
}

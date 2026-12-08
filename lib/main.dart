import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_to_text.dart';

import 'chat_store.dart';

// One way of asking Gemini. wait = seconds to wait for the answer to start,
// then we quickly move on to the next option instead of making you wait.
class Cfg {
  final String model;
  final bool search; // use Google Search
  final bool fast; // low thinking
  final int wait;
  const Cfg(this.model, this.search, this.fast, this.wait);
}

// News questions: we fetch today's headlines ourselves (free) and give them to the AI
bool _isNews(String t) =>
    RegExp(r'\b(news|headlines?|breaking)\b', caseSensitive: false)
        .hasMatch(t) ||
    RegExp('खबर|ख़बर|समाचार|न्यूज़|न्यूज|ब्रेकिंग|খবর|সংবাদ|নিউজ|khabar|samachar',
            caseSensitive: false)
        .hasMatch(t);

// Other fresh facts (prices, scores, weather, "who is")
bool _needsSearch(String t) =>
    RegExp(r'\b(latest|weather|price|score|stock|stocks|results?|who is|who are|who won)\b',
            caseSensitive: false)
        .hasMatch(t) ||
    RegExp('मौसम|भाव|कीमत|আবহাওয়া|দাম|স্কোর').hasMatch(t);

// Short, casual messages (like "hii") go to the fastest model
bool _isSimple(String t) =>
    t.length <= 40 &&
    !RegExp(r'[0-9=+*/^%]').hasMatch(t) &&
    !RegExp(r'\b(solve|calculate|integral|derivative|equation|limit|prove|code|program|essay|letter|email)\b',
            caseSensitive: false)
        .hasMatch(t);

List<Cfg> _plan(String text) {
  final news = _isNews(text);
  final search = !news && _needsSearch(text);
  final simple = !news && !search && _isSimple(text);
  return [
    // Google Search is free only on Gemini 2.5 models (not on Gemini 3.x)
    if (search) const Cfg('gemini-2.5-flash', true, false, 10),
    if (simple) const Cfg('gemini-flash-lite-latest', false, true, 5),
    const Cfg('gemini-flash-latest', false, true, 8),
    if (!simple) const Cfg('gemini-flash-lite-latest', false, true, 5),
    const Cfg('gemini-flash-latest', false, false, 15),
  ];
}

const systemPrompt =
    'You are a smart, friendly personal AI assistant inside a mobile app, '
    'similar to ChatGPT, Gemini or Claude. Help with any everyday topic: '
    'questions, math, writing, translation, summaries, advice, coding and news. '
    'The user may write in English, Hindi or Bengali. '
    'Always reply in the same language and script the user used. '
    'Your replies are shown on a phone and can be read aloud, so use plain text only: '
    'no markdown, no asterisks, no # headings, no tables. '
    'Use simple numbered lines for steps. '
    'Answer directly, without long introductions. '
    'For math problems, solve step by step and verify the answer by '
    'substituting it back before replying. '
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

class Reply {
  final String text;
  final bool isError;
  final String? info;
  Reply(this.text, this.isError, [this.info]);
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

  // ---------- chats ----------
  Future<void> _refreshChats() async {
    final l = await ChatStore.loadAll();
    if (mounted) setState(() => _chats = l);
  }

  void _busyNote() => ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Please wait for the reply to finish.')));

  Future<void> _newChat() async {
    if (_loading) return _busyNote();
    await _stopSpeaking();
    setState(() => _chat = Chat(id: ChatStore.newId()));
  }

  Future<void> _openChat(Chat c) async {
    if (_loading) return _busyNote();
    Navigator.pop(context); // close the drawer
    if (c.id == _chat.id) return;
    await _stopSpeaking();
    setState(() => _chat = c);
    _scrollDown(jump: true);
  }

  Future<void> _deleteChat(Chat c) async {
    if (_loading && c.id == _chat.id) return _busyNote();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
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
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Copied'), duration: Duration(seconds: 1)));
    }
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
      await _speech.stop();
      setState(() => _listening = false);
      _send();
      return;
    }
    await _stopSpeaking();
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
        ],
      if (c.fast)
        'generationConfig': {
          'thinkingConfig': {'thinkingLevel': 'low'}
        },
      'contents': hist,
    });
  }

  String _unxml(String s) => s
      .replaceAll('<![CDATA[', '')
      .replaceAll(']]>', '')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&apos;', "'")
      .replaceAll('&amp;', '&')
      .trim();

  // Top headlines from the free Google News feed, in the user's language
  Future<String> _headlinesContext(String text) async {
    const failed =
        'Live news could not be loaded right now. Tell the user this briefly and suggest trying again in a minute.';
    var hl = 'en-IN';
    var ceid = 'IN:en';
    if (RegExp(r'[\u0980-\u09FF]').hasMatch(text)) {
      hl = 'bn';
      ceid = 'IN:bn';
    } else if (RegExp(r'[\u0900-\u097F]').hasMatch(text) ||
        RegExp(r'hindi|khabar|samachar', caseSensitive: false).hasMatch(text)) {
      hl = 'hi';
      ceid = 'IN:hi';
    }
    try {
      final res = await _client
          .get(Uri.parse('https://news.google.com/rss?hl=$hl&gl=IN&ceid=$ceid'))
          .timeout(const Duration(seconds: 5));
      if (res.statusCode != 200) return failed;
      final xml = utf8.decode(res.bodyBytes, allowMalformed: true);
      final titles = RegExp(r'<item>.*?<title>(.*?)</title>', dotAll: true)
          .allMatches(xml)
          .map((m) => _unxml(m.group(1)!))
          .where((t) => t.isNotEmpty)
          .take(12)
          .toList();
      if (titles.isEmpty) return failed;
      final list = [for (var i = 0; i < titles.length; i++) '${i + 1}. ${titles[i]}']
          .join(' ');
      return 'Latest top news headlines from Google News, fetched just now: $list '
          'Use only these headlines to answer the news question, in the language the user asked for. '
          'Do not invent details beyond the headlines. You may group or summarize them.';
    } catch (_) {
      return failed;
    }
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
    // For news questions, fetch today's headlines (free) and give them to the AI
    final extra = _isNews(userText) ? await _headlinesContext(userText) : '';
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
      return '$name${c.search ? '+search' : ''} · first ${first}s · total ${total}s${tries > 1 ? ' · try $tries' : ''}${extra.startsWith('Latest') ? ' · news' : ''}';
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
            .timeout(const Duration(seconds: 20))) {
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

  Widget _actionButton(IconData icon, String tip, VoidCallback onTap) =>
      IconButton(
        icon: Icon(icon),
        iconSize: 20,
        color: Colors.blueGrey,
        tooltip: tip,
        visualDensity: VisualDensity.compact,
        onPressed: onTap,
      );

  Widget _item(Msg m) {
    // Copy and Play buttons appear under a finished reply
    final showActions = !m.mine && !m.isError && !identical(m, _bot);
    final playing = identical(_speaking, m);
    return Column(
      crossAxisAlignment:
          m.mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        _bubble(SelectableText(m.text), mine: m.mine, error: m.isError),
        if (showActions)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _actionButton(Icons.copy_outlined, 'Copy', () => _copy(m)),
              _actionButton(
                  playing
                      ? Icons.stop_circle_outlined
                      : Icons.volume_up_outlined,
                  playing ? 'Stop' : 'Listen',
                  () => _togglePlay(m)),
              if (m.info != null)
                Flexible(
                  child: Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: Text(m.info!,
                        overflow: TextOverflow.ellipsis,
                        style:
                            const TextStyle(fontSize: 11, color: Colors.grey)),
                  ),
                ),
            ],
          ),
      ],
    );
  }

  Widget _drawer() => Drawer(
        child: SafeArea(
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.add),
                title: const Text('New chat'),
                onTap: () {
                  if (_loading) return _busyNote();
                  Navigator.pop(context);
                  _newChat();
                },
              ),
              const Divider(height: 1),
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text('Chat history',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                ),
              ),
              Expanded(
                child: _chats.isEmpty
                    ? const Center(child: Text('No chats yet'))
                    : ListView(
                        children: _chats.map((c) {
                          final d =
                              DateTime.fromMillisecondsSinceEpoch(c.updated);
                          return ListTile(
                            selected: c.id == _chat.id,
                            title: Text(c.title,
                                maxLines: 1, overflow: TextOverflow.ellipsis),
                            subtitle: Text('${d.day}/${d.month}/${d.year}'),
                            onTap: () => _openChat(c),
                            trailing: IconButton(
                              icon: const Icon(Icons.delete_outline),
                              onPressed: () => _deleteChat(c),
                            ),
                          );
                        }).toList(),
                      ),
              ),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final typing = _loading && _bot == null;
    final msgs = _chat.msgs;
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
      drawer: _drawer(),
      onDrawerChanged: (open) {
        if (open) _refreshChats();
      },
      body: Column(
        children: [
          Expanded(
            child: msgs.isEmpty && !_loading
                ? const Center(
                    child: Text('How can I help you today?',
                        style: TextStyle(fontSize: 18, color: Colors.blueGrey)),
                  )
                : ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.all(12),
                    itemCount: msgs.length + (typing ? 1 : 0),
                    itemBuilder: (_, i) {
                      if (i == msgs.length) {
                        return _bubble(const TypingDots(), mine: false);
                      }
                      return _item(msgs[i]);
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

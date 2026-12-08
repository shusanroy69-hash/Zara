import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_to_text.dart';

// Change the model name here only if needed
const geminiModels = ['gemini-flash-latest', 'gemini-flash-lite-latest'];

const systemPrompt =
    'You are a helpful personal assistant inside a mobile app. '
    'The user may write in English, Hindi or Bengali. '
    'Always reply in the same language and script the user used. '
    'Keep answers short and clear, because they will be read aloud.';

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
  final String text;
  final bool mine;
  Msg(this.text, this.mine);
}

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});
  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final List<Msg> _msgs = [];
  final _ctrl = TextEditingController();
  final _speech = SpeechToText();
  final _tts = FlutterTts();
  bool _listening = false;
  bool _loading = false;
  // Language used for the microphone (speech to text)
  String _micLocale = 'hi_IN';

  // Pick the voice language from the script of the reply
  String _ttsLang(String t) {
    if (RegExp(r'[\u0980-\u09FF]').hasMatch(t)) return 'bn-IN';
    if (RegExp(r'[\u0900-\u097F]').hasMatch(t)) return 'hi-IN';
    return 'en-IN';
  }

  Future<void> _toggleMic() async {
    if (_listening) {
      await _speech.stop();
      setState(() => _listening = false);
      if (_ctrl.text.trim().isNotEmpty) _send();
      return;
    }
    final ok = await _speech.initialize();
    if (!ok) return;
    setState(() => _listening = true);
    _speech.listen(
      localeId: _micLocale,
      onResult: (r) => setState(() => _ctrl.text = r.recognizedWords),
    );
  }

  Future<void> _send() async {
    final text = _ctrl.text.trim();
    if (text.isEmpty || _loading) return;
    _ctrl.clear();
    setState(() {
      _msgs.add(Msg(text, true));
      _loading = true;
    });
    final reply = await _askGemini();
    setState(() {
      _msgs.add(Msg(reply, false));
      _loading = false;
    });
    await _tts.setLanguage(_ttsLang(reply));
    _tts.speak(reply);
  }

  Future<String> _askGemini() async {
    final prefs = await SharedPreferences.getInstance();
    final key = (prefs.getString('api_key') ?? '').trim();
    if (key.isEmpty) return 'Please add your Gemini API key in Settings first.';

    final body = jsonEncode({
      'systemInstruction': {
        'parts': [
          {'text': systemPrompt}
        ]
      },
      'contents': _msgs
          .map((m) => {
                'role': m.mine ? 'user' : 'model',
                'parts': [
                  {'text': m.text}
                ]
              })
          .toList(),
    });

    String firstError = '';
    // Try each model; retry a few times when Google is busy (503/429/500)
    for (final model in geminiModels) {
      for (var attempt = 0; attempt < 3; attempt++) {
        try {
          final res = await http.post(
            Uri.parse(
                'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=$key'),
            headers: {'Content-Type': 'application/json'},
            body: body,
          );
          final data = jsonDecode(res.body);
          if (res.statusCode == 200) {
            return data['candidates'][0]['content']['parts'][0]['text'];
          }
          final msg = data['error']?['message'] ?? res.body;
          if (firstError.isEmpty) firstError = 'Error ${res.statusCode}: $msg';
          final busy = res.statusCode == 503 ||
              res.statusCode == 429 ||
              res.statusCode == 500;
          if (!busy) break; // other errors: go to the next model
          await Future.delayed(Duration(seconds: 2 * (attempt + 1)));
        } catch (e) {
          if (firstError.isEmpty) firstError = 'Error: $e';
          break;
        }
      }
    }
    return firstError;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('My Agent'),
          actions: [
            PopupMenuButton<String>(
              icon: const Icon(Icons.language),
              tooltip: 'Microphone language',
              initialValue: _micLocale,
              onSelected: (v) => setState(() => _micLocale = v),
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
                padding: const EdgeInsets.all(12),
                itemCount: _msgs.length,
                itemBuilder: (_, i) {
                  final m = _msgs[i];
                  return Align(
                    alignment:
                        m.mine ? Alignment.centerRight : Alignment.centerLeft,
                    child: Container(
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      padding: const EdgeInsets.all(10),
                      constraints: BoxConstraints(
                          maxWidth: MediaQuery.of(context).size.width * 0.8),
                      decoration: BoxDecoration(
                        color: m.mine
                            ? Colors.blueGrey.shade100
                            : Colors.grey.shade200,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(m.text),
                    ),
                  );
                },
              ),
            ),
            if (_loading) const LinearProgressIndicator(),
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

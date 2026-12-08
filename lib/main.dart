import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_to_text.dart';

// मॉडल का नाम बदलना हो तो सिर्फ़ यहीं बदलें
const geminiModel = 'gemini-2.0-flash';

void main() => runApp(const MyApp());

class MyApp extends StatelessWidget {
  const MyApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'मेरा एजेंट',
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

  @override
  void initState() {
    super.initState();
    _tts.setLanguage('hi-IN');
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
      localeId: 'hi_IN',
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
    _tts.speak(reply);
  }

  Future<String> _askGemini() async {
    final prefs = await SharedPreferences.getInstance();
    final key = prefs.getString('api_key') ?? '';
    if (key.isEmpty) return 'पहले सेटिंग्स में Gemini API key डालें।';
    try {
      final res = await http.post(
        Uri.parse(
            'https://generativelanguage.googleapis.com/v1beta/models/$geminiModel:generateContent?key=$key'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'contents': _msgs
              .map((m) => {
                    'role': m.mine ? 'user' : 'model',
                    'parts': [
                      {'text': m.text}
                    ]
                  })
              .toList(),
        }),
      );
      final data = jsonDecode(res.body);
      return data['candidates'][0]['content']['parts'][0]['text'];
    } catch (e) {
      return 'कुछ गड़बड़ हुई। इंटरनेट या API key चेक करें।';
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('मेरा एजेंट'),
          actions: [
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
                        color: m.mine ? Colors.blueGrey.shade100 : Colors.grey.shade200,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(m.text),
                    ),
                  );
                },
              ),
            ),
            if (_loading) const LinearProgressIndicator(),
            Padding(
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
                          hintText: 'बोलें या लिखें...',
                          border: OutlineInputBorder()),
                      onSubmitted: (_) => _send(),
                    ),
                  ),
                  IconButton(icon: const Icon(Icons.send), onPressed: _send),
                ],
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
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('सेव हो गया')));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('सेटिंग्स')),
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
            ElevatedButton(onPressed: _save, child: const Text('सेव करें')),
            const Divider(height: 32),
            const Text('कनेक्शन', style: TextStyle(fontWeight: FontWeight.bold)),
            // अभी सिर्फ़ ढांचा है, हर ऐप बाद में एक-एक करके जोड़ेंगे
            ...apps.map((a) => ListTile(
                  title: Text(a),
                  trailing: const Text('जल्द'),
                )),
          ],
        ),
      );
}

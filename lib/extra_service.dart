import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'attachment_pipeline.dart';
import 'config.dart';
import 'device_service.dart';
import 'gmail_service.dart';

// Google Calendar, Google Tasks, Google Drive, YouTube (same Google login as Gmail) and Telegram.
// Everything runs on the backend; the phone only sends the message and shows the steps.
class ExtraService {
  static const List<String> google = ['calendar', 'tasks', 'drive', 'youtube'];

  // The user's own on/off switches (Settings).
  static final Map<String, bool> _on = {};

  // Telegram state (from the backend).
  static bool tgConfigured = false;
  static bool tgLinked = false;
  static String tgName = '';

  // The connectors used by the last answer (so a short follow-up goes to the same place).
  static List<String> lastFeatures = [];

  static Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      for (final f in [...google, 'telegram']) {
        _on[f] = p.getBool('ex_$f') ?? false;
      }
    } catch (_) {}
  }

  static bool switchedOn(String f) => _on[f] == true;

  static Future<void> setSwitch(String f, bool v) async {
    _on[f] = v;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool('ex_$f', v);
    } catch (_) {}
  }

  // The user turned it on AND the login really has the permission.
  static bool enabled(String f) {
    if (!switchedOn(f)) return false;
    if (f == 'telegram') return tgLinked;
    return GmailService.connected && GmailService.google[f] == true;
  }

  static bool get anyEnabled => [...google, 'telegram'].any(enabled);

  // ---------- which connectors a message is about ----------

  static final Map<String, RegExp> _words = {
    'calendar': RegExp(
      r'calendar|event|meeting|appointment|schedule|agenda|कैलेंडर|कैलेण्डर|इवेंट|मीटिंग|अपॉइंटमेंट|क्यालेंडर|ক্যালেন্ডার|মিটিং',
      caseSensitive: false,
    ),
    'tasks': RegExp(
      r'\btasks?\b|to-?do|todo|टास्क|टू-?डू|টাস্ক',
      caseSensitive: false,
    ),
    'drive': RegExp(r'\bdrive\b|google doc|gdoc|ड्राइव|ডাইভ|\bsheets?\b|spreadsheet|शीट|expense|kharch|खर्च|hisaa?b|हिसाब|\bnotes?\b|नोट(?!िफ)', caseSensitive: false),
    'youtube': RegExp(
      r'youtube|you tube|यूट्यूब|यू ट्यूब|यूट्युब|playlist|प्लेलिस्ट|subscriptions?|ইউটিউব',
      caseSensitive: false,
    ),
    'telegram': RegExp(r'telegram|टेलीग्राम|टेलिग्राम|টেলিগ্রাম', caseSensitive: false),
  };

  static final RegExp _remind = RegExp(r'remind|reminder|याद दिला|रिमाइंडर', caseSensitive: false);

  // Connectors to ask for this message (empty = not for them).
  static List<String> featuresFor(String text, {bool followUp = false}) {
    final out = <String>[];
    final googleCal = DeviceService.explicitGoogleCalendar(text);

    for (final f in [...google, 'telegram']) {
      if (!enabled(f)) continue;
      var hit = _words[f]!.hasMatch(text);

      if (f == 'calendar') {
        // The phone's own calendar is the default when it is connected.
        if (hit && DeviceService.pcalOn && !googleCal) hit = false;
      }
      if (f == 'tasks' && !hit && _remind.hasMatch(text) && !DeviceService.pcalOn) hit = true;

      if (hit) out.add(f);
    }

    if (out.isEmpty && followUp && text.length <= 220) {
      for (final f in lastFeatures) {
        if (enabled(f)) out.add(f);
      }
    }
    return out;
  }

  // ---------- talking to the backend ----------

  static Future<Map<String, String>> _headers() async {
    var token = '';
    try {
      token = await AttachmentPipeline.accessToken();
    } catch (_) {
      token = '';
    }
    return {
      'content-type': 'application/json',
      if (token.isNotEmpty) 'authorization': 'Bearer $token',
    };
  }

  static GmailReply _fromMap(Object? j) {
    if (j is! Map) return const GmailReply(text: 'The answer was not understood.', isError: true);
    if (j['fallback'] == true) return const GmailReply(fallback: true);
    if (j['error'] != null) {
      return GmailReply(text: j['error'].toString(), isError: true);
    }
    return GmailReply(
      text: (j['reply'] ?? '').toString(),
      pending: j['pending'] is Map ? Map<String, dynamic>.from(j['pending'] as Map) : null,
    );
  }

  // More songs for the in-app player's Next button.
  static Future<List<Map<String, String>>> ytQueue(String q, List<String> exclude) async {
    try {
      final r = await http
          .post(
            Uri.parse('$backendUrl/extras/ytqueue'),
            headers: await _headers(),
            body: jsonEncode({'q': q, 'exclude': exclude}),
          )
          .timeout(const Duration(seconds: 20));
      if (r.statusCode != 200) return [];
      final j = jsonDecode(r.body);
      final l = (j is Map && j['items'] is List) ? j['items'] as List : [];
      final out = <Map<String, String>>[];
      for (final x in l) {
        if (x is Map && (x['id'] ?? '').toString().isNotEmpty) {
          out.add({'id': x['id'].toString(), 'title': (x['title'] ?? '').toString()});
        }
      }
      return out;
    } catch (_) {
      return [];
    }
  }

  static Future<GmailReply> ask(String text, List<Map<String, String>> history, List<String> features) async {
    try {
      final r = await http
          .post(
            Uri.parse('$backendUrl/extras/ask'),
            headers: await _headers(),
            body: jsonEncode({'text': text, 'history': history, 'features': features}),
          )
          .timeout(const Duration(seconds: 120));
      if (r.statusCode == 401) return const GmailReply(text: 'Please sign in again.', isError: true);
      return _fromMap(jsonDecode(r.body));
    } catch (_) {
      return const GmailReply(text: 'Could not reach the backend right now. Please try again.', isError: true);
    }
  }

  // The Stop button: closes the running request (and makes sure it is not sent again).
  static http.Client? _liveClient;
  static bool _cancelled = false;

  static void cancel() {
    _cancelled = true;
    _liveClient?.close();
  }

  // Same as ask(), but the backend reports each step while it works (for the live preview).
  static Future<GmailReply> askLive(
    String text,
    List<Map<String, String>> history,
    List<String> features, {
    required void Function(String step, Map<String, dynamic>? data) onStep,
  }) async {
    final client = http.Client();
    _liveClient = client;
    _cancelled = false;
    var gotEvent = false;

    try {
      final req = http.Request('POST', Uri.parse('$backendUrl/extras/ask'))
        ..headers.addAll(await _headers())
        ..body = jsonEncode({'text': text, 'history': history, 'features': features, 'stream': true});

      final resp = await client.send(req).timeout(const Duration(seconds: 30));

      if (resp.statusCode == 401) return const GmailReply(text: 'Please sign in again.', isError: true);

      final type = resp.headers['content-type'] ?? '';
      if (!type.contains('ndjson')) {
        final body = await resp.stream.bytesToString();
        gotEvent = true;
        return _fromMap(jsonDecode(body));
      }

      GmailReply? result;
      final lines = resp.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .timeout(const Duration(seconds: 90));

      await for (final line in lines) {
        if (line.trim().isEmpty) continue;
        gotEvent = true;
        final j = jsonDecode(line);
        if (j is! Map) continue;
        if (j['t'] == 'step') {
          onStep(
            (j['text'] ?? '').toString(),
            j['data'] is Map ? Map<String, dynamic>.from(j['data'] as Map) : null,
          );
        } else if (j['t'] == 'done') {
          result = _fromMap(j);
        }
      }

      return result ?? const GmailReply(text: 'It stopped before finishing. Please try again.', isError: true);
    } catch (_) {
      if (_cancelled) return const GmailReply();
      if (!gotEvent) return ask(text, history, features);
      return const GmailReply(text: 'The connection was interrupted. Please try again.', isError: true);
    } finally {
      client.close();
    }
  }

  // Runs a confirmed action (delete / invite / send). Returns an error text, or null on success.
  static Future<String?> execute(Map<String, dynamic> action) async {
    try {
      final r = await http
          .post(
            Uri.parse('$backendUrl/extras/execute'),
            headers: await _headers(),
            body: jsonEncode({'action': action}),
          )
          .timeout(const Duration(seconds: 60));
      final j = jsonDecode(r.body);
      if (r.statusCode == 200 && j is Map && j['ok'] == true) return null;
      if (j is Map && j['error'] != null) return j['error'].toString();
      return 'It could not be done (${r.statusCode}).';
    } catch (_) {
      return 'Could not reach the backend right now. Please try again.';
    }
  }

  // ---------- Telegram connect ----------

  static Future<Map<String, dynamic>?> telegramStatus() async {
    try {
      final r = await http
          .post(Uri.parse('$backendUrl/telegram/status'), headers: await _headers(), body: '{}')
          .timeout(const Duration(seconds: 15));
      if (r.statusCode != 200) return null;
      final j = Map<String, dynamic>.from(jsonDecode(r.body) as Map);
      tgConfigured = j['configured'] == true;
      tgLinked = j['linked'] == true;
      tgName = (j['name'] ?? '').toString();
      return j;
    } catch (_) {
      return null;
    }
  }

  // The t.me link that opens the Zara bot (null + message on failure).
  static Future<(String?, String)> telegramLink() async {
    try {
      final r = await http
          .post(Uri.parse('$backendUrl/telegram/link'), headers: await _headers(), body: '{}')
          .timeout(const Duration(seconds: 15));
      final j = jsonDecode(r.body);
      if (r.statusCode == 200 && j is Map && j['url'] is String) return (j['url'] as String, '');
      if (j is Map && j['error'] != null) return (null, j['error'].toString());
      return (null, 'Could not start Telegram connect (${r.statusCode}).');
    } catch (_) {
      return (null, 'Could not reach the backend. Check your internet.');
    }
  }

  static Future<bool> telegramDisconnect() async {
    try {
      final r = await http
          .post(Uri.parse('$backendUrl/telegram/disconnect'), headers: await _headers(), body: '{}')
          .timeout(const Duration(seconds: 15));
      if (r.statusCode == 200) {
        tgLinked = false;
        tgName = '';
        return true;
      }
    } catch (_) {}
    return false;
  }
}

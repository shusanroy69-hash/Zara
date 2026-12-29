import 'dart:convert';

import 'package:http/http.dart' as http;

import 'attachment_pipeline.dart';
import 'config.dart';

// Result of asking the Gmail assistant on the backend.
class GmailReply {
  final bool fallback; // the message was not about email: answer it as a normal chat
  final String text;
  final bool isError;
  final Map<String, dynamic>? pending; // an action that needs the user's OK (send / delete)
  const GmailReply({this.fallback = false, this.text = '', this.isError = false, this.pending});
}

// Talks to the Worker's /gmail/* routes. No Google keys or tokens are ever on the phone.
class GmailService {
  static bool connected = false;
  static String email = '';
  // Which Google permissions the saved login really has: calendar, tasks, drive, youtube.
  static Map<String, bool> google = {};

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

  // Checks with the backend whether this user has connected Gmail. Returns the status map.
  static Future<Map<String, dynamic>?> refresh() async {
    try {
      final r = await http
          .get(Uri.parse('$backendUrl/gmail/status'), headers: await _headers())
          .timeout(const Duration(seconds: 12));
      if (r.statusCode != 200) return null;
      final j = Map<String, dynamic>.from(jsonDecode(r.body) as Map);
      connected = j['connected'] == true;
      email = (j['email'] ?? '').toString();
      google = {
        if (j['google'] is Map)
          for (final e in (j['google'] as Map).entries) e.key.toString(): e.value == true,
      };
      return j;
    } catch (_) {
      return null;
    }
  }

  // The Google sign-in address to open in the browser (null + message on failure).
  static Future<(String?, String)> authUrl() async {
    try {
      final r = await http
          .post(Uri.parse('$backendUrl/gmail/auth-url'), headers: await _headers(), body: '{}')
          .timeout(const Duration(seconds: 15));
      final j = jsonDecode(r.body);
      if (r.statusCode == 200 && j is Map && j['url'] is String) return (j['url'] as String, '');
      if (j is Map && j['error'] != null) return (null, j['error'].toString());
      return (null, 'Could not start Gmail connect (${r.statusCode}).');
    } catch (_) {
      return (null, 'Could not reach the backend. Check your internet.');
    }
  }

  static Future<bool> disconnect() async {
    try {
      final r = await http
          .post(Uri.parse('$backendUrl/gmail/disconnect'), headers: await _headers(), body: '{}')
          .timeout(const Duration(seconds: 15));
      if (r.statusCode == 200) {
        connected = false;
        email = '';
        google = {};
        return true;
      }
    } catch (_) {}
    return false;
  }

  // Only messages that look like they are about email go to the Gmail assistant
  // (it can still say "not mail" and hand the message back to normal chat).
  static final RegExp _mailWords = RegExp(
    r'gmail|g-mail|e-?mail|\bmails?\b|inbox|unread|\bdrafts?\b|\bspam\b|जीमेल|ईमेल|मेल|इनबॉक्स|इनबाक्स|ইমেইল|ইমেল|মেইল|জিমেইল|ইনবক্স',
    caseSensitive: false,
  );

  static bool looksLikeMail(String text, {bool followUp = false}) {
    if (!connected) return false;
    if (_mailWords.hasMatch(text)) return true;
    return followUp && text.length <= 220;
  }

  static Future<GmailReply> ask(String text, List<Map<String, String>> history, {String hints = ''}) async {
    try {
      final r = await http
          .post(
            Uri.parse('$backendUrl/gmail/ask'),
            headers: await _headers(),
            body: jsonEncode({'text': text, 'history': history, if (hints.isNotEmpty) 'hints': hints}),
          )
          .timeout(const Duration(seconds: 120));

      if (r.statusCode == 401) {
        return const GmailReply(text: 'Please sign in again.', isError: true);
      }

      return _fromMap(jsonDecode(r.body));
    } catch (_) {
      return const GmailReply(text: 'Could not reach Gmail right now. Please try again.', isError: true);
    }
  }

  static GmailReply _fromMap(Object? j) {
    if (j is! Map) return const GmailReply(text: 'Gmail gave an unexpected answer.', isError: true);

    if (j['fallback'] == true) {
      if (j['notConnected'] == true) connected = false;
      return const GmailReply(fallback: true);
    }

    if (j['error'] != null) {
      final code = (j['code'] ?? '').toString();
      if (code == 'reconnect' || code == 'not_connected') connected = false;
      return GmailReply(text: _friendly(j['error'].toString(), code), isError: true);
    }

    return GmailReply(
      text: (j['reply'] ?? '').toString(),
      pending: j['pending'] is Map ? Map<String, dynamic>.from(j['pending'] as Map) : null,
    );
  }

  // The Stop button: closes the running request (and makes sure it is not sent again).
  static http.Client? _liveClient;
  static bool _cancelled = false;

  static void cancel() {
    _cancelled = true;
    _liveClient?.close();
  }

  // Same as ask(), but the backend reports each step while it works (for the live preview).
  // If the live mode is not available, it quietly falls back to the normal ask().
  static Future<GmailReply> askLive(
    String text,
    List<Map<String, String>> history, {
    String hints = '',
    required void Function(String step, Map<String, dynamic>? data) onStep,
  }) async {
    final client = http.Client();
    _liveClient = client;
    _cancelled = false;
    var gotEvent = false;

    try {
      final req = http.Request('POST', Uri.parse('$backendUrl/gmail/ask'))
        ..headers.addAll(await _headers())
        ..body = jsonEncode({
          'text': text,
          'history': history,
          'stream': true,
          if (hints.isNotEmpty) 'hints': hints,
        });

      final resp = await client.send(req).timeout(const Duration(seconds: 30));

      if (resp.statusCode == 401) {
        return const GmailReply(text: 'Please sign in again.', isError: true);
      }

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

      return result ?? const GmailReply(text: 'Gmail stopped before finishing. Please try again.', isError: true);
    } catch (_) {
      if (_cancelled) return const GmailReply();
      if (!gotEvent) return ask(text, history, hints: hints);
      return const GmailReply(text: 'The connection to Gmail was interrupted. Please try again.', isError: true);
    } finally {
      client.close();
    }
  }

  static String _friendly(String msg, String code) {
    if (code == 'reconnect' || code == 'not_connected') {
      return 'Gmail is not connected any more. Open Settings > Connections > Gmail and connect again.';
    }
    return msg;
  }

  // Runs a confirmed action (send / permanent delete). Returns an error text, or null on success.
  static Future<String?> execute(Map<String, dynamic> action) async {
    try {
      final r = await http
          .post(
            Uri.parse('$backendUrl/gmail/execute'),
            headers: await _headers(),
            body: jsonEncode({'action': action}),
          )
          .timeout(const Duration(seconds: 60));
      final j = jsonDecode(r.body);
      if (r.statusCode == 200 && j is Map && j['ok'] == true) return null;
      if (j is Map && j['error'] != null) return _friendly(j['error'].toString(), (j['code'] ?? '').toString());
      return 'Gmail could not do this (${r.statusCode}).';
    } catch (_) {
      return 'Could not reach Gmail right now. Please try again.';
    }
  }
}

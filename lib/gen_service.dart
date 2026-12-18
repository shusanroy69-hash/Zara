import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'attachment_pipeline.dart';
import 'config.dart';

// Talks to the Worker for image / file generation. Events arrive as one JSON object per line.
class GenService {
  static Future<Map<String, String>> _headers() async {
    var token = '';
    try {
      token = await AttachmentPipeline.accessToken();
    } catch (_) {
      token = '';
    }
    return {
      'content-type': 'application/json',
      'x-app-token': appToken,
      if (token.isNotEmpty) 'authorization': 'Bearer $token',
    };
  }

  // Streams the events of /generate/image or /generate/file.
  // Closing [client] (the Stop button) aborts the request.
  static Stream<Map<String, dynamic>> stream(http.Client client, String path, Map<String, dynamic> body) async* {
    final req = http.Request('POST', Uri.parse('$backendUrl$path'));
    req.headers.addAll(await _headers());
    req.body = jsonEncode(body);

    final res = await client.send(req).timeout(const Duration(seconds: 60));

    if (res.statusCode == 401) {
      yield {'e': 'error', 'code': 'auth', 'msg': 'Please sign in again to use generation.'};
      return;
    }

    if (res.statusCode != 200) {
      yield {'e': 'error', 'code': 'failed', 'msg': 'The server could not start this request (${res.statusCode}).'};
      return;
    }

    await for (final line in res.stream.transform(utf8.decoder).transform(const LineSplitter())) {
      final t = line.trim();
      if (t.isEmpty) continue;
      try {
        final j = jsonDecode(t);
        if (j is Map) yield Map<String, dynamic>.from(j);
      } catch (_) {
        // ignore a damaged line
      }
    }
  }

  // Asks the Worker which live steps a chat message will really use (web search, etc.).
  static Future<Map<String, dynamic>?> plan(http.Client client, String text) async {
    try {
      final res = await client
          .post(Uri.parse('$backendUrl/plan'), headers: await _headers(), body: jsonEncode({'text': text}))
          .timeout(const Duration(seconds: 6));
      if (res.statusCode != 200) return null;
      final j = jsonDecode(res.body);
      return j is Map ? Map<String, dynamic>.from(j) : null;
    } catch (_) {
      return null;
    }
  }

  // Lets the AI understand a normal sentence ("is topic par poster bana do") and decide:
  // chat / image / image_edit / file. Returns null when the server cannot be reached.
  static Future<Map<String, dynamic>?> route(
    http.Client client,
    String text, {
    required bool hasImage,
    required bool hasLast,
    required String context,
  }) async {
    try {
      final res = await client
          .post(
            Uri.parse('$backendUrl/route'),
            headers: await _headers(),
            body: jsonEncode({
              'text': text,
              'has_attached_image': hasImage,
              'has_last_generated_image': hasLast,
              'context': context,
            }),
          )
          .timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return null;
      final j = jsonDecode(utf8.decode(res.bodyBytes));
      return j is Map ? Map<String, dynamic>.from(j) : null;
    } catch (_) {
      return null;
    }
  }
}

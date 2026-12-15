import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'attachment_models.dart';
import 'config.dart';

// Private Supabase Storage bucket that already exists.
const kBucket = 'zara-memory-files';

class AttachmentException implements Exception {
  final String message;
  AttachmentException(this.message);

  @override
  String toString() => message;
}

// Upload to private Storage, ask the backend to read the file, and keep the
// extracted content in a temporary cache for follow-up questions.
class AttachmentPipeline {
  // ---------- login token ----------

  static Future<String> accessToken() async {
    final auth = Supabase.instance.client.auth;
    final first = auth.currentSession;

    if (first == null) {
      throw AttachmentException('You are signed out. Please sign in again.');
    }

    var token = first.accessToken;

    final exp = first.expiresAt; // seconds
    if (exp != null &&
        exp * 1000 - DateTime.now().millisecondsSinceEpoch < 60000) {
      try {
        final r = await auth.refreshSession();
        final fresh = r.session;
        if (fresh != null) token = fresh.accessToken;
      } catch (_) {}
    }

    return token;
  }

  static String friendly(Object e) {
    if (e is AttachmentException) return e.message;
    if (e is TimeoutException) return 'The connection is too slow. Please retry.';
    if (e is SocketException || e is http.ClientException) {
      return 'Network problem. Check your internet and retry.';
    }
    return 'Something went wrong. Please retry.';
  }

  // ---------- upload ----------

  static String _safe(String n) {
    var s = n.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    if (s.length > 80) {
      final i = s.lastIndexOf('.');
      final ext = (i > 0 && s.length - i <= 10) ? s.substring(i) : '';
      s = s.substring(0, 70) + ext;
    }
    return s.isEmpty ? 'file' : s;
  }

  static String _storageError(int code, String body) {
    final b = body.toLowerCase();
    if (b.contains('row-level security') || b.contains('unauthorized') || code == 403) {
      return 'Storage refused the upload. The Supabase Storage policies (SQL file) are not installed yet.';
    }
    if (code == 413 || b.contains('too large') || b.contains('maximum allowed size')) {
      return 'The file is larger than the size limit set on the Supabase bucket.';
    }
    if (code == 401) return 'Your login expired. Please sign in again.';
    if (code == 404 || b.contains('bucket not found')) {
      return 'The Storage bucket "$kBucket" was not found.';
    }
    return 'Upload failed (error $code). Please retry.';
  }

  // Streams the file from disk, so a big video is never loaded fully into memory.
  static Future<void> upload(
    ZaraAttachment a, {
    required String chatId,
    required http.Client client,
    required void Function(double) onProgress,
  }) async {
    final user = Supabase.instance.client.auth.currentUser;
    if (user == null) {
      throw AttachmentException('You are signed out. Please sign in again.');
    }

    final token = await accessToken();
    final file = a.file;

    if (!await file.exists()) {
      throw AttachmentException('This file is no longer on the phone. Remove it and attach it again.');
    }

    final length = await file.length();
    if (length == 0) throw AttachmentException('The file is empty.');
    if (length > kMaxAttachBytes) {
      throw AttachmentException('Too large (limit ${humanSize(kMaxAttachBytes)}).');
    }

    final path =
        'chat-attachments/${user.id}/$chatId/${DateTime.now().microsecondsSinceEpoch}_${_safe(a.name)}';

    final req = http.StreamedRequest(
      'POST',
      Uri.parse('$supabaseUrl/storage/v1/object/$kBucket/$path'),
    );

    req.headers['Authorization'] = 'Bearer $token';
    req.headers['apikey'] = supabasePublishableKey;
    req.headers['Content-Type'] = mimeForExt(a.ext);
    req.headers['x-upsert'] = 'false';
    req.contentLength = length;

    var sent = 0;
    final body = file.openRead().map((chunk) {
      sent += chunk.length;
      onProgress(sent / length);
      return chunk;
    });

    final responseFuture = client.send(req);

    Future<void> feed() async {
      try {
        await req.sink.addStream(body);
      } catch (e) {
        try {
          req.sink.addError(e);
        } catch (_) {}
      } finally {
        try {
          await req.sink.close();
        } catch (_) {}
      }
    }

    unawaited(feed());

    final res = await responseFuture.timeout(const Duration(minutes: 15));
    final text = await res.stream.bytesToString();

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw AttachmentException(_storageError(res.statusCode, text));
    }

    a.remotePath = path;
  }

  // ---------- backend reading ----------

  static Map<String, String> _headers(String token) => {
        'Content-Type': 'application/json',
        'x-app-token': appToken,
        'Authorization': 'Bearer $token',
      };

  // Calls /attachments/process and reports each finished item.
  static Future<void> _callProcess(
    List<Map<String, String>> items,
    http.Client client,
    void Function(int index, Map<String, dynamic> result) onItem,
  ) async {
    final token = await accessToken();

    for (var start = 0; start < items.length; start += 6) {
      final end = start + 6 > items.length ? items.length : start + 6;
      final batch = items.sublist(start, end);

      final req = http.Request('POST', Uri.parse('$backendUrl/attachments/process'));
      req.headers.addAll(_headers(token));
      req.body = jsonEncode({'items': batch});

      final res = await client.send(req).timeout(const Duration(seconds: 60));

      if (res.statusCode != 200) {
        final raw = await res.stream.bytesToString();
        var msg = 'The server could not read the files (error ${res.statusCode}).';
        try {
          final e = jsonDecode(raw)['error'];
          if (e is String && e.isNotEmpty) msg = e;
        } catch (_) {}
        throw AttachmentException(msg);
      }

      final lines = res.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .timeout(const Duration(minutes: 6));

      await for (final line in lines) {
        if (line.trim().isEmpty) continue;

        Map<String, dynamic> m;
        try {
          m = jsonDecode(line) as Map<String, dynamic>;
        } catch (_) {
          continue;
        }

        if (m['event'] == 'item' && m['result'] is Map) {
          final i = (m['i'] is int) ? m['i'] as int : 0;
          onItem(start + i, Map<String, dynamic>.from(m['result'] as Map));
        }
      }
    }
  }

  // Reads the files that are already uploaded and updates their status.
  static Future<void> process(
    List<ZaraAttachment> items, {
    required http.Client client,
    required void Function() onUpdate,
  }) async {
    final list = items.where((a) => a.remotePath != null).toList();
    final done = <int>{};

    try {
      await _callProcess(
        [for (final a in list) {'path': a.remotePath!, 'name': a.name}],
        client,
        (i, r) {
          if (i < 0 || i >= list.length) return;
          final a = list[i];
          done.add(i);

          final status = (r['status'] ?? 'failed').toString();
          final message = (r['message'] ?? '').toString();

          if (status == 'ready' || status == 'unsupported') {
            AttachmentCache.write(a.remotePath!, r);
            a.status = status == 'ready' ? AttachStatus.ready : AttachStatus.unsupported;
            a.error = status == 'ready' ? null : message;
          } else {
            a.status = AttachStatus.failed;
            a.error = message.isEmpty ? 'The file could not be read. Please retry.' : message;
          }
          onUpdate();
        },
      );
    } catch (e) {
      for (var i = 0; i < list.length; i++) {
        if (!done.contains(i)) {
          list[i].status = AttachStatus.failed;
          list[i].error = friendly(e);
        }
      }
      onUpdate();
      return;
    }

    for (var i = 0; i < list.length; i++) {
      if (!done.contains(i)) {
        list[i].status = AttachStatus.failed;
        list[i].error = 'The server gave no answer for this file. Please retry.';
      }
    }
    onUpdate();
  }

  // Content of sent attachments, for the AI. Uses the cache; if the cache is gone
  // (phone cleaned it, or file links expired) the file is read again from Storage.
  static Future<List<Map<String, dynamic>>> contextsFor(
    List<AttachmentRef> refs, {
    required http.Client client,
  }) async {
    final result = List<Map<String, dynamic>?>.filled(refs.length, null);
    final redo = <int>[];

    for (var i = 0; i < refs.length; i++) {
      final r = refs[i];
      if (r.path == null) {
        result[i] = {
          'name': r.name,
          'kind': r.kind.name,
          'status': 'failed',
          'message': 'This file was never uploaded.',
        };
        continue;
      }

      final c = await AttachmentCache.read(r.path!);
      if (c != null) {
        result[i] = c;
      } else {
        redo.add(i);
      }
    }

    if (redo.isNotEmpty) {
      try {
        await _callProcess(
          [for (final i in redo) {'path': refs[i].path!, 'name': refs[i].name}],
          client,
          (k, r) {
            if (k < 0 || k >= redo.length) return;
            final status = (r['status'] ?? '').toString();
            if (status == 'ready' || status == 'unsupported') {
              AttachmentCache.write(refs[redo[k]].path!, r);
            }
            result[redo[k]] = r;
          },
        );
      } catch (e) {
        for (final i in redo) {
          result[i] ??= {
            'name': refs[i].name,
            'kind': refs[i].kind.name,
            'status': 'failed',
            'message': 'The file could not be read again: ${friendly(e)}',
          };
        }
      }
    }

    return [
      for (var i = 0; i < refs.length; i++)
        result[i] ??
            {
              'name': refs[i].name,
              'kind': refs[i].kind.name,
              'status': 'failed',
              'message': 'The file could not be read again.',
            }
    ];
  }

  // ---------- delete ----------

  // Best effort: removes the files from private Storage when a chat is deleted.
  static Future<void> deleteRemote(List<String> paths) async {
    if (paths.isEmpty) return;

    try {
      final token = await accessToken();
      final req = http.Request('DELETE', Uri.parse('$supabaseUrl/storage/v1/object/$kBucket'));
      req.headers['Authorization'] = 'Bearer $token';
      req.headers['apikey'] = supabasePublishableKey;
      req.headers['Content-Type'] = 'application/json';
      req.body = jsonEncode({'prefixes': paths});

      final c = http.Client();
      try {
        await c.send(req).timeout(const Duration(seconds: 20));
      } finally {
        c.close();
      }
    } catch (_) {}

    for (final p in paths) {
      await AttachmentCache.remove(p);
    }
  }
}

// Extracted file content, saved as small temporary files (never in SharedPreferences).
class AttachmentCache {
  static Directory get _dir => Directory('${Directory.systemTemp.path}/zara_ctx');

  static String _key(String s) {
    var h1 = 0x811c9dc5;
    var h2 = 7;
    for (final c in s.codeUnits) {
      h1 = ((h1 ^ c) * 0x01000193) & 0xFFFFFFFF;
      h2 = ((h2 * 31) + c) & 0xFFFFFFFF;
    }
    return '${h1.toRadixString(16)}_${h2.toRadixString(16)}_${s.length}';
  }

  static File _file(String path) => File('${_dir.path}/${_key(path)}.json');

  static Future<void> write(String path, Map<String, dynamic> ctx) async {
    try {
      if (!await _dir.exists()) await _dir.create(recursive: true);
      await _file(path).writeAsString(jsonEncode(ctx));
    } catch (_) {}
  }

  static Future<Map<String, dynamic>?> read(String path) async {
    try {
      final f = _file(path);
      if (!await f.exists()) return null;

      final m = jsonDecode(await f.readAsString());
      if (m is! Map<String, dynamic>) return null;

      final exp = m['exp'];
      if (exp is int && exp < DateTime.now().millisecondsSinceEpoch) return null;

      return m;
    } catch (_) {
      return null;
    }
  }

  static Future<void> remove(String path) async {
    try {
      final f = _file(path);
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }
}

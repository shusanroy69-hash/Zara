import 'dart:convert';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'attachment_pipeline.dart';
import 'config.dart';
import 'update_check.dart';

// Push notifications (Firebase Cloud Messaging).
// The Android values come from the build (res/values/firebase.xml). If Firebase was not set up,
// initializeApp fails quietly and the rest of the app works as before.
class PushService {
  static const _topic = 'zara-updates';
  static bool _started = false;
  static bool _ready = false;
  static BuildContext? _context;

  static Future<void> start(BuildContext context) async {
    _context = context;
    if (_started) {
      await _register();
      return;
    }
    _started = true;
    try {
      await Firebase.initializeApp();
      _ready = true;
      final m = FirebaseMessaging.instance;

      FirebaseMessaging.onMessage.listen(_whileOpen);
      FirebaseMessaging.onMessageOpenedApp.listen((msg) => _open(msg.data));
      m.onTokenRefresh.listen((_) => _register());
      Supabase.instance.client.auth.onAuthStateChange.listen((s) {
        if (s.event == AuthChangeEvent.signedIn) _register();
      });

      // The app was closed and the user tapped a notification.
      // (An "update" notification needs nothing here: the start-up update check shows the popup.)
      final first = await m.getInitialMessage();
      if (first != null && first.data['type'] == 'send') await _open(first.data);

      await m.subscribeToTopic(_topic);
      await _register();
    } catch (_) {}
  }

  static Future<void> _post(String path, String token) async {
    final auth = await AttachmentPipeline.accessToken();
    if (auth.isEmpty) return;
    await http
        .post(
          Uri.parse('$backendUrl$path'),
          headers: {'content-type': 'application/json', 'authorization': 'Bearer $auth'},
          body: jsonEncode({'token': token}),
        )
        .timeout(const Duration(seconds: 12));
  }

  static Future<void> _register() async {
    if (!_ready) return;
    try {
      final token = await FirebaseMessaging.instance.getToken();
      if (token != null) await _post('/push/register', token);
    } catch (_) {}
  }

  // Called before signing out, so this phone stops getting that account's reminders.
  static Future<void> unregister() async {
    if (!_ready) return;
    try {
      final token = await FirebaseMessaging.instance.getToken();
      if (token != null) await _post('/push/unregister', token);
    } catch (_) {}
  }

  static Future<void> _open(Map<String, dynamic> data) async {
    final type = (data['type'] ?? '').toString();
    if (type == 'update') {
      final c = _context;
      if (c != null && c.mounted) await UpdateCheck.manual(c);
    } else if (type == 'send') {
      final uri = Uri.tryParse((data['url'] ?? '').toString());
      if (uri == null || !const {'https', 'sms'}.contains(uri.scheme)) return;
      try {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } catch (_) {}
    }
  }

  // Android does not show a notification while the app is open, so Zara shows it herself.
  static Future<void> _whileOpen(RemoteMessage msg) async {
    final c = _context;
    if (c == null || !c.mounted) return;
    final n = msg.notification;
    if (n == null) return;
    final type = (msg.data['type'] ?? '').toString();
    final action = type == 'send' ? 'Open and send' : (type == 'update' ? 'Update' : null);
    await showDialog<void>(
      context: c,
      builder: (ctx) => AlertDialog(
        title: Text(n.title ?? 'Zara'),
        content: Text(n.body ?? ''),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(action == null ? 'OK' : 'Later')),
          if (action != null)
            FilledButton(
              onPressed: () {
                Navigator.pop(ctx);
                _open(msg.data);
              },
              child: Text(action),
            ),
        ],
      ),
    );
  }
}

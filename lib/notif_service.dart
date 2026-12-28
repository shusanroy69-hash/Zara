import 'dart:convert';

import 'package:flutter/services.dart';

import 'device_service.dart';
import 'phone_actions.dart' show PhoneResult;

// ======================================================================
//  NOTIFICATION SUMMARY
//  Once the user switches on "Notification access" for Zara, the phone keeps the latest
//  notifications (on the phone only). "Aaj ke notification batao" gives a short summary.
//  OTP, bank and payment messages are NEVER read or sent anywhere: only their count is shown.
// ======================================================================

class NotifService {
  static const _ch = MethodChannel('zara/media');

  static final _noti = RegExp(r'notification|notifications|नोटिफिकेशन|नोटिफ़िकेशन|नोटिफिकेसन|नोटीफिकेशन|नोटिफ', caseSensitive: false);
  static final _ask = RegExp(
    r'summar|batao|bata do|bata|dikhao|dikha|padho|read|show|kya aaya|क्या आया|सारांश|बताओ|बता दो|दिखाओ|पढ़ो|पढ़ कर|आज|aaj|latest|new|naye|नए|recent|check|dekho|देखो|list|what',
    caseSensitive: false,
  );

  static bool looks(String text) {
    final t = text.trim();
    if (t.isEmpty || t.length > 160) return false;
    return _noti.hasMatch(t) && _ask.hasMatch(t) && !RegExp(r'^(how|why|what is|kya hai|क्या है)\b', caseSensitive: false).hasMatch(t);
  }

  static bool _hi(String t) => RegExp(r'[\u0900-\u097F]').hasMatch(t);

  static Future<bool> enabled() async {
    try {
      return (await _ch.invokeMethod('notifEnabled')) == true;
    } catch (_) {
      return false;
    }
  }

  static Future<void> openAccessSettings() async {
    try {
      await _ch.invokeMethod('notifSettings');
    } catch (_) {}
  }

  static final _secret = RegExp(
    r'\botp\b|one.?time|verification|verify|passcode|\bpin\b|cvv|ओटीपी|कोड|a/c|acct|account|debited|credited|\bupi\b|txn|transaction|balance|\bbank\b|खाता|एकाउंट|रुपये|₹|\brs\.?\s?\d|\binr\b|card ending|login code|security code|do not share|मत बताएं|किसी को न बताएं',
    caseSensitive: false,
  );
  static final _payApp = RegExp(r'bank|pay\b|phonepe|paytm|gpay|google pay|sbi|hdfc|icici|axis|kotak|bhim|wallet|upi|cred\b|groww|zerodha|paisa|finance|insurance|mobikwik|amazon pay', caseSensitive: false);
  static final _smsApp = RegExp(r'^(messages?|sms|संदेश)$|messaging', caseSensitive: false);

  static bool _private(String app, String title, String text) {
    final all = '$title $text';
    if (_secret.hasMatch(all)) return true;
    if (_payApp.hasMatch(app)) return true;
    if (_smsApp.hasMatch(app.trim()) && RegExp(r'\b\d{4,8}\b').hasMatch(all)) return true;
    return false;
  }

  static Future<PhoneResult> run(String text) async {
    final hi = _hi(text);

    if (!await enabled()) {
      await openAccessSettings();
      return PhoneResult(
        hi
            ? 'नोटिफ़िकेशन पढ़ने के लिए एक बार अनुमति चाहिए। मैंने सेटिंग खोल दी है: "Zara" चुनकर उसे चालू कर दीजिए, फिर दोबारा पूछिए।\n\nअगर स्विच धूसर (बंद) है और "Restricted setting" लिखा आए, तो फ़ोन की Settings → Apps → Zara → ऊपर दाईं ⋮ → "Allow restricted settings" दबाइए, फिर वापस आकर चालू कीजिए।'
            : 'I need your permission once to read notifications. I opened the settings: switch "Zara" on, then ask again.\n\nIf the switch is greyed out ("Restricted setting"): Settings → Apps → Zara → top-right ⋮ → "Allow restricted settings", then switch it on.',
        ok: false,
      );
    }

    List<dynamic> list = [];
    try {
      final raw = await _ch.invokeMethod('notifList');
      final j = jsonDecode((raw ?? '[]').toString());
      if (j is List) list = j;
    } catch (_) {}

    final since = DateTime.now().subtract(const Duration(hours: 24)).millisecondsSinceEpoch;
    final byApp = <String, List<Map<String, String>>>{};
    var hidden = 0;
    var total = 0;

    for (final e in list.reversed) {
      if (e is! Map) continue;
      final t = (e['t'] is num) ? (e['t'] as num).toInt() : 0;
      if (t < since) continue;
      final app = (e['app'] ?? '').toString();
      final title = (e['title'] ?? '').toString();
      final body = (e['text'] ?? '').toString();
      total++;
      if (_private(app, title, body)) {
        hidden++;
        continue;
      }
      final l = byApp.putIfAbsent(app, () => []);
      if (l.length < 6) l.add({'title': title, 'text': body.length > 160 ? body.substring(0, 160) : body});
    }

    if (total == 0) {
      return PhoneResult(
        hi
            ? 'अभी तक कोई नोटिफ़िकेशन सेव नहीं हुआ। अनुमति चालू होने के बाद आने वाले नोटिफ़िकेशन ही मिलते हैं, थोड़ी देर बाद फिर पूछिए।'
            : 'No notifications saved yet. Only notifications that arrive after the permission was switched on are kept, so ask again a little later.',
        ok: false,
      );
    }

    final apps = byApp.entries.take(14).map((e) => {'app': e.key, 'items': e.value}).toList();
    var data = {'apps': apps, 'hidden_sensitive': hidden, 'total_last_24h': total};

    // keep the request small
    while (jsonEncode(data).length > 5500 && apps.length > 3) {
      apps.removeLast();
      data = {'apps': apps, 'hidden_sensitive': hidden, 'total_last_24h': total};
    }

    final reply = await DeviceService.answer(text, 'notifications', data);
    if (reply != null && reply.trim().isNotEmpty) return PhoneResult(reply.trim());

    // AI busy: a plain list so the user still gets something
    final b = StringBuffer(hi ? 'पिछले 24 घंटे के नोटिफ़िकेशन ($total):\n' : 'Notifications from the last 24 hours ($total):\n');
    for (final e in byApp.entries.take(10)) {
      b.writeln('• ${e.key}: ${e.value.length}');
    }
    if (hidden > 0) b.writeln(hi ? '\n$hidden OTP/बैंक वाले मैसेज निजी रखे गए।' : '\n$hidden OTP / bank messages kept private.');
    return PhoneResult(b.toString().trim());
  }
}

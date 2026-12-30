import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:http/http.dart' as http;

import 'attachment_pipeline.dart';
import 'config.dart';
import 'contact_match.dart';

// "Send this tomorrow at 9". Email goes out by itself; WhatsApp / SMS / Telegram come back as a
// notification that the user taps and sends. Nothing is stored before the user confirms.
class ScheduleService {
  static final RegExp _send = RegExp(
    r'\b(send|bhej\w*|schedule[d]?|e?-?mail|whats ?app|sms|telegram)\b|भेज|शेड्यूल|मेल|व्हाट्सएप|व्हाट्सऐप|टेलीग्राम|পাঠা',
    caseSensitive: false,
  );
  static final RegExp _later = RegExp(
    r'\b(tomorrow|tonight|later|kal|parso|schedule[d]?|baje|ghant[ea]|baad)\b|\b\d{1,2}([:.]\d{2})?\s?(a\.?m|p\.?m)\b|\bat \d{1,2}\b|\bin \d+ ?(min|hour|hr|day)|कल|परसों|बजे|बाद|शेड्यूल|আগামী|কাল',
    caseSensitive: false,
  );
  static final RegExp _list = RegExp(
    r'(scheduled?|शेड्यूल\S*)\s*(messages?|emails?|list|मैसेज|मेसेज|ईमेल|लिस्ट)',
    caseSensitive: false,
  );

  static bool looks(String t) => _send.hasMatch(t) && _later.hasMatch(t);

  static bool wantsList(String t) =>
      t.length < 70 && _list.hasMatch(t) && RegExp(r'show|list|dikha|delete|cancel|दिखा|हटा|लिस्ट|रद्द', caseSensitive: false).hasMatch(t);

  static Future<Map<String, dynamic>> _post(String path, Map<String, dynamic> body) async {
    final token = await AttachmentPipeline.accessToken();
    final r = await http
        .post(
          Uri.parse('$backendUrl$path'),
          headers: {'content-type': 'application/json', 'authorization': 'Bearer $token'},
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 25));
    final j = jsonDecode(utf8.decode(r.bodyBytes));
    final map = j is Map ? Map<String, dynamic>.from(j) : <String, dynamic>{};
    if (r.statusCode != 200) throw (map['error'] ?? 'Error ${r.statusCode}').toString();
    return map;
  }

  static Future<Map<String, dynamic>> api(String path, Map<String, dynamic> body) => _post(path, body);

  // null = this is not a scheduling request. Throws if the server could not be asked.
  static Future<Map<String, dynamic>?> parse(String text) async {
    final j = await _post('/schedule/parse', {'text': text});
    return j['schedule'] == true ? j : null;
  }

  static const _names = {'email': 'Email', 'whatsapp': 'WhatsApp', 'sms': 'SMS', 'telegram': 'Telegram'};

  static String _when(DateTime d) {
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
    return '${d.day} ${months[d.month - 1]} ${d.year}, $h:${d.minute.toString().padLeft(2, '0')} ${d.hour < 12 ? 'AM' : 'PM'}';
  }

  // Looks a name up in the phone's contacts: best match only, shown to the user for checking.
  static Future<Contact?> _contact(String name) async {
    if (name.isEmpty || RegExp(r'[0-9@]').hasMatch(name)) return null;
    try {
      if (!await FlutterContacts.requestPermission(readonly: true)) return null;
      final all = await FlutterContacts.getContacts(withProperties: true, withPhoto: false);
      Contact? best;
      var top = 0.0;
      for (final c in all) {
        final s = ContactMatch.score(name, c.displayName);
        if (s > top) {
          top = s;
          best = c;
        }
      }
      return top >= 0.75 ? best : null;
    } catch (_) {
      return null;
    }
  }

  // Shows the confirmation card. Returns the chat reply, or null if the user cancelled.
  static Future<String?> confirm(BuildContext context, Map<String, dynamic> plan) async {
    final kind = (plan['kind'] ?? '').toString();
    var to = (plan['to'] ?? '').toString().trim();
    var number = RegExp(r'^[+0-9 ()-]{10,}$').hasMatch(to) ? to : '';

    final c = await _contact(to);
    if (c != null) {
      if (kind == 'email' && c.emails.isNotEmpty) {
        to = c.emails.first.address;
      } else if ((kind == 'whatsapp' || kind == 'sms') && c.phones.isNotEmpty) {
        to = c.displayName;
        number = c.phones.first.number;
      }
    }
    if (!context.mounted) return null;

    final toC = TextEditingController(text: kind == 'email' || number.isEmpty || number == to ? to : '$to ($number)');
    final subC = TextEditingController(text: (plan['subject'] ?? '').toString());
    final bodyC = TextEditingController(text: (plan['body'] ?? '').toString());
    var at = DateTime.tryParse((plan['at'] ?? '').toString()) ?? DateTime.now().add(const Duration(hours: 1));
    var error = '';
    var busy = false;

    final result = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text('Schedule ${_names[kind] ?? kind}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(kind == 'email'
                    ? 'Zara will send this email by herself at the time below.'
                    : 'At the time below you get a notification. Tap it and press Send.'),
                if (kind != 'telegram')
                  TextField(
                    controller: toC,
                    decoration: InputDecoration(labelText: kind == 'email' ? 'To (email address)' : 'To (name / number)'),
                  ),
                if (kind == 'email') TextField(controller: subC, decoration: const InputDecoration(labelText: 'Subject')),
                TextField(controller: bodyC, maxLines: 5, minLines: 2, decoration: const InputDecoration(labelText: 'Message')),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  icon: const Icon(Icons.schedule),
                  label: Text(_when(at)),
                  onPressed: () async {
                    final now = DateTime.now();
                    final d = await showDatePicker(
                      context: ctx,
                      initialDate: at.isBefore(now) ? now : at,
                      firstDate: DateTime(now.year, now.month, now.day),
                      lastDate: now.add(const Duration(days: 89)),
                    );
                    if (d == null || !ctx.mounted) return;
                    final t = await showTimePicker(context: ctx, initialTime: TimeOfDay.fromDateTime(at));
                    if (t == null) return;
                    set(() => at = DateTime(d.year, d.month, d.day, t.hour, t.minute));
                  },
                ),
                if (error.isNotEmpty) Text(error, style: const TextStyle(color: Colors.redAccent)),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: busy ? null : () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      set(() {
                        busy = true;
                        error = '';
                      });
                      var who = toC.text.trim();
                      var num = '';
                      if (kind == 'whatsapp' || kind == 'sms') {
                        num = RegExp(r'\+?[0-9][0-9 -]{8,}[0-9]').firstMatch(who)?.group(0) ?? '';
                      }
                      try {
                        await _post('/schedule/create', {
                          'kind': kind,
                          'to': who,
                          'number': num,
                          'subject': subC.text.trim(),
                          'body': bodyC.text.trim(),
                          'at': at.toUtc().toIso8601String(),
                        });
                        if (ctx.mounted) {
                          Navigator.pop(
                            ctx,
                            '✅ Scheduled ${_names[kind] ?? kind}${who.isEmpty ? '' : ' to $who'} for ${_when(at)}.\n'
                            '${kind == 'email' ? 'It will be sent automatically.' : 'You will get a notification; tap it and press Send.'}\n'
                            'To see or delete it, say "show scheduled messages".',
                          );
                        }
                      } catch (e) {
                        if (ctx.mounted) {
                          set(() {
                            busy = false;
                            error = e is String ? e : 'Could not reach the server. Please try again.';
                          });
                        }
                      }
                    },
              child: Text(busy ? 'Saving...' : 'Schedule'),
            ),
          ],
        ),
      ),
    );
    return result;
  }

  static Future<void> showList(BuildContext context) async {
    List<Map<String, dynamic>> items;
    try {
      final j = await _post('/schedule/list', {});
      items = (j['items'] as List? ?? []).whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e is String ? e : 'Could not load the list.')));
      }
      return;
    }
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: const Text('Scheduled messages'),
          content: SizedBox(
            width: double.maxFinite,
            child: items.isEmpty
                ? const Text('Nothing is waiting.')
                : ListView(
                    shrinkWrap: true,
                    children: [
                      for (final it in items)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            '${_names[it['kind']] ?? it['kind']} ${(it['payload'] as Map?)?['to'] ?? ''}\n'
                            '${_when(DateTime.parse(it['send_at'].toString()).toLocal())}',
                          ),
                          subtitle: Text(((it['payload'] as Map?)?['body'] ?? '').toString(), maxLines: 2, overflow: TextOverflow.ellipsis),
                          trailing: IconButton(
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () async {
                              try {
                                await _post('/schedule/delete', {'id': it['id']});
                                if (ctx.mounted) set(() => items.remove(it));
                              } catch (_) {}
                            },
                          ),
                        ),
                    ],
                  ),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
        ),
      ),
    );
  }
}

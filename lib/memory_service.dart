import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// Things the user asked Zara to remember. Kept on this phone, separately for each login,
// and sent along with chat messages so the answers can respect them.
class MemoryService {
  static const _max = 30;

  static String get _key => 'zara_memory_v1_${Supabase.instance.client.auth.currentUser?.id ?? 'none'}';

  static Future<List<String>> all() async {
    try {
      return (await SharedPreferences.getInstance()).getStringList(_key) ?? <String>[];
    } catch (_) {
      return <String>[];
    }
  }

  static Future<void> _save(List<String> list) async {
    await (await SharedPreferences.getInstance()).setStringList(_key, list);
  }

  static const _say = r'(?:याद\s+रख(?:ना|ो|िए|िएगा|\s+लो|\s+लेना)|yaad\s+rakh(?:na|o|iye|\s+lo|\s+lena))';
  static final RegExp _atStart = RegExp(
    '^\\s*(?:zara[, ]+|ज़रा[, ]+|ज़ारा[, ]+)?(?:(?:please\\s+)?remember(?!\\s+(?:to|when|the\\s+time)\\b)(?:\\s+that)?\\b|$_say)(?:\\s+(?:कि|की|ki|ke)(?=\\s))?[\\s,:\\-]*',
    caseSensitive: false,
  );
  static final RegExp _atEnd = RegExp('[\\s,;:\\-।]*(?:(?:ये|यह|ye|yeh)\\s+)?$_say[\\s.!।]*\$', caseSensitive: false);
  static final RegExp _show = RegExp(
    r'what do you remember about me|show (my )?memor|मेरे बारे में क्या (क्या )?याद|mere (bare|baare) me(in)? kya (kya )?yaad|(याद|yaad)[^.]{0,15}(दिखा|dikha)|सब भूल जाओ|sab bh?ool ja|forget everything',
    caseSensitive: false,
  );
  static final RegExp _secret = RegExp(
    r'password|पासवर्ड|passcode|\botp\b|ओटीपी|\bpin\b|पिन\s*(कोड|नंबर)|\bcvv\b|aadh?aar|आधार|\d[\d -]{5,}\d',
    caseSensitive: false,
  );

  // The fact to save, or null when the message is not a "remember this" request.
  static String? factIn(String text) {
    var t = text.trim();
    if (t.endsWith('?') || t.length > 300) return null;
    if (_atStart.hasMatch(t)) {
      t = t.replaceFirst(_atStart, '');
    } else if (_atEnd.hasMatch(t)) {
      t = t.replaceFirst(_atEnd, '');
    } else {
      return null;
    }
    t = t.trim();
    return t.length < 3 ? null : t;
  }

  static bool wantsList(String t) => t.length < 70 && _show.hasMatch(t);

  static Future<String> add(String fact) async {
    if (_secret.hasMatch(fact)) {
      return 'पासवर्ड, OTP, PIN या कोई नंबर मैं याद नहीं रखती। यह आपकी सुरक्षा के लिए है।';
    }
    final list = await all();
    list.remove(fact);
    list.add(fact);
    while (list.length > _max) {
      list.removeAt(0);
    }
    await _save(list);
    return 'ठीक है, याद रख लिया: "$fact"\nदेखने या हटाने के लिए कहिए: "याद की हुई बातें दिखाओ"';
  }

  static Future<void> showList(BuildContext context) async {
    final items = await all();
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: const Text('Zara remembers'),
          content: SizedBox(
            width: double.maxFinite,
            child: items.isEmpty
                ? const Text('Nothing yet.')
                : ListView(
                    shrinkWrap: true,
                    children: [
                      for (final f in items)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(f),
                          trailing: IconButton(
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () async {
                              set(() => items.remove(f));
                              await _save(items);
                            },
                          ),
                        ),
                    ],
                  ),
          ),
          actions: [
            if (items.isNotEmpty)
              TextButton(
                onPressed: () async {
                  set(items.clear);
                  await _save(items);
                },
                child: const Text('Delete all'),
              ),
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
          ],
        ),
      ),
    );
  }
}

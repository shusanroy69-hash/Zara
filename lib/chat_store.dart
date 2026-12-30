import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'attachment_models.dart';

const kNewChatTitle = 'New chat';

class Msg {
  String text;
  final bool mine;
  final bool isError;
  final bool isNotice;
  bool isPinned;
  String? info; // small caption under a reply: model and speed
  bool check; // show the "please verify" note under this reply (only when relevant)
  final int ts; // time the message was created (milliseconds); 0 = unknown (old chats)
  final List<AttachmentRef> attachments; // files sent with this message (metadata only)
  // Generated content: {'k':'img','path':..}, {'k':'file','spec':{..}}, {'k':'retry','kind':..,'req':..}
  final List<Map<String, dynamic>> gen;
  // Live task preview (email / photos / contacts): {kind, title, status, steps:[..], ...data}
  Map<String, dynamic>? live;
  Msg(this.text, this.mine,
      {this.isError = false,
      this.isNotice = false,
      this.isPinned = false,
      this.info,
      this.check = false,
      int? ts,
      List<AttachmentRef>? attachments,
      List<Map<String, dynamic>>? gen,
      this.live})
      : ts = ts ?? DateTime.now().millisecondsSinceEpoch,
        attachments = attachments ?? const [],
        gen = gen ?? [];

  Map<String, dynamic> toJson() => {
        't': text,
        'm': mine,
        'e': isError,
        'n': isNotice,
        'p': isPinned,
        'i': info,
        'ts': ts,
        if (check) 'v': true,
        if (attachments.isNotEmpty) 'a': attachments.map((a) => a.toJson()).toList(),
        if (gen.isNotEmpty) 'g': gen,
        if (live != null) 'l': live,
      };
  factory Msg.fromJson(Map<String, dynamic> j) => Msg(
        j['t'] ?? '',
        j['m'] ?? false,
        isError: j['e'] ?? false,
        isNotice: j['n'] ?? false,
        isPinned: j['p'] ?? false,
        info: j['i'],
        check: j['v'] == true,
        ts: j['ts'] is int ? j['ts'] as int : 0,
        attachments: j['a'] is List
            ? (j['a'] as List)
                .whereType<Map>()
                .map((e) => AttachmentRef.fromJson(Map<String, dynamic>.from(e)))
                .toList()
            : null,
        gen: j['g'] is List
            ? (j['g'] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
            : null,
        live: j['l'] is Map ? Map<String, dynamic>.from(j['l'] as Map) : null,
      );
}

class Chat {
  final String id;
  String title;
  int updated;
  final List<Msg> msgs;

  Chat({
    required this.id,
    this.title = kNewChatTitle,
    int? updated,
    List<Msg>? msgs,
  })  : updated = updated ?? DateTime.now().millisecondsSinceEpoch,
        msgs = msgs ?? [];

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'updated': updated,
        'msgs': (msgs.length > 200 ? msgs.sublist(msgs.length - 200) : msgs)
            .map((m) => m.toJson())
            .toList(),
      };

  factory Chat.fromJson(Map<String, dynamic> j) => Chat(
        id: j['id'],
        title: j['title'],
        updated: j['updated'],
        msgs: (j['msgs'] as List).map((e) => Msg.fromJson(e)).toList(),
      );
}

// Saves all chats on the phone (up to 50 chats)
class ChatStore {
  // Keep local chat data separated when users switch Supabase accounts.
  static String get _key {
    try {
      final userId = Supabase.instance.client.auth.currentUser?.id;
      return 'chats_v2_${userId ?? 'local'}';
    } catch (_) {
      return 'chats_v2_local';
    }
  }

  static String newId() => DateTime.now().microsecondsSinceEpoch.toString();

  static Future<List<Chat>> loadAll() async {
    final p = await SharedPreferences.getInstance();
    await p.reload(); // the assistant panel saves chats too
    final raw = p.getString(_key);
    if (raw == null) return [];
    try {
      final list =
          (jsonDecode(raw) as List).map((e) => Chat.fromJson(e)).toList();
      list.sort((a, b) => b.updated.compareTo(a.updated));
      return list;
    } catch (_) {
      return [];
    }
  }

  static Future<void> _write(List<Chat> chats) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_key, jsonEncode(chats.map((c) => c.toJson()).toList()));
  }

  static Future<void> save(Chat chat) async {
    if (chat.msgs.isEmpty) return;
    final all = await loadAll();
    all.removeWhere((c) => c.id == chat.id);
    all.insert(0, chat);
    await _write(all.length > 50 ? all.sublist(0, 50) : all);
  }

  static Future<void> delete(String id) async {
    final all = await loadAll();
    all.removeWhere((c) => c.id == id);
    await _write(all);
  }

  static Future<void> clearAll() async => _write([]);

  static Future<String> exportAllJson() async {
    final all = await loadAll();
    return jsonEncode(all.map((c) => c.toJson()).toList());
  }
}

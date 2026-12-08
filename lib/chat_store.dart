import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

const kNewChatTitle = 'New chat';

class Msg {
  String text;
  final bool mine;
  final bool isError;
  String? info; // small caption under a reply: model and speed
  Msg(this.text, this.mine, {this.isError = false, this.info});

  Map<String, dynamic> toJson() =>
      {'t': text, 'm': mine, 'e': isError, 'i': info};
  factory Msg.fromJson(Map<String, dynamic> j) =>
      Msg(j['t'], j['m'], isError: j['e'] ?? false, info: j['i']);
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
  static const _key = 'chats_v2';

  static String newId() => DateTime.now().microsecondsSinceEpoch.toString();

  static Future<List<Chat>> loadAll() async {
    final p = await SharedPreferences.getInstance();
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
}

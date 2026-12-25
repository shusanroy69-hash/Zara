import 'dart:convert';
import 'dart:io';

import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:http/http.dart' as http;
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'attachment_models.dart';
import 'attachment_pipeline.dart';
import 'config.dart';

// Phone connectors: Contacts and Gallery.
// Everything is read ON THE PHONE. Only the few matching items go to the AI, only when asked.
class DeviceService {
  static bool contactsOn = false;
  static bool galleryOn = false;

  static Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      contactsOn = p.getBool('dev_contacts') ?? false;
      galleryOn = p.getBool('dev_gallery') ?? false;
    } catch (_) {}
  }

  static Future<void> _save(String key, bool v) async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool(key, v);
    } catch (_) {}
  }

  // ---------- connect / disconnect ----------

  static Future<bool> connectContacts() async {
    try {
      final ok = await FlutterContacts.requestPermission(readonly: false);
      contactsOn = ok;
      await _save('dev_contacts', ok);
      return ok;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> connectGallery() async {
    try {
      final st = await PhotoManager.requestPermissionExtend();
      final ok = st.isAuth || st.hasAccess;
      galleryOn = ok;
      await _save('dev_gallery', ok);
      return ok;
    } catch (_) {
      return false;
    }
  }

  static Future<void> disconnectContacts() async {
    contactsOn = false;
    _cache = null;
    await _save('dev_contacts', false);
  }

  static Future<void> disconnectGallery() async {
    galleryOn = false;
    await _save('dev_gallery', false);
  }

  // ---------- talking to the backend ----------

  static Future<Map<String, String>> _headers() async {
    var token = '';
    try {
      token = await AttachmentPipeline.accessToken();
    } catch (_) {}
    return {
      'content-type': 'application/json',
      'x-app-token': appToken,
      if (token.isNotEmpty) 'authorization': 'Bearer $token',
    };
  }

  static final RegExp _words = RegExp(
    r'contact|number|phone|call|dial|photo|picture|pic\b|image|gallery|screenshot|selfie|नंबर|नम्बर|फोन|फ़ोन|कॉन्टैक्ट|कांटेक्ट|संपर्क|कॉल|फोटो|फ़ोटो|तस्वीर|गैलरी|स्क्रीनशॉट|ফোন|নম্বর|ছবি|কন্টাক্ট|গ্যালারি',
    caseSensitive: false,
  );

  // A cheap check first, so normal chat never waits for an extra AI call.
  static bool maybe(String text) => (contactsOn || galleryOn) && _words.hasMatch(text);

  static Future<Map<String, dynamic>?> plan(String text) async {
    try {
      final r = await http
          .post(
            Uri.parse('$backendUrl/device/plan'),
            headers: await _headers(),
            body: jsonEncode({
              'text': text,
              'caps': {'contacts': contactsOn, 'gallery': galleryOn},
            }),
          )
          .timeout(const Duration(seconds: 15));
      if (r.statusCode != 200) return null;
      final j = jsonDecode(r.body);
      if (j is! Map) return null;
      final m = Map<String, dynamic>.from(j);
      return m['tool'] == null || m['tool'] == 'none' ? null : m;
    } catch (_) {
      return null;
    }
  }

  static Future<String?> answer(String text, String tool, Object? result) async {
    try {
      final r = await http
          .post(
            Uri.parse('$backendUrl/device/answer'),
            headers: await _headers(),
            body: jsonEncode({'text': text, 'tool': tool, 'result': result}),
          )
          .timeout(const Duration(seconds: 30));
      final j = jsonDecode(r.body);
      if (j is Map && j['reply'] != null) return j['reply'].toString();
    } catch (_) {}
    return null;
  }

  // ---------- contacts ----------

  static List<Contact>? _cache;
  static DateTime _cacheAt = DateTime.fromMillisecondsSinceEpoch(0);

  static Future<List<Contact>> _all() async {
    if (_cache != null && DateTime.now().difference(_cacheAt).inMinutes < 3) return _cache!;
    final list = await FlutterContacts.getContacts(withProperties: true, withPhoto: false);
    _cache = list;
    _cacheAt = DateTime.now();
    return list;
  }

  static String _norm(String s) => s.toLowerCase().replaceAll(RegExp(r'[\s\.\-_]+'), '');
  static String _digits(String s) => s.replaceAll(RegExp(r'[^0-9]'), '');

  // Up to [max] contacts matching a name (either spelling) or part of a number.
  static Future<List<Map<String, dynamic>>> searchContacts(String query, {String alt = '', int max = 5}) async {
    if (!contactsOn) return [];
    final keys = <String>[_norm(query), if (alt.trim().isNotEmpty) _norm(alt)].where((k) => k.isNotEmpty).toList();
    if (keys.isEmpty) return [];
    final digits = _digits(query);

    final all = await _all();
    final out = <Map<String, dynamic>>[];

    for (final c in all) {
      final name = _norm(c.displayName);
      final nick = _norm(c.name.nickname);
      var hit = keys.any((k) => name.contains(k) || (nick.isNotEmpty && nick.contains(k)));
      if (!hit && digits.length >= 4) {
        hit = c.phones.any((p) => _digits(p.number).contains(digits));
      }
      if (!hit) continue;

      out.add({
        'name': c.displayName,
        'phones': c.phones.map((p) => p.number).toSet().take(4).toList(),
        'emails': c.emails.map((e) => e.address).toSet().take(3).toList(),
      });
      if (out.length >= max) break;
    }
    return out;
  }

  // Short text for the Gmail assistant: contacts whose name appears in the message.
  static Future<String> contactHints(String text) async {
    if (!contactsOn) return '';
    try {
      final words = text
          .split(RegExp(r'[\s,.;:!?()]+'))
          .map((w) => w.trim())
          .where((w) => w.length >= 3)
          .toSet()
          .take(12);
      final lines = <String>[];
      final seen = <String>{};
      for (final w in words) {
        for (final c in await searchContacts(w, max: 3)) {
          final emails = (c['emails'] as List);
          if (emails.isEmpty || !seen.add(c['name'].toString())) continue;
          lines.add('${c['name']}: ${emails.join(', ')}');
          if (lines.length >= 8) return lines.join('\n');
        }
      }
      return lines.join('\n');
    } catch (_) {
      return '';
    }
  }

  static Future<bool> addContact(String name, String phone, String email) async {
    try {
      if (!await FlutterContacts.requestPermission(readonly: false)) return false;
      final c = Contact()
        ..name.first = name
        ..phones = [Phone(phone)]
        ..emails = email.trim().isEmpty ? [] : [Email(email.trim())];
      await FlutterContacts.insertContact(c);
      _cache = null;
      return true;
    } catch (_) {
      return false;
    }
  }

  // Opens the phone's dialer with the number filled in (the user presses the call button).
  static Future<bool> dial(String number) async {
    try {
      return await launchUrl(Uri(scheme: 'tel', path: number.replaceAll(' ', '')));
    } catch (_) {
      return false;
    }
  }

  // ---------- gallery ----------

  static Future<List<AssetPathEntity>> _albums() async {
    final st = await PhotoManager.requestPermissionExtend();
    if (!(st.isAuth || st.hasAccess)) return [];
    return PhotoManager.getAssetPathList(type: RequestType.image);
  }

  static DateTime? _date(String s, {bool endOfDay = false}) {
    final d = DateTime.tryParse(s);
    if (d == null) return null;
    return endOfDay ? DateTime(d.year, d.month, d.day, 23, 59, 59) : DateTime(d.year, d.month, d.day);
  }

  // Photos matching album / dates, newest first (up to [limit]).
  static Future<List<AssetEntity>> findPhotos({
    String album = '',
    String since = '',
    String until = '',
    int limit = 12,
  }) async {
    if (!galleryOn) return [];
    final paths = await _albums();
    if (paths.isEmpty) return [];

    AssetPathEntity? path;
    if (album.isNotEmpty) {
      for (final p in paths) {
        if (p.name.toLowerCase().contains(album)) {
          path = p;
          break;
        }
      }
    }
    path ??= paths.firstWhere((p) => p.isAll, orElse: () => paths.first);

    final from = _date(since);
    final to = _date(until, endOfDay: true);

    final assets = await path.getAssetListPaged(page: 0, size: 300); // newest first
    final out = <AssetEntity>[];

    for (final a in assets) {
      final t = a.createDateTime;
      if (from != null && t.isBefore(from)) continue;
      if (to != null && t.isAfter(to)) continue;
      out.add(a);
      if (out.length >= limit) break;
    }
    return out;
  }

  // Turns chosen gallery photos into attachments for the normal attachment flow.
  static Future<List<ZaraAttachment>> toAttachments(List<AssetEntity> assets) async {
    final out = <ZaraAttachment>[];
    for (final a in assets) {
      final f = await a.file;
      if (f == null) continue;
      final size = await f.length();
      final name = f.path.split(Platform.pathSeparator).last;
      out.add(ZaraAttachment.create(name: name, path: f.path, size: size));
    }
    return out;
  }

  // Local file paths of chosen photos (for showing them in the chat).
  static Future<List<String>> pathsOf(List<AssetEntity> assets) async {
    final out = <String>[];
    for (final a in assets) {
      final f = await a.file;
      if (f != null) out.add(f.path);
    }
    return out;
  }

  // Deletes photos. Android shows its own confirmation box. Returns how many were deleted.
  static Future<int> deletePhotos(List<AssetEntity> assets) async {
    if (assets.isEmpty) return 0;
    try {
      final ids = assets.map((a) => a.id).toList();
      final done = await PhotoManager.editor.deleteWithIds(ids);
      return done.length;
    } catch (_) {
      return 0;
    }
  }

  static Future<int> deletePhotosByIds(List<String> ids) async {
    try {
      final done = await PhotoManager.editor.deleteWithIds(ids);
      return done.length;
    } catch (_) {
      return 0;
    }
  }

  // Saves an image (for example one Zara made or edited) as a NEW photo in the gallery.
  static Future<bool> saveToGallery(String filePath) async {
    try {
      final st = await PhotoManager.requestPermissionExtend();
      if (!(st.isAuth || st.hasAccess)) return false;
      final name = 'zara_${DateTime.now().millisecondsSinceEpoch}.${filePath.contains('.') ? filePath.split('.').last : 'png'}';
      final e = await PhotoManager.editor.saveImageWithPath(
        filePath,
        title: name,
        relativePath: 'Pictures/Zara',
      );
      return e != null;
    } catch (_) {
      return false;
    }
  }

  static Future<Map<String, dynamic>> galleryInfo() async {
    final paths = await _albums();
    if (paths.isEmpty) return {'photos': 0, 'albums': <String>[]};

    final all = paths.firstWhere((p) => p.isAll, orElse: () => paths.first);
    final total = await all.assetCountAsync;
    final latest = await all.getAssetListPaged(page: 0, size: 1);
    final now = DateTime.now();
    final startToday = DateTime(now.year, now.month, now.day);
    final recent = await all.getAssetListPaged(page: 0, size: 200);
    final today = recent.where((a) => !a.createDateTime.isBefore(startToday)).length;

    return {
      'total_photos': total,
      'photos_today': today,
      'latest_photo_time': latest.isEmpty ? '' : latest.first.createDateTime.toIso8601String(),
      'albums': [
        for (final p in paths.where((p) => !p.isAll).take(15)) {'name': p.name, 'count': await p.assetCountAsync},
      ],
    };
  }
}

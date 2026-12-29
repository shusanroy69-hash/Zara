import 'dart:convert';
import 'dart:io';

import 'package:device_calendar/device_calendar.dart' as dc;
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:google_mlkit_image_labeling/google_mlkit_image_labeling.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:url_launcher/url_launcher.dart';

import 'attachment_models.dart';
import 'attachment_pipeline.dart';
import 'config.dart';
import 'contact_match.dart';

// Phone connectors: Contacts, Gallery and the phone's own Calendar.
// Everything is read ON THE PHONE. Only the few matching items go to the AI, only when asked.
class DeviceService {
  static bool contactsOn = false;
  static bool galleryOn = false;
  static bool pcalOn = false;
  static String pcalId = '';
  static String pcalName = '';

  static Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      contactsOn = p.getBool('dev_contacts') ?? false;
      galleryOn = p.getBool('dev_gallery') ?? false;
      pcalOn = p.getBool('dev_pcal') ?? false;
      pcalId = p.getString('dev_pcal_id') ?? '';
      pcalName = p.getString('dev_pcal_name') ?? '';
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
      if (token.isNotEmpty) 'authorization': 'Bearer $token',
    };
  }

  static final RegExp _words = RegExp(
    r'contact|number|phone|call|dial|photo|picture|pic\b|image|gallery|screenshot|selfie|नंबर|नम्बर|फोन|फ़ोन|कॉन्टैक्ट|कांटेक्ट|संपर्क|कॉल|फोटो|फ़ोटो|तस्वीर|गैलरी|स्क्रीनशॉट|ফোন|নম্বর|ছবি|কন্টাক্ট|গ্যালারি',
    caseSensitive: false,
  );

  static final RegExp _calWords = RegExp(
    r'calendar|event|meeting|appointment|remind|reminder|schedule|कैलेंडर|कैलेण्डर|इवेंट|मीटिंग|अपॉइंटमेंट|रिमाइंडर|याद दिला|শিডিউল|মিটিং',
    caseSensitive: false,
  );

  static final RegExp _googleCal = RegExp(r'(google|गूगल|गुगल|গুগল)\s*(calendar|cal\b|कैलेंडर|ক্যালেন্ডার)', caseSensitive: false);

  static bool explicitGoogleCalendar(String text) => _googleCal.hasMatch(text);

  // Words that suggest a photo is wanted by what is IN it (the AI still decides).
  static final RegExp _searchWords = RegExp(r'kitn[ei]|how many|count|कितने|कितनी|গুনে|কয়টা', caseSensitive: false);

  // A cheap check first, so normal chat never waits for an extra AI call.
  static bool maybe(String text) {
    if ((contactsOn || galleryOn) && (_words.hasMatch(text) || (galleryOn && _searchWords.hasMatch(text)))) return true;
    return pcalOn && _calWords.hasMatch(text) && !explicitGoogleCalendar(text);
  }

  // The Stop button closes the running request.
  static http.Client _client = http.Client();

  static void cancel() {
    _client.close();
    _client = http.Client();
  }

  static Future<Map<String, dynamic>?> plan(String text) async {
    try {
      final r = await _client
          .post(
            Uri.parse('$backendUrl/device/plan'),
            headers: await _headers(),
            body: jsonEncode({
              'text': text,
              'caps': {
                'contacts': contactsOn,
                'gallery': galleryOn,
                'pcal': pcalOn && !explicitGoogleCalendar(text),
              },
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
      final r = await _client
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
    _prepCache.clear();
    _cacheAt = DateTime.now();
    return list;
  }

  // First names from the contacts, given to the voice-to-text engine so names are spelled right.
  static Future<String> nameHints() async {
    if (!contactsOn) return '';
    try {
      final all = await _all();
      final out = <String>[];
      final seen = <String>{};
      for (final c in all) {
        final first = c.displayName.trim().split(RegExp(r'\s+')).first;
        if (first.length < 2 || first.length > 15) continue;
        if (!RegExp(r'^[\p{L}]+$', unicode: true).hasMatch(first)) continue;
        if (seen.add(first.toLowerCase())) out.add(first);
        if (out.length >= 40) break;
      }
      return out.join(', ');
    } catch (_) {
      return '';
    }
  }

  static String _digits(String s) => s.replaceAll(RegExp(r'[^0-9]'), '');

  // Sound-spelled name words of every contact, made once and reused while the cache is fresh.
  static final Map<String, List<String>> _prepCache = {};

  static List<String> _prepOf(Contact c) {
    final key = c.id.isNotEmpty ? c.id : c.displayName;
    return _prepCache.putIfAbsent(key, () {
      final words = <String>[...ContactMatch.prep(c.displayName)];
      final nick = c.name.nickname;
      if (nick.trim().isNotEmpty) words.addAll(ContactMatch.prep(nick));
      return words;
    });
  }

  // Contacts that fit a name (any spelling, Hindi or English, even a part of it) or part of a number.
  // Best match first. Each item: name, phones, emails, score.
  static Future<List<Map<String, dynamic>>> searchContacts(
    String query, {
    String alt = '',
    int max = 6,
    double minScore = 0.72,
  }) async {
    if (!contactsOn) return [];
    final qs = <List<String>>[ContactMatch.prep(query), if (alt.trim().isNotEmpty) ContactMatch.prep(alt)]
        .where((q) => q.isNotEmpty)
        .toList();
    final digits = _digits(query);
    if (qs.isEmpty && digits.length < 4) return [];

    final all = await _all();
    final scored = <MapEntry<Contact, double>>[];

    for (final c in all) {
      var best = 0.0;
      if (digits.length >= 4 && c.phones.any((p) => _digits(p.number).contains(digits))) best = 1.0;
      if (best < 1.0) {
        final n = _prepOf(c);
        for (final q in qs) {
          final s = ContactMatch.scorePrepared(q, n);
          if (s > best) best = s;
        }
      }
      if (best >= minScore) scored.add(MapEntry(c, best));
    }

    scored.sort((a, b) => b.value.compareTo(a.value));

    return [
      for (final e in scored.take(max))
        {
          'name': e.key.displayName,
          'phones': e.key.phones.map((p) => p.number).toSet().take(4).toList(),
          'emails': e.key.emails.map((m) => m.address).toSet().take(3).toList(),
          'score': e.value,
        },
    ];
  }

  // True when the best match is clearly the one the user meant (no need to ask "which one?").
  static bool isClear(List<Map<String, dynamic>> res) {
    if (res.isEmpty) return false;
    if (res.length == 1) return true;
    final a = (res[0]['score'] as num).toDouble();
    final b = (res[1]['score'] as num).toDouble();
    return a >= 0.9 && a - b >= 0.12;
  }

  // One entry per phone number (name + number) for a numbered "which one?" list.
  static List<Map<String, dynamic>> phoneOptions(List<Map<String, dynamic>> res, {int max = 6}) {
    final out = <Map<String, dynamic>>[];
    final seen = <String>{};
    for (final c in res) {
      for (final ph in (c['phones'] as List)) {
        final d = _digits(ph.toString());
        final key = d.length > 10 ? d.substring(d.length - 10) : d;
        if (key.isEmpty || !seen.add(key)) continue;
        out.add({'name': c['name'], 'number': ph.toString(), 'emails': c['emails']});
        if (out.length >= max) return out;
      }
    }
    return out;
  }

  // Short text for the Gmail assistant: contacts whose name is mentioned in the message (fuzzy).
  static Future<String> contactHints(String text) async {
    if (!contactsOn) return '';
    try {
      final words = text
          .split(RegExp(r'[\s,.;:!?()।]+'))
          .map((w) => w.trim())
          .where((w) => w.length >= 2 && !ContactMatch.stop.contains(w.toLowerCase()) && !w.contains('@'))
          .toSet()
          .take(12);
      final lines = <String>[];
      final seen = <String>{};
      for (final w in words) {
        for (final c in await searchContacts(w, max: 3, minScore: 0.86)) {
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

  // ---------- the phone's own calendar ----------

  static final dc.DeviceCalendarPlugin _cal = dc.DeviceCalendarPlugin();
  static bool _tzReady = false;

  static tz.Location _loc() {
    if (!_tzReady) {
      tzdata.initializeTimeZones();
      _tzReady = true;
    }
    try {
      return tz.getLocation('Asia/Kolkata');
    } catch (_) {
      return tz.UTC;
    }
  }

  static Future<bool> connectPhoneCalendar() async {
    try {
      var r = await _cal.hasPermissions();
      if (!(r.isSuccess && r.data == true)) r = await _cal.requestPermissions();
      final ok = r.isSuccess && r.data == true;
      pcalOn = ok;
      await _save('dev_pcal', ok);
      return ok;
    } catch (_) {
      return false;
    }
  }

  static Future<void> disconnectPhoneCalendar() async {
    pcalOn = false;
    await _save('dev_pcal', false);
  }

  // Calendars on the phone that can be written to: [{id, name, account}].
  static Future<List<Map<String, String>>> phoneCalendars() async {
    try {
      final r = await _cal.retrieveCalendars();
      if (!(r.isSuccess && r.data != null)) return [];
      return [
        for (final c in r.data!)
          if (c.isReadOnly != true && (c.id ?? '').isNotEmpty)
            {'id': c.id!, 'name': c.name ?? 'Calendar', 'account': c.accountName ?? ''},
      ];
    } catch (_) {
      return [];
    }
  }

  static Future<void> setPhoneCalendar(String id, String name) async {
    pcalId = id;
    pcalName = name;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString('dev_pcal_id', id);
      await p.setString('dev_pcal_name', name);
    } catch (_) {}
  }

  static Future<String> _writableCalendarId() async {
    final list = await phoneCalendars();
    if (list.isEmpty) return '';
    if (pcalId.isNotEmpty && list.any((c) => c['id'] == pcalId)) return pcalId;
    return list.first['id']!;
  }

  static DateTime? _parseLocal(String s) {
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})(?:[T ](\d{2}):(\d{2}))?').firstMatch(s);
    if (m == null) return null;
    return DateTime(
      int.parse(m.group(1)!),
      int.parse(m.group(2)!),
      int.parse(m.group(3)!),
      int.tryParse(m.group(4) ?? '') ?? 0,
      int.tryParse(m.group(5) ?? '') ?? 0,
    );
  }

  static String _fmt(DateTime d, {bool time = true}) {
    String two(int v) => v.toString().padLeft(2, '0');
    final day = '${d.year}-${two(d.month)}-${two(d.day)}';
    return time ? '$day ${two(d.hour)}:${two(d.minute)}' : day;
  }

  // Adds an event to the phone calendar. Returns a short result map (ok / error).
  static Future<Map<String, dynamic>> addPhoneEvent({
    required String title,
    required String start,
    String end = '',
    bool allDay = false,
    String location = '',
    String notes = '',
    int reminderMin = 30,
  }) async {
    try {
      final s = _parseLocal(start);
      if (s == null) return {'ok': false, 'error': 'bad_date'};
      final calId = await _writableCalendarId();
      if (calId.isEmpty) return {'ok': false, 'error': 'no_calendar'};

      var e = end.isEmpty ? null : _parseLocal(end);
      final loc = _loc();

      tz.TZDateTime t(DateTime d) => tz.TZDateTime(loc, d.year, d.month, d.day, d.hour, d.minute);

      late final tz.TZDateTime ts;
      late final tz.TZDateTime te;
      if (allDay) {
        final day = DateTime(s.year, s.month, s.day);
        ts = t(day);
        te = t(day.add(const Duration(days: 1)));
      } else {
        e ??= s.add(const Duration(hours: 1));
        if (!e.isAfter(s)) e = s.add(const Duration(hours: 1));
        ts = t(s);
        te = t(e);
      }

      final ev = dc.Event(
        calId,
        title: title,
        start: ts,
        end: te,
        allDay: allDay,
        location: location.isEmpty ? null : location,
        description: notes.isEmpty ? null : notes,
        reminders: reminderMin > 0 ? [dc.Reminder(minutes: reminderMin)] : null,
      );

      final r = await _cal.createOrUpdateEvent(ev);
      if (r == null || !(r.isSuccess && (r.data ?? '').isNotEmpty)) {
        return {'ok': false, 'error': 'save_failed'};
      }
      return {
        'ok': true,
        'title': title,
        'start': allDay ? _fmt(s, time: false) : _fmt(s),
        'end': allDay ? '' : _fmt(e!),
        'all_day': allDay,
        'location': location,
        'reminder_min': reminderMin,
        'calendar': pcalName,
      };
    } catch (_) {
      return {'ok': false, 'error': 'save_failed'};
    }
  }

  // Events between two dates (YYYY-MM-DD; empty = today).
  static Future<List<Map<String, dynamic>>> listPhoneEvents(String from, String to) async {
    try {
      final f = _parseLocal(from) ?? DateTime.now();
      final t0 = _parseLocal(to) ?? f;
      final start = DateTime(f.year, f.month, f.day);
      final stop = DateTime(t0.year, t0.month, t0.day, 23, 59, 59);

      final cals = await _cal.retrieveCalendars();
      if (!(cals.isSuccess && cals.data != null)) return [];

      final out = <Map<String, dynamic>>[];
      final seen = <String>{};
      for (final c in cals.data!.take(12)) {
        if ((c.id ?? '').isEmpty) continue;
        final r = await _cal.retrieveEvents(c.id, dc.RetrieveEventsParams(startDate: start, endDate: stop));
        if (!(r.isSuccess && r.data != null)) continue;
        for (final e in r.data!) {
          if (e.start == null) continue;
          final st = DateTime.fromMillisecondsSinceEpoch(e.start!.millisecondsSinceEpoch);
          final en = e.end == null ? null : DateTime.fromMillisecondsSinceEpoch(e.end!.millisecondsSinceEpoch);
          final key = '${e.title}|${st.millisecondsSinceEpoch}';
          if (!seen.add(key)) continue;
          out.add({
            'title': e.title ?? '(no title)',
            'start': _fmt(st, time: e.allDay != true),
            'end': en == null || e.allDay == true ? '' : _fmt(en),
            'all_day': e.allDay == true,
            'location': e.location ?? '',
            '_t': st.millisecondsSinceEpoch,
          });
        }
      }
      out.sort((a, b) => (a['_t'] as int).compareTo(b['_t'] as int));
      for (final o in out) {
        o.remove('_t');
      }
      return out.take(30).toList();
    } catch (_) {
      return [];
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

  // ---------- gallery: find photos by what is in them ----------
  // Zara looks at the photos ON THE PHONE (Google ML Kit: objects/scenes + text in the picture).
  // Nothing is uploaded. The result is remembered on the phone, so the next search is quick.
  // It cannot tell WHO is in a photo.

  static Map<String, String>? _photoIndex;

  static Future<File> _indexFile() async {
    final d = await getApplicationDocumentsDirectory();
    return File('${d.path}${Platform.pathSeparator}zara_photo_index.json');
  }

  static Future<Map<String, String>> _loadIndex() async {
    if (_photoIndex != null) return _photoIndex!;
    final m = <String, String>{};
    try {
      final f = await _indexFile();
      if (await f.exists()) {
        final j = jsonDecode(await f.readAsString());
        if (j is Map) j.forEach((k, v) => m[k.toString()] = v.toString());
      }
    } catch (_) {}
    _photoIndex = m;
    return m;
  }

  static Future<void> _saveIndex() async {
    try {
      final f = await _indexFile();
      await f.writeAsString(jsonEncode(_photoIndex ?? {}));
    } catch (_) {}
  }

  static Future<void> clearPhotoIndex() async {
    _photoIndex = {};
    try {
      final f = await _indexFile();
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }

  // Finds photos whose objects / text match any of [terms].
  // [budget] = how many NEW photos may be analysed in this search (the rest stay for the next search).
  static Future<Map<String, dynamic>> searchGallery({
    required List<String> terms,
    String since = '',
    String until = '',
    int window = 1500,
    int budget = 400,
    void Function(int done, int total)? onProgress,
    bool Function()? cancelled,
  }) async {
    final paths = await _albums();
    if (paths.isEmpty) return {'ok': false, 'error': 'no_access'};

    final all = paths.firstWhere((p) => p.isAll, orElse: () => paths.first);
    final totalPhotos = await all.assetCountAsync;
    final assets = await all.getAssetListPaged(page: 0, size: window);

    final from = _date(since);
    final to = _date(until, endOfDay: true);
    final inRange = <AssetEntity>[];
    for (final a in assets) {
      final t = a.createDateTime;
      if (from != null && t.isBefore(from)) continue;
      if (to != null && t.isAfter(to)) continue;
      inRange.add(a);
    }

    final index = await _loadIndex();
    final todo = inRange.where((a) => !index.containsKey(a.id)).take(budget).toList();

    if (todo.isNotEmpty) {
      final labeler = ImageLabeler(options: ImageLabelerOptions(confidenceThreshold: 0.5));
      final reader = TextRecognizer(script: TextRecognitionScript.latin);
      final tmp = await getTemporaryDirectory();
      final file = File('${tmp.path}${Platform.pathSeparator}zara_scan.jpg');
      var done = 0;

      try {
        for (final a in todo) {
          if (cancelled != null && cancelled()) break;
          var line = '';
          try {
            final bytes = await a.thumbnailDataWithSize(const ThumbnailSize(640, 640));
            if (bytes != null) {
              await file.writeAsBytes(bytes, flush: true);
              final input = InputImage.fromFilePath(file.path);
              final labels = await labeler.processImage(input);
              final text = await reader.processImage(input);
              line = '${labels.map((l) => l.label.toLowerCase()).join(' ')} | '
                  '${text.text.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim()}';
              if (line.length > 400) line = line.substring(0, 400);
            }
          } catch (_) {
            line = ''; // unreadable photo: remembered as "nothing found"
          }
          index[a.id] = line.isEmpty ? '-' : line;
          done++;
          if (done % 25 == 0) await _saveIndex();
          if (onProgress != null) onProgress(done, todo.length);
        }
      } finally {
        await labeler.close();
        await reader.close();
        await _saveIndex();
        try {
          if (await file.exists()) await file.delete();
        } catch (_) {}
      }
    }

    // Matching: any term inside the remembered labels/text (also without a trailing "s").
    final keys = <String>{};
    for (final t in terms) {
      final w = t.trim().toLowerCase();
      if (w.length < 2) continue;
      keys.add(w);
      if (w.length > 3 && w.endsWith('s')) keys.add(w.substring(0, w.length - 1));
    }

    final matches = <AssetEntity>[];
    var scanned = 0;
    for (final a in inRange) {
      final line = index[a.id];
      if (line == null) continue;
      scanned++;
      if (keys.any((k) => line.contains(k))) matches.add(a);
    }

    return {
      'ok': true,
      'matches': matches,
      'scanned': scanned,
      'in_range': inRange.length,
      'total_photos': totalPhotos,
      'partial': scanned < inRange.length || (from == null && to == null && assets.length < totalPhotos),
    };
  }
}

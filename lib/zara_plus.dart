import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'contact_match.dart';
import 'extra_service.dart';
import 'music_player.dart';
import 'schedule_service.dart';
import 'zara_player.dart';

// ======================================================================
//  ZARA PLUS
//  Song sleep timer, "my song list", Gmail alerts, volume, brightness,
//  Wi-Fi / data / Bluetooth panels, opening a contact, and the digital assistant.
// ======================================================================
class ZaraPlus {
  static const _ch = MethodChannel('zara/plus');

  // Goes up each time Zara is opened as the phone's digital assistant.
  static final ValueNotifier<int> assist = ValueNotifier(0);
  // Goes up when the panel leaves the screen.
  static final ValueNotifier<int> hidden = ValueNotifier(0);
  // true while the chat history drawer is open (the bottom tabs step aside)
  static final ValueNotifier<bool> drawerOpen = ValueNotifier(false);
  static const fastVoiceKey = 'zara_fast_voice';

  static Future<bool> _yes(String method, [Map<String, dynamic>? args]) async {
    try {
      return await _ch.invokeMethod(method, args) == true;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> agentOn() => _yes('agentGet');
  static Future<void> setAgent(bool on) => _yes('agentSet', {'on': on});
  static Future<bool> overlayAllowed() => _yes('overlayAllowed');
  static Future<void> askOverlay() => _yes('overlayAsk');
  static Future<void> overlayShow() => _yes('overlayShow');
  static Future<void> openAssistSettings() => _yes('assistSettings');
  static Future<void> dropPanelEngine() => _yes('dropEngine');

  static Future<String> addTile() async {
    try {
      return (await _ch.invokeMethod('addTile') ?? 'unsupported').toString();
    } catch (_) {
      return 'unsupported';
    }
  }

  // Once at app start, for people who have not allowed it yet.
  static bool _asked = false;
  static Future<void> askOverlayOnce(BuildContext context) async {
    if (_asked) return;
    _asked = true;
    bool allowed = true;
    try {
      allowed = await _ch.invokeMethod('overlayAllowed') == true;
    } catch (_) {}
    if (allowed || !context.mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Display over other apps'),
        content: const Text('Allow this so Zara can open apps for you and show a small "Back to Zara" strip on top of them.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Not now')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Allow')),
        ],
      ),
    );
    if (ok == true) await askOverlay();
  }

  static Future<void> init() async {
    _ch.setMethodCallHandler((call) async {
      if (call.method == 'assist') await _takeAssist();
      if (call.method == 'hidden') hidden.value++;
    });
    await _takeAssist();
  }

  static Future<void> _takeAssist() async {
    try {
      if (await _ch.invokeMethod('takeAssist') == true) assist.value++;
    } catch (_) {}
  }

  static bool _has(String t, String p) => RegExp(p, caseSensitive: false).hasMatch(t);

  // null = not a Zara Plus command. '' = done, nothing to write in the chat.
  static Future<String?> handle(BuildContext context, String text) async {
    final t = text.trim();
    if (t.isEmpty || t.length > 100) return null;
    return await _closeIt(t) ??
        await _torch(t) ??
        await _sleep(t) ??
        (context.mounted ? await _myList(context, t) : null) ??
        (context.mounted ? await _mailAlert(context, t) : null) ??
        await _volumeOrBrightness(t) ??
        await _radio(t) ??
        await _page(t) ??
        (context.mounted ? await _contact(context, t) : null);
  }

  static Future<void> openApp() async {
    try {
      await _ch.invokeMethod('openMain');
    } catch (_) {}
  }

  // "assistant बंद करो" closes the panel.
  static Future<String?> _closeIt(String t) async {
    if (!_has(t, r'(assistant|असिस्टेंट|पैनल|panel)\s*(को\s+)?(बंद|close|band)|^close (the )?(assistant|panel)$')) return null;
    try {
      if (await _ch.invokeMethod('closePanel') == true) return '';
    } catch (_) {}
    return null;
  }

  // ---------- flashlight ----------
  static Future<String?> _torch(String t) async {
    if (!_has(t, r'torch|flash ?light|टॉर्च|टार्च|फ़?्लैश ?लाइट')) return null;
    bool on;
    if (_has(t, r'बंद|ऑफ|बुझा|\boff\b|\bband\b|\bbujha\w*')) {
      on = false;
    } else if (_has(t, r'ऑन|जला|चालू|खोल|\bon\b|\bjala\w*|\bchalu\b|\bkhol\w*')) {
      on = true;
    } else {
      return null;
    }
    try {
      if (await _ch.invokeMethod('torch', {'on': on}) != true) return 'Flashlight नहीं चल सकी।';
    } catch (_) {
      return 'Flashlight नहीं चल सकी।';
    }
    return on ? 'Flashlight चालू कर दी।' : 'Flashlight बंद कर दी।';
  }

  // ---------- settings Zara cannot change herself: open the right page ----------
  // [words, Android settings page, needs the word "settings" too]
  static const _pages = <List<Object>>[
    [r'aeroplane|airplane|flight mode|एरोप्लेन|एयरप्लेन|ऐरोप्लेन|हवाई जहाज|फ़?्लाइट मोड', 'android.settings.AIRPLANE_MODE_SETTINGS', false],
    [r'hot ?spot|हॉटस्पॉट|टेदरिंग|tether', 'android.settings.TETHER_SETTINGS', false],
    [r'\blocation\b|\bgps\b|लोकेशन', 'android.settings.LOCATION_SOURCE_SETTINGS', false],
    [r'do not disturb|\bdnd\b|डिस्टर्ब', 'android.settings.ZEN_MODE_SETTINGS', false],
    [r'battery saver|power sav|बैटरी सेवर|पावर सेविंग', 'android.settings.BATTERY_SAVER_SETTINGS', false],
    [r'\bnfc\b', 'android.settings.NFC_SETTINGS', false],
    [r'dark mode|डार्क मोड', 'android.settings.DISPLAY_SETTINGS', false],
    [r'display|screen|डिस्प्ले|स्क्रीन', 'android.settings.DISPLAY_SETTINGS', true],
    [r'sound|ringtone|साउंड|रिंगटोन', 'android.settings.SOUND_SETTINGS', true],
    [r'storage|स्टोरेज', 'android.settings.INTERNAL_STORAGE_SETTINGS', true],
    [r'\bapps?\b|ऐप', 'android.settings.APPLICATION_SETTINGS', true],
    [r'language|भाषा', 'android.settings.LOCALE_SETTINGS', true],
    [r'security|सिक्योरिटी', 'android.settings.SECURITY_SETTINGS', true],
    [r'^(phone |mobile |फ़?ोन की |फ़?ोन )?(settings?|सेटिंग्स?)\b|^(settings?|सेटिंग)', 'android.settings.SETTINGS', true],
  ];

  static Future<String?> _page(String t) async {
    if (t.length > 60) return null;
    if (!_has(t, r'बंद|चालू|खोल|ऑन|ऑफ|लगा|करो|कर दो|\b(on|off|open|band|chalu|khol\w*|karo)\b')) return null;
    if (_has(t, r'कैसे|क्या|शेयर|भेज|\bshare\b|\bsend\b|\bhow\b|\bwhy\b|\bkaise\b')) return null;
    final saysSettings = _has(t, r'settings?|सेटिंग');
    for (final p in _pages) {
      if (p[2] == true && !saysSettings) continue;
      if (!_has(t, p[0] as String)) continue;
      try {
        if (await _ch.invokeMethod('page', {'action': p[1]}) != true) return 'Setting नहीं खुली।';
      } catch (_) {
        return 'Setting नहीं खुली।';
      }
      return 'यह setting खोल दी है। वहाँ आप खुद बदल दीजिए।';
    }
    return null;
  }

  // ---------- 1. song sleep timer ----------
  static Timer? _sleepTimer;

  static Future<String?> _sleep(String t) async {
    final song = _has(t, r'\b(music|songs?|gaan\w*|gan[ae]\w*|sleep timer)\b|गान|संगीत|स्लीप टाइमर');
    if (!song) return null;
    if (_has(t, r'timer|टाइमर') && _has(t, r'cancel|रद्द|हटा|hata')) {
      _sleepTimer?.cancel();
      _sleepTimer = null;
      return 'गाना टाइमर हटा दिया।';
    }
    final m = RegExp(r'(\d{1,3})\s*(minutes?|mins?|मिनट|hours?|घंट\S*|ghant\w*)', caseSensitive: false).firstMatch(t);
    if (m == null || !_has(t, r'बंद|रोक|\bband\b|\bstop\b|\brok\w*|sleep timer|स्लीप टाइमर')) return null;
    var minutes = int.parse(m.group(1)!);
    if (_has(m.group(2)!, r'hour|घंट|ghant')) minutes *= 60;
    if (minutes < 1 || minutes > 600) return 'टाइमर 1 मिनट से 10 घंटे के बीच रखिए।';
    _sleepTimer?.cancel();
    _sleepTimer = Timer(Duration(minutes: minutes), () {
      MusicController.instance.stop();
      ZPlayer.instance.stop('music');
    });
    return 'ठीक है, $minutes मिनट बाद गाना बंद कर दूँगी। (Zara को Recent apps से न हटाएँ।)';
  }

  // ---------- 2. my song list ----------
  static String get _listKey => 'zara_songs_v1_${Supabase.instance.client.auth.currentUser?.id ?? 'none'}';

  static Future<String?> _myList(BuildContext context, String t) async {
    final name = RegExp(
      r'(मेरी सूची|meri suchi|my song list|मेरी गाना लिस्ट|meri gana list|गानों की (सूची|लिस्ट))(\s+(में|मे|mein|me)(?=\s|$))?',
      caseSensitive: false,
    );
    if (!name.hasMatch(t)) return null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final list = prefs.getStringList(_listKey) ?? <String>[];

    if (_has(t, r'जोड़|\badd\b|\bjod\w*|डाल|\bdaal\w*')) {
      final song = t
          .replaceFirst(name, ' ')
          .replaceAll(RegExp(r'जोड़\s*(दो|दें|ो)?|डाल\s*(दो|ो)?|\badd\b|\bjod\w*(\s+do)?\b|\bdaal\w*(\s+do)?\b', caseSensitive: false), ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim()
          .replaceFirst(RegExp(r'^(to|में)\s+|\s+(to|को|गाना|song)$', caseSensitive: false), '')
          .trim();
      if (song.length < 2) return 'कौन सा गाना जोड़ूँ? जैसे: "मेरी सूची में Kesariya जोड़ो"';
      list.remove(song);
      list.add(song);
      await prefs.setStringList(_listKey, list);
      return '"$song" आपकी सूची में जोड़ दिया (${list.length} गाने)।';
    }

    if (_has(t, r'दिखा|हटा|\bshow\b|\bdikha\w*|\bdelete\b|\bhata\w*')) {
      if (!context.mounted) return '';
      await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, set) => AlertDialog(
            title: const Text('My song list'),
            content: SizedBox(
              width: double.maxFinite,
              child: list.isEmpty
                  ? const Text('The list is empty.')
                  : ListView(
                      shrinkWrap: true,
                      children: [
                        for (final s in list)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(s),
                            trailing: IconButton(
                              icon: const Icon(Icons.delete_outline),
                              onPressed: () async {
                                set(() => list.remove(s));
                                await prefs.setStringList(_listKey, list);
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
      return '';
    }

    if (_has(t, r'चला|बजा|सुना|\bplay\b|\bchala\w*|\bbaja\w*|\bsuna\w*')) {
      if (list.isEmpty) return 'आपकी सूची खाली है। पहले कहिए: "मेरी सूची में Kesariya जोड़ो"';
      final videos = <Map<String, String>>[];
      for (final song in list.take(15)) {
        final found = await ExtraService.ytQueue(song, [for (final v in videos) v['id'] ?? '']);
        if (found.isNotEmpty) videos.add(found.first);
      }
      if (videos.isEmpty) return 'गाने नहीं मिले। Skills में YouTube चालू है या नहीं, और internet देखिए।';
      await ZPlayer.instance.stop('music');
      MusicController.instance.playList(videos, 0);
      return 'आपकी सूची चला रही हूँ (${videos.length} गाने)।';
    }
    return null;
  }

  // ---------- 3. Gmail alerts ----------
  static Future<String?> _mailAlert(BuildContext context, String t) async {
    if (!_has(t, r'\b(g?mail|e-?mail)\b|ईमेल|मेल')) return null;

    if (_has(t, r'(alert|अलर्ट)') && _has(t, r'दिखा|हटा|लिस्ट|\bshow\b|\blist\b|\bdelete\b|\bdikha\w*|\bhata\w*')) {
      try {
        final j = await ScheduleService.api('/schedule/watches', {});
        final items = (j['items'] as List? ?? []).whereType<Map>().toList();
        if (!context.mounted) return '';
        await showDialog<void>(
          context: context,
          builder: (ctx) => StatefulBuilder(
            builder: (ctx, set) => AlertDialog(
              title: const Text('Mail alerts'),
              content: SizedBox(
                width: double.maxFinite,
                child: items.isEmpty
                    ? const Text('No alerts.')
                    : ListView(
                        shrinkWrap: true,
                        children: [
                          for (final it in items)
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(((it['payload'] as Map?)?['from'] ?? '').toString()),
                              trailing: IconButton(
                                icon: const Icon(Icons.delete_outline),
                                onPressed: () async {
                                  try {
                                    await ScheduleService.api('/schedule/delete', {'id': it['id']});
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
        return '';
      } catch (e) {
        return e is String ? e : 'अलर्ट की सूची नहीं खुली। Internet देखिए।';
      }
    }

    final wantsAlert = _has(t, r'alert|अलर्ट|बताना|बता देना|\bbatana\b|\bbata dena\b|\bnotify\b|\btell me when\b') &&
        _has(t, r'आए|आये|\baa?ye\b|\baae\b|\bfrom\b|alert|अलर्ट');
    if (!wantsAlert || _has(t, r'भेज|लिख|\bsend\b|\bwrite\b|\bbhej\w*|\blikh\w*')) return null;

    var from = RegExp(r'[\w.+-]+@[\w-]+\.[\w.-]+').firstMatch(t)?.group(0) ?? '';
    if (from.isEmpty) {
      from = RegExp(r'\bfrom\s+([^,]+?)(\s+(comes|arrives|aaye|then)\b|$)', caseSensitive: false).firstMatch(t)?.group(1) ?? '';
    }
    if (from.isEmpty) {
      from = RegExp(r'^(.+?)\s+(से|की|का|se|ki|ka)\s+(कोई\s+|koi\s+|नई\s+|nayi\s+)?(g?mail|e-?mail|ईमेल|मेल)', caseSensitive: false)
              .firstMatch(t)
              ?.group(1) ??
          '';
    }
    from = from.trim();
    if (from.length < 2) return 'किसकी ईमेल पर बताऊँ? जैसे: "school@gmail.com से मेल आए तो बताना"';
    try {
      await ScheduleService.api('/schedule/watch', {'from': from});
      return 'ठीक है। "$from" की नई ईमेल आने पर notification भेजूँगी (करीब 5 मिनट के अंदर)। देखने या हटाने के लिए कहिए: "मेल अलर्ट दिखाओ"';
    } catch (e) {
      return e is String ? e : 'अलर्ट सेव नहीं हुआ। Internet देखिए।';
    }
  }

  // ---------- 5 and 6. volume and brightness ----------
  static Future<String?> _volumeOrBrightness(String t) async {
    final volume = _has(t, r'\bvolume\b|वॉल्यूम|वोल्यूम|आवाज़ |आवाज |\baa?waa?z\b');
    final bright = _has(t, r'\bbrightness\b|ब्राइटनेस|रोशनी');
    if (!volume && !bright) return null;
    if (!_has(t, r'करो|कर दो|करें|रखो|\bkaro\b|\bkar do\b|\bset\b|\brakho\b|%|percent|प्रतिशत')) return null;
    int? pct;
    final n = RegExp(r'\d{1,3}').firstMatch(t);
    if (n != null) pct = int.parse(n.group(0)!);
    if (pct == null && _has(t, r'\bfull\b|फुल|पूरा|पूरी')) pct = 100;
    if (pct == null && volume && _has(t, r'\bmute\b|म्यूट')) pct = 0;
    if (pct == null || pct > 100) return null;

    try {
      final r = await _ch.invokeMethod(volume ? 'volume' : 'brightness', {'percent': pct});
      if (r == 'permission') {
        return 'मैंने एक setting खोली है। वहाँ Zara को अनुमति दीजिए, फिर वही बात दोबारा कहिए।';
      }
      if (r != 'ok') return 'यह setting बदली नहीं जा सकी।';
    } catch (_) {
      return 'यह setting बदली नहीं जा सकी।';
    }
    return volume ? 'वॉल्यूम $pct% कर दिया।' : 'ब्राइटनेस $pct% कर दी।';
  }

  // ---------- 7. Wi-Fi, mobile data, Bluetooth ----------
  static Future<String?> _radio(String t) async {
    String? what;
    if (_has(t, r'wi-?fi|वाई ?फ़?ाई')) {
      what = 'wifi';
    } else if (_has(t, r'bluetooth|ब्लूटूथ')) {
      what = 'bluetooth';
    } else if (_has(t, r'mobile data|मोबाइल (डेटा|डाटा)|^(data|डेटा|डाटा)(\s|$)')) {
      what = 'data';
    }
    if (what == null) return null;
    if (!_has(t, r'\b(on|off|band|chalu|pair|connect)\b|बंद|चालू|ऑन|ऑफ|ऑफ़|पेयर|कनेक्ट|खोल|\bopen\b|\bkhol\w*')) return null;
    if (!_has(t, r'करो|कर दो|करें|खोल|\bkaro\b|\bkar do\b|\bturn\b|\bswitch\b|\bkhol\w*|\bopen\b|\b(on|off)$')) return null;
    try {
      if (await _ch.invokeMethod('panel', {'what': what}) != true) return 'Setting नहीं खुली।';
    } catch (_) {
      return 'Setting नहीं खुली।';
    }
    return 'Setting खोल दी है। वहाँ एक बार टैप कर दीजिए।';
  }

  // ---------- 8. open a contact for editing ----------
  static Future<String?> _contact(BuildContext context, String t) async {
    if (!_has(t, r'contact|कॉन्टैक्ट|कॉन्टेक्ट|कांटेक्ट|कॉन्टैक्ट') || !_has(t, r'खोल|बदल|एडिट|\bkhol\w*|\bopen\b|\bedit\b|\bbadal\w*|\brename\b')) {
      return null;
    }
    const skip = {
      'contact', 'contacts', 'कॉन्टैक्ट', 'कॉन्टैक्ट्स', 'कॉन्टेक्ट', 'कांटेक्ट', 'खोलो', 'खोल', 'दो', 'बदलो', 'बदल', 'एडिट', 'करो', 'का', 'की', 'के', 'में', 'को',
      'मेरे', 'नाम', 'नंबर', 'ऐप', 'khol', 'kholo', 'open', 'edit', 'badlo', 'badal', 'do', 'karo', 'ka', 'ki', 'ke', 'me', 'mein', 'ko', 'mere',
      'list', 'लिस्ट', 'naam', 'name', 'number', 'app', 'of', 'the', 'my', 'please', 'rename'
    };
    final name = t.split(RegExp(r'\s+')).where((w) => !skip.contains(w.toLowerCase())).join(' ').trim();
    if (name.length < 2) return null;
    try {
      if (!await FlutterContacts.requestPermission()) return 'Contacts की अनुमति चाहिए।';
      final all = await FlutterContacts.getContacts();
      final scored = [
        for (final c in all) MapEntry(c, ContactMatch.score(name, c.displayName))
      ]..sort((a, b) => b.value.compareTo(a.value));
      final good = [for (final e in scored.take(5)) if (e.value >= 0.7) e.key];
      if (good.isEmpty) return '"$name" नाम का contact नहीं मिला।';
      var pick = good.first;
      if (good.length > 1) {
        if (!context.mounted) return '';
        final chosen = await showDialog<Contact>(
          context: context,
          builder: (ctx) => SimpleDialog(
            title: const Text('Which contact?'),
            children: [for (final c in good) SimpleDialogOption(onPressed: () => Navigator.pop(ctx, c), child: Text(c.displayName))],
          ),
        );
        if (chosen == null) return '';
        pick = chosen;
      }
      await FlutterContacts.openExternalEdit(pick.id);
      return '${pick.displayName} का contact खोल दिया। बदलकर Save दबाइए।';
    } catch (_) {
      return 'Contact नहीं खुल सका।';
    }
  }
}

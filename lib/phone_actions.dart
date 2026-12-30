import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import 'device_service.dart';
import 'zara_plus.dart';

// ======================================================================
//  PHONE ACTIONS (free, no extra service):
//  alarm, timer, reminder, open an app, WhatsApp / SMS message (prefilled,
//  the user presses Send), Google Maps directions and places.
//  Everything is parsed on the phone. Nothing is sent without the user's tap.
// ======================================================================

class PhoneResult {
  final String reply;
  final bool ok;
  const PhoneResult(this.reply, {this.ok = true});
}

class PhoneActions {
  static const _ch = MethodChannel('zara/media');

  static bool _hi(String t) => RegExp(r'[\u0900-\u097F]').hasMatch(t);

  static String _digitsToAscii(String s) {
    const dev = '०१२३४५६७८९';
    final b = StringBuffer();
    for (final r in s.runes) {
      final c = String.fromCharCode(r);
      final i = dev.indexOf(c);
      b.write(i >= 0 ? '$i' : c);
    }
    return b.toString();
  }

  static String _two(int n) => n.toString().padLeft(2, '0');

  // ---------- entry ----------

  static Future<PhoneResult?> handle(String raw) async {
    final text = raw.trim();
    if (text.isEmpty || text.length > 400) return null;
    final t = _digitsToAscii(text).toLowerCase();

    final words = t.split(RegExp(r'\s+')).length;
    final question = RegExp(r'^(what|why|explain|define|difference|who|which|history|kya hota|क्या होता|समझाओ|बताओ कि)\b').hasMatch(t) ||
        RegExp(r'^(क्या होता|समझाओ|क्या है)').hasMatch(text);

    final r = _message(text, t) ??
        (words <= 14 && !question ? _maps(text, t) : null) ??
        _timeThings(text, t) ??
        _openApp(text, t);
    if (r == null) return null;
    return await r;
  }

  // ---------- alarm / timer / reminder ----------

  static final _alarmW = RegExp(r'alarm|अलार्म|alaram');
  static final _wakeW = RegExp(r'जगा देना|जगा दो|जगाना|उठा देना|उठा दो|wake me|wakeup|wake up|jaga do|jaga dena|utha do|utha dena');
  static final _timerW = RegExp(r'timer|टाइमर|stopwatch');
  static final _remW = RegExp(r'remind|reminder|रिमाइंडर|याद दिला|yaad dila|yad dila|yaad dil');

  static int? _relativeSeconds(String t) {
    if (RegExp(r'(aadha|आधा|half)\s*(ghanta|ghante|घंटा|घंटे|hour)').hasMatch(t)) return 1800;
    if (RegExp(r'(derh|dedh|डेढ़|डेढ)\s*(ghanta|ghante|घंटा|घंटे|hour)').hasMatch(t)) return 5400;
    var total = 0;
    var any = false;
    final re = RegExp(r'(\d+(?:\.\d+)?)\s*(seconds?|secs?|sec|सेकंड|सेकण्ड|minutes?|mins?|min|मिनट|मिनिट|hours?|hrs?|hr|ghante|ghanta|घंटे|घंटा)');
    for (final m in re.allMatches(t)) {
      final n = double.tryParse(m.group(1)!) ?? 0;
      final u = m.group(2)!;
      if (u.startsWith('s') || u.startsWith('स')) {
        total += n.round();
      } else if (u.startsWith('m') || u.startsWith('म')) {
        total += (n * 60).round();
      } else {
        total += (n * 3600).round();
      }
      any = true;
    }
    return any && total > 0 ? total : null;
  }

  // (hour, minute) of the next time the user means, or null
  static List<int>? _clock(String t) {
    int? h;
    int? mi;
    String? ap;

    var m = RegExp(r'(\d{1,2})\s*[:.]\s*(\d{2})\s*(a\.?m\.?|p\.?m\.?)?').firstMatch(t);
    if (m != null) {
      h = int.parse(m.group(1)!);
      mi = int.parse(m.group(2)!);
      ap = m.group(3);
    } else {
      m = RegExp(r'(\d{1,2})\s*(?:baje|bje|बजे|बजकर|bajkar|o.?clock)(?:\s*(\d{1,2})\s*(?:minute|min|मिनट))?').firstMatch(t);
      if (m != null) {
        h = int.parse(m.group(1)!);
        mi = m.group(2) != null ? int.parse(m.group(2)!) : 0;
      } else {
        m = RegExp(r'(\d{1,2})\s*(a\.?m\.?|p\.?m\.?)(?![a-z])').firstMatch(t);
        if (m != null) {
          h = int.parse(m.group(1)!);
          mi = 0;
          ap = m.group(2);
        } else {
          m = RegExp(r'(?:at|को|ko|for)\s+(\d{1,2})(?!\d)').firstMatch(t);
          if (m != null) {
            h = int.parse(m.group(1)!);
            mi = 0;
          }
        }
      }
    }
    if (h == null || mi == null || h > 24 || mi > 59) return null;

    final night = RegExp(r'raat|रात|night').hasMatch(t);
    final eve = RegExp(r'shaam|sham|शाम|evening').hasMatch(t);
    final noon = RegExp(r'dopahar|dophar|दोपहर|afternoon').hasMatch(t);
    final morn = RegExp(r'subah|subha|सुबह|morning|savere|सवेरे|bhor|भोर').hasMatch(t);

    if (ap != null) {
      final pm = ap.startsWith('p');
      if (h == 12) h = pm ? 12 : 0;
      else if (pm && h < 12) h += 12;
    } else if (h <= 12) {
      if (night) {
        h = h == 12 ? 0 : (h >= 6 ? h + 12 : h);
      } else if (eve) {
        if (h < 12) h += 12;
      } else if (noon) {
        if (h < 6) h += 12;
      } else if (morn) {
        if (h == 12) h = 0;
      } else {
        // no hint: take whichever of AM / PM comes next
        final now = DateTime.now();
        final a = DateTime(now.year, now.month, now.day, h % 12, mi);
        final p = DateTime(now.year, now.month, now.day, h % 12 + 12, mi);
        final first = a.isAfter(now) ? a : (p.isAfter(now) ? p : a);
        final second = first == a ? p : a;
        final pickFirst = first.isAfter(now) && (!second.isAfter(now) || first.difference(now) <= second.difference(now));
        h = (pickFirst ? first : second).hour;
      }
    }
    if (h == 24) h = 0;
    return [h, mi];
  }

  static String _fmtClock(int h, int m) {
    final ap = h >= 12 ? 'PM' : 'AM';
    final hh = h % 12 == 0 ? 12 : h % 12;
    return '$hh:${_two(m)} $ap';
  }

  static String _reminderLabel(String text) {
    var s = text
        .replaceAll(RegExp(r'remind me|reminder|रिमाइंडर|याद दिला(ना|ओ|दो)?|yaad dila(na|o|do)?', caseSensitive: false), ' ')
        .replaceAll(RegExp(r'\b(to|ki|कि|ko|को|set|laga|लगा|do|दो|please|plz|me|मुझे|mujhe)\b', caseSensitive: false), ' ')
        .replaceAll(RegExp(r'\d+\s*[:.]?\s*\d*\s*(baje|बजे|am|pm|minutes?|mins?|मिनट|hours?|घंटे|घंटा|ghante|ghanta)\s*(me|में|baad|बाद|mein)?', caseSensitive: false), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (s.isEmpty) s = 'Zara reminder';
    return s.length > 60 ? s.substring(0, 60) : s;
  }

  static Future<PhoneResult>? _timeThings(String text, String t) {
    final hi = _hi(text);
    final wantRem = _remW.hasMatch(t);
    final wantTimer = _timerW.hasMatch(t);
    final wantAlarm = _alarmW.hasMatch(t) || (_wakeW.hasMatch(t) || _wakeW.hasMatch(text)) && (_clock(t) != null || _relativeSeconds(t) != null);
    if (!wantRem && !wantTimer && !wantAlarm) return null;
    // questions about alarms / timers are for the normal chat ("what is an alarm")
    if (RegExp(r'^(what|why|how|kya|क्या|kaise|कैसे)\b').hasMatch(t) && !RegExp(r'laga|set|bana|कर दो|लगा|बना').hasMatch(t)) return null;
    return _timeAsync(text, t, hi, wantRem, wantTimer, wantAlarm);
  }

  static Future<PhoneResult> _timeAsync(String text, String t, bool hi, bool wantRem, bool wantTimer, bool wantAlarm) async {
    final rel = _relativeSeconds(t);
    final clock = _clock(t);

    // "alarms dikhao / show alarms"
    if (wantAlarm && RegExp(r'dikha|दिखा|show|list|खोल|open|kholo').hasMatch(t) && clock == null && rel == null) {
      final ok = await _special('alarms');
      return PhoneResult(ok ? (hi ? 'आपके अलार्म खोल दिए।' : 'Opened your alarms.') : (hi ? 'अलार्म नहीं खुल पाए।' : 'Could not open the alarms.'), ok: ok);
    }

    // timer, or "remind me in 10 minutes"
    if (rel != null && (wantTimer || wantRem || (wantAlarm && clock == null))) {
      final label = wantRem ? _reminderLabel(text) : 'Zara timer';
      final ok = await _call('timer', {'seconds': rel, 'message': label});
      final dur = _durText(rel, hi);
      if (!ok) return PhoneResult(hi ? 'टाइमर नहीं लग पाया।' : 'I could not set the timer on this phone.', ok: false);
      return PhoneResult(wantRem
          ? (hi ? '$dur बाद के लिए रिमाइंडर लगा दिया: "$label"।' : 'Reminder set for $dur from now: "$label".')
          : (hi ? '$dur का टाइमर शुरू हो गया।' : 'Timer started for $dur.'));
    }

    if (clock != null) {
      final label = wantRem ? _reminderLabel(text) : 'Zara';
      final ok = await _call('alarm', {'hour': clock[0], 'minute': clock[1], 'message': label});
      final when = _fmtClock(clock[0], clock[1]);
      if (!ok) return PhoneResult(hi ? 'अलार्म नहीं लग पाया।' : 'I could not set the alarm on this phone.', ok: false);
      return PhoneResult(wantRem
          ? (hi ? '$when के लिए रिमाइंडर (अलार्म) लगा दिया: "$label"।' : 'Reminder set for $when: "$label".')
          : (hi ? '$when का अलार्म लगा दिया।' : 'Alarm set for $when.'));
    }

    if (wantTimer) {
      return PhoneResult(hi ? 'कितने समय का टाइमर लगाऊँ? जैसे "10 मिनट का टाइमर"।' : 'How long should the timer be? For example "timer for 10 minutes".', ok: false);
    }
    return PhoneResult(hi ? 'किस समय का अलार्म लगाऊँ? जैसे "रात 9 बजे का अलार्म लगाओ"।' : 'What time should I set it for? For example "set an alarm for 9 pm".', ok: false);
  }

  static String _durText(int s, bool hi) {
    final h = s ~/ 3600;
    final m = (s % 3600) ~/ 60;
    final x = s % 60;
    final p = <String>[];
    if (h > 0) p.add(hi ? '$h घंटे' : '$h hr');
    if (m > 0) p.add(hi ? '$m मिनट' : '$m min');
    if (x > 0 && h == 0) p.add(hi ? '$x सेकंड' : '$x sec');
    return p.join(' ');
  }

  static Future<bool> _call(String method, Map<String, dynamic> args) async {
    try {
      return (await _ch.invokeMethod(method, args)) == true;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> _special(String what) => _call('openSpecial', {'what': what});

  // ---------- open an app ----------

  static const Map<String, List<String>> _apps = {
    'whatsapp': ['com.whatsapp', 'com.whatsapp.w4b'],
    'youtube': ['com.google.android.youtube'],
    'instagram': ['com.instagram.android'],
    'facebook': ['com.facebook.katana'],
    'telegram': ['org.telegram.messenger'],
    'gmail': ['com.google.android.gm'],
    'maps': ['com.google.android.apps.maps'],
    'chrome': ['com.android.chrome'],
    'calculator': ['com.sec.android.app.popupcalculator', 'com.google.android.calculator'],
    'clock': ['com.sec.android.app.clockpackage', 'com.google.android.deskclock'],
    'calendar': ['com.samsung.android.calendar', 'com.google.android.calendar'],
    'gallery': ['com.sec.android.gallery3d', 'com.google.android.apps.photos'],
    'photos': ['com.google.android.apps.photos', 'com.sec.android.gallery3d'],
    'playstore': ['com.android.vending'],
    'spotify': ['com.spotify.music'],
    'snapchat': ['com.snapchat.android'],
    'phonepe': ['com.phonepe.app'],
    'gpay': ['com.google.android.apps.nbu.paisa.user'],
    'paytm': ['net.one97.paytm'],
    'files': ['com.sec.android.app.myfiles', 'com.google.android.apps.nbu.files'],
    'contacts': ['com.samsung.android.contacts', 'com.google.android.contacts', 'com.android.contacts'],
    'messages': ['com.samsung.android.messaging', 'com.google.android.apps.messaging'],
    'phone': ['com.samsung.android.dialer', 'com.google.android.dialer', 'com.android.dialer'],
    'drive': ['com.google.android.apps.docs'],
    'meet': ['com.google.android.apps.tachyon'],
    'twitter': ['com.twitter.android'],
    'linkedin': ['com.linkedin.android'],
    'amazon': ['in.amazon.mShop.android.shopping'],
    'flipkart': ['com.flipkart.android'],
    'zomato': ['com.application.zomato'],
    'swiggy': ['in.swiggy.android'],
    'netflix': ['com.netflix.mediaclient'],
    'hotstar': ['in.startv.hotstar'],
  };

  static const Map<String, List<String>> _appNames = {
    'whatsapp': ['whatsapp', 'व्हाट्सएप', 'व्हाट्सऐप', 'वाट्सएप', 'व्हाट्स ऐप', 'व्हाट्स एप'],
    'youtube': ['youtube', 'यूट्यूब', 'यूटयूब'],
    'instagram': ['instagram', 'insta', 'इंस्टाग्राम', 'इंस्टा'],
    'facebook': ['facebook', 'फेसबुक'],
    'telegram': ['telegram', 'टेलीग्राम', 'टेलिग्राम'],
    'gmail': ['gmail', 'जीमेल'],
    'maps': ['google maps', 'maps', 'मैप्स', 'गूगल मैप'],
    'chrome': ['chrome', 'क्रोम'],
    'calculator': ['calculator', 'कैलकुलेटर', 'कैलक्युलेटर'],
    'clock': ['clock', 'घड़ी'],
    'calendar': ['calendar', 'कैलेंडर'],
    'gallery': ['gallery', 'गैलरी'],
    'photos': ['google photos', 'फोटोज'],
    'playstore': ['play store', 'playstore', 'प्ले स्टोर'],
    'spotify': ['spotify', 'स्पॉटिफाई'],
    'snapchat': ['snapchat', 'स्नैपचैट'],
    'phonepe': ['phonepe', 'phone pe', 'फोनपे', 'फोन पे'],
    'gpay': ['gpay', 'google pay', 'गूगल पे', 'जीपे'],
    'paytm': ['paytm', 'पेटीएम'],
    'files': ['my files', 'file manager', 'फाइल मैनेजर'],
    'contacts': ['contacts app', 'कॉन्टैक्ट्स'],
    'messages': ['messages app', 'मैसेजेस'],
    'phone': ['dialer', 'डायलर'],
    'drive': ['google drive', 'ड्राइव'],
    'meet': ['google meet', 'मीट'],
    'twitter': ['twitter', 'ट्विटर'],
    'linkedin': ['linkedin', 'लिंक्डइन'],
    'amazon': ['amazon', 'अमेज़न', 'अमेजन'],
    'flipkart': ['flipkart', 'फ्लिपकार्ट'],
    'zomato': ['zomato', 'ज़ोमैटो', 'जोमैटो'],
    'swiggy': ['swiggy', 'स्विगी'],
    'netflix': ['netflix', 'नेटफ्लिक्स'],
    'hotstar': ['hotstar', 'हॉटस्टार'],
  };

  static const Map<String, List<String>> _specialNames = {
    'camera': ['camera', 'कैमरा'],
    'settings': ['settings', 'सेटिंग', 'सेटिंग्स'],
    'wifi': ['wifi settings', 'wi-fi settings', 'वाईफाई सेटिंग'],
    'bluetooth': ['bluetooth settings', 'ब्लूटूथ सेटिंग'],
  };

  static final _openV = RegExp(r'\b(open|launch|kholo|khol|kholna)\b|खोलो|खोल दो|खोलना|खोलिए|चालू करो|ओपन');

  static Future<PhoneResult>? _openApp(String text, String t) {
    if (!_openV.hasMatch(t) && !_openV.hasMatch(text)) return null;
    if (t.split(RegExp(r'\s+')).length > 8) return null;
    final hi = _hi(text);
    for (final e in _specialNames.entries) {
      for (final n in e.value) {
        if (t.contains(n) || text.contains(n)) return _openSpecial(e.key, hi);
      }
    }
    // longest alias first so "google maps" wins over "maps"
    final cand = <MapEntry<String, String>>[];
    for (final e in _appNames.entries) {
      for (final n in e.value) {
        cand.add(MapEntry(e.key, n));
      }
    }
    cand.sort((a, b) => b.value.length.compareTo(a.value.length));
    for (final c in cand) {
      if (t.contains(c.value) || text.contains(c.value)) return _openKnown(c.key, hi);
    }
    return null;
  }

  // Apps are opened only with "Display over other apps", so the "Back to Zara" strip can be shown.
  static Future<PhoneResult?> _needOverlay(bool hi) async {
    if (await ZaraPlus.overlayAllowed()) return null;
    await ZaraPlus.askOverlay();
    return PhoneResult(
        hi
            ? 'पहले Zara को "Display over other apps" की अनुमति दीजिए, फिर वही बात दोबारा कहिए।'
            : 'First allow "Display over other apps" for Zara, then say it again.',
        ok: false);
  }

  static Future<PhoneResult> _openSpecial(String what, bool hi) async {
    if (what == 'camera') {
      final need = await _needOverlay(hi);
      if (need != null) return need;
    }
    final ok = await _special(what);
    if (ok && what == 'camera') await ZaraPlus.overlayShow();
    return PhoneResult(ok ? (hi ? 'खोल दिया।' : 'Opened.') : (hi ? 'यह नहीं खुल पाया।' : 'Could not open it.'), ok: ok);
  }

  static Future<PhoneResult> _openKnown(String key, bool hi) async {
    final need = await _needOverlay(hi);
    if (need != null) return need;
    final ok = await _call('openApp', {'packages': _apps[key]});
    if (ok) await ZaraPlus.overlayShow();
    final name = key[0].toUpperCase() + key.substring(1);
    if (ok) return PhoneResult(hi ? '$name खोल दिया।' : 'Opened $name.');
    return PhoneResult(hi ? '$name इस फ़ोन में नहीं मिला।' : '$name is not installed on this phone.', ok: false);
  }

  // ---------- WhatsApp / SMS ----------

  static final _waW = RegExp(r'whatsapp|whats app|watsapp|व्हाट्सएप|व्हाट्सऐप|वाट्सएप|वाट्सऐप|व्हाट्स ऐप|व्हाट्स एप');
  static final _smsW = RegExp(r'\bsms\b|\btext message\b|एसएमएस');
  static final _sendW = RegExp(r'message|msg|bhejo|bhej do|bhejna|send|मैसेज|मेसेज|भेजो|भेज दो|भेजना|likho|likh do|लिखो|लिख दो|bolo|बोलो|बोल दो|bol do|text');

  static Future<PhoneResult>? _message(String text, String t) {
    final wa = _waW.hasMatch(t) || _waW.hasMatch(text);
    final sms = _smsW.hasMatch(t);
    if (!wa && !sms) return null;
    if (!_sendW.hasMatch(t) && !_sendW.hasMatch(text)) return null;
    if (RegExp(r'^(what|how|why|kya|क्या|kaise|कैसे)\b').hasMatch(t) && !RegExp(r'bhejo|भेजो|send').hasMatch(t)) return null;
    return _messageAsync(text, wa);
  }

  static Future<PhoneResult> _messageAsync(String text, bool wa) async {
    final hi = _hi(text);
    String body = '';
    String rest = text;

    final q = RegExp('["“”‘’\']([^"“”‘’\']{1,500})["“”‘’\']').firstMatch(text);
    if (q != null) {
      body = q.group(1)!.trim();
      rest = text.replaceFirst(q.group(0)!, ' ');
    } else {
      final c = RegExp(r'[:：]\s*(.+)$', dotAll: true).firstMatch(text);
      if (c != null) {
        body = c.group(1)!.trim();
        rest = text.substring(0, c.start);
      }
    }

    const fillers = 'whatsapp|whats app|watsapp|pe|par|on|via|through|message|msg|massage|bhejo|bhej|do|send|sms|text|karo|kar|ki|ko|bolo|bol|likho|likh|that|tell|say|a|an|the|to|ek|'
        'व्हाट्सएप|व्हाट्सऐप|वाट्सएप|वाट्सऐप|मैसेज|मेसेज|भेजो|भेज|दो|पर|में|कि|बोलो|बोल|लिखो|लिख|को|एक|करो|कर';
    final lead = RegExp('^(?:(?:$fillers)(?:\\s+|\$))+', caseSensitive: false);
    final trail = RegExp('(?:(?:^|\\s+)(?:$fillers))+\$', caseSensitive: false);

    String strip(String s) => s.replaceFirst(lead, '').replaceFirst(trail, '').replaceAll(RegExp(r'\s+'), ' ').trim();

    String name = '';
    final ko = RegExp(r'^(.*?)\s+(?:ko|को|to)\s+(.*)$', caseSensitive: false, dotAll: true).firstMatch(rest.trim());
    if (ko != null) {
      final before = strip(ko.group(1)!);
      if (before.isNotEmpty) {
        name = before;
        if (body.isEmpty) body = ko.group(2)!;
      } else {
        // "send message to Alok hello there"
        final after = strip(ko.group(2)!);
        final parts = after.split(' ');
        if (body.isEmpty) {
          name = parts.first;
          body = parts.skip(1).join(' ');
        } else {
          name = after;
        }
      }
    } else {
      name = strip(rest);
    }

    name = strip(name);
    body = strip(body);

    String? number;
    String shown = '';

    if (name.isNotEmpty) {
      final digits = name.replaceAll(RegExp(r'[^0-9+]'), '');
      if (digits.replaceAll('+', '').length >= 10) {
        number = digits;
        shown = digits;
      } else if (DeviceService.contactsOn) {
        final res = await DeviceService.searchContacts(name);
        if (res.isNotEmpty && DeviceService.isClear(res)) {
          final phones = (res.first['phones'] as List);
          if (phones.isNotEmpty) {
            number = phones.first.toString();
            shown = (res.first['name'] ?? name).toString();
          }
        }
      }
    }

    String? norm;
    if (number != null) {
      var d = number.replaceAll(RegExp(r'[^0-9]'), '');
      if (d.length == 10) d = '91$d';
      if (d.length == 11 && d.startsWith('0')) d = '91${d.substring(1)}';
      norm = d;
    }

    Uri uri;
    if (wa) {
      uri = norm != null
          ? Uri.parse('https://wa.me/$norm${body.isNotEmpty ? '?text=${Uri.encodeComponent(body)}' : ''}')
          : Uri.parse('https://wa.me/${body.isNotEmpty ? '?text=${Uri.encodeComponent(body)}' : ''}');
    } else {
      final n = number ?? '';
      uri = Uri.parse('sms:$n${body.isNotEmpty ? '?body=${Uri.encodeComponent(body)}' : ''}');
    }

    final need = await _needOverlay(hi);
    if (need != null) return need;
    bool ok = false;
    try {
      ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
    if (ok) await ZaraPlus.overlayShow();

    final app = wa ? 'WhatsApp' : 'SMS';
    if (!ok) return PhoneResult(hi ? '$app नहीं खुल पाया।' : 'Could not open $app.', ok: false);

    final who = shown.isNotEmpty ? shown : '';
    final shownBody = body.isEmpty ? '' : (hi ? '\n\nमैसेज: "$body"' : '\n\nMessage: "$body"');
    if (who.isNotEmpty) {
      return PhoneResult(hi
          ? '$app में $who का चैट खोल दिया है, मैसेज लिखा हुआ है। भेजने के लिए Send दबाइए।$shownBody'
          : 'Opened the $app chat with $who with your message typed in. Press Send to send it.$shownBody');
    }
    if (name.isNotEmpty) {
      return PhoneResult(hi
          ? '"$name" का नंबर साफ़ नहीं मिला, इसलिए $app खोल दिया है। वहाँ से व्यक्ति चुन लीजिए और Send दबाइए।$shownBody'
          : 'I could not pin down the number for "$name", so I opened $app. Pick the person there and press Send.$shownBody');
    }
    return PhoneResult(hi
        ? '$app खोल दिया है। व्यक्ति चुनकर Send दबाइए।$shownBody'
        : 'Opened $app. Pick the person and press Send.$shownBody');
  }

  // ---------- Google Maps ----------

  static Future<PhoneResult>? _maps(String text, String t) {
    final route = RegExp(r'navigate|navigation|directions?|route|raasta|rasta|रास्ता|रूट|नेविगेट|नेविगेशन|कैसे जाऊ|कैसे जाएं|kaise jau|kaise jaun|kaise jaye|le chalo|ले चलो|le chal|कितनी दूर|kitni dur|distance').hasMatch(t) ||
        RegExp(r'नेविगेट|रास्ता|ले चलो|कैसे जा|कितनी दूर|रूट').hasMatch(text);
    final near = RegExp(r'near me|nearby|nearest|aaspaas|aas paas|paas mein|paas me|आसपास|आस-पास|नजदीक|नज़दीक|पास में|पास के').hasMatch(t) ||
        RegExp(r'आसपास|नजदीक|नज़दीक|पास में|पास के|आस-पास').hasMatch(text);
    if (!route && !near) return null;
    return _mapsAsync(text, t, route, near);
  }

  static Future<PhoneResult> _mapsAsync(String text, String t, bool route, bool near) async {
    final hi = _hi(text);

    String strip(String s) => s
        .replaceAll(RegExp(r'\b(navigate|navigation|directions?|route|raasta|rasta|kaise|jau|jaun|jaye|jana|jaana|hai|hain|ka|ki|ke|ko|tak|to|me|mein|le|chalo|chal|karo|kar|do|dikhao|batao|bata|show|get|give|find|open|google|maps|map|please|plz|mujhe|muje|i|want|need|from|se|a|the|for|how|do|can|you|distance|kitni|dur|far)\b', caseSensitive: false), ' ')
        .replaceAll(RegExp(r'रास्ता|रूट|नेविगेट|नेविगेशन|कैसे|जाऊं|जाऊँ|जाएं|जाना|है|का|की|के|को|तक|में|ले|चलो|करो|कर|दो|दिखाओ|बताओ|बता|गूगल|मैप्स|मैप|मुझे|से|कितनी|दूर|आसपास|नजदीक|नज़दीक|पास|सबसे|निकटतम'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    Uri uri;
    String msg;

    if (near && !route) {
      final what = strip(text.replaceAll(RegExp(r'near me|nearby|nearest|aaspaas|aas paas', caseSensitive: false), ' '));
      final q = what.isEmpty ? 'places' : what;
      uri = Uri.parse('https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent('$q near me')}');
      msg = hi ? 'Google Maps में "$q" आपके आसपास खोज दिया।' : 'Searching "$q" near you in Google Maps.';
    } else {
      String origin = '';
      String dest = '';
      final fromTo = RegExp(r'from\s+(.+?)\s+to\s+(.+)$', caseSensitive: false).firstMatch(text);
      final seTak = RegExp(r'^(.+?)\s+(?:se|से)\s+(.+?)(?:\s+(?:tak|तक|jane|जाने|ka|का|ke|के|ki|की|kaise|कैसे).*)?$', caseSensitive: false).firstMatch(text);
      if (fromTo != null) {
        origin = strip(fromTo.group(1)!);
        dest = strip(fromTo.group(2)!);
      } else if (seTak != null && !RegExp(r'^(mujhe|मुझे)').hasMatch(seTak.group(1)!.trim().toLowerCase())) {
        origin = strip(seTak.group(1)!);
        dest = strip(seTak.group(2)!);
      } else {
        dest = strip(text);
      }
      if (dest.isEmpty) {
        return PhoneResult(hi ? 'कहाँ जाना है? जैसे "Agartala का रास्ता दिखाओ"।' : 'Where do you want to go? For example "directions to Agartala".', ok: false);
      }
      final mode = RegExp(r'walk|पैदल|paidal').hasMatch(t) || text.contains('पैदल')
          ? 'walking'
          : RegExp(r'bike|bicycle|साइकिल|cycle').hasMatch(t)
              ? 'bicycling'
              : RegExp(r'bus|train|transit|ट्रेन|बस').hasMatch(t) || text.contains('ट्रेन')
                  ? 'transit'
                  : 'driving';
      uri = Uri.parse('https://www.google.com/maps/dir/?api=1&destination=${Uri.encodeComponent(dest)}&travelmode=$mode${origin.isNotEmpty ? '&origin=${Uri.encodeComponent(origin)}' : ''}');
      msg = hi
          ? 'Google Maps में "$dest" का रास्ता खोल दिया${origin.isNotEmpty ? ' ($origin से)' : ''}। दूरी और समय वहाँ दिखेगा।'
          : 'Opened Google Maps directions to "$dest"${origin.isNotEmpty ? ' from $origin' : ''}. Distance and time are shown there.';
    }

    final need = await _needOverlay(hi);
    if (need != null) return need;
    bool ok = false;
    try {
      ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
    if (ok) await ZaraPlus.overlayShow();
    return ok ? PhoneResult(msg) : PhoneResult(hi ? 'Google Maps नहीं खुल पाया।' : 'Could not open Google Maps.', ok: false);
  }
}

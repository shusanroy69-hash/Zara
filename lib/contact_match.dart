import 'dart:math' as math;

// Name matching that forgives spelling, accents and script:
// "alag", "अलग", "Alak Ghoss" and "অলক ঘোষ" are all treated as the same sound.
// Also understands answers like "1", "first one", "दूसरा वाला" when Zara shows a numbered list.
class ContactMatch {
  // Devanagari consonants U+0915..U+0939 (Bengali is the same table, 0x80 higher).
  static const List<String> _cons = [
    'k', 'kh', 'g', 'gh', 'n', 'ch', 'chh', 'j', 'jh', 'n', 't', 'th', 'd', 'dh', 'n', 't', 'th', 'd', 'dh', 'n', //
    'n', 'p', 'f', 'b', 'bh', 'm', 'y', 'r', 'r', 'l', 'l', 'l', 'v', 'sh', 'sh', 's', 'h',
  ];

  static const Map<int, String> _vowels = {
    0x905: 'a', 0x906: 'a', 0x907: 'i', 0x908: 'i', 0x909: 'u', 0x90A: 'u', 0x90B: 'ri', //
    0x90D: 'e', 0x90F: 'e', 0x910: 'ai', 0x911: 'o', 0x913: 'o', 0x914: 'au',
  };

  static const Map<int, String> _matras = {
    0x93E: 'a', 0x93F: 'i', 0x940: 'i', 0x941: 'u', 0x942: 'u', 0x943: 'ri', 0x945: 'e', //
    0x946: 'e', 0x947: 'e', 0x948: 'ai', 0x949: 'o', 0x94A: 'o', 0x94B: 'o', 0x94C: 'au',
  };

  static const Map<int, String> _nukta = {
    0x958: 'q', 0x959: 'kh', 0x95A: 'g', 0x95B: 'j', 0x95C: 'r', 0x95D: 'rh', 0x95E: 'f', 0x95F: 'y',
  };

  static const Map<int, String> _marks = {0x901: 'n', 0x902: 'n', 0x903: 'h'};

  // Hindi / Bengali letters -> Latin letters (other characters are kept as they are).
  static String latin(String input) {
    final out = StringBuffer();
    var pending = '';

    void flush() {
      out.write(pending);
      pending = '';
    }

    for (final r in input.runes) {
      var c = r;
      var inherent = 'a';
      if (c >= 0x980 && c <= 0x9FF) {
        c -= 0x80;
        inherent = 'o';
      }

      if (c >= 0x915 && c <= 0x939) {
        flush();
        out.write(_cons[c - 0x915]);
        pending = inherent;
      } else if (_nukta.containsKey(c)) {
        flush();
        out.write(_nukta[c]);
        pending = inherent;
      } else if (_matras.containsKey(c)) {
        pending = '';
        out.write(_matras[c]);
      } else if (c == 0x94D) {
        pending = ''; // virama: no vowel after this consonant
      } else if (c == 0x93C) {
        // nukta sign: ignore
      } else if (_vowels.containsKey(c)) {
        flush();
        out.write(_vowels[c]);
      } else if (_marks.containsKey(c)) {
        flush();
        out.write(_marks[c]);
      } else {
        pending = ''; // end of the word: the last inherent vowel is not pronounced
        out.writeCharCode(c);
      }
    }
    return out.toString().toLowerCase();
  }

  // One word in a simple "sound" spelling.
  static String canon(String word) {
    var s = latin(word).replaceAll(RegExp(r'[^a-z0-9]'), '');
    s = s.replaceAll('sh', 's').replaceAll('chh', '@').replaceAll('ch', '@');
    s = s.replaceAllMapped(RegExp(r'([bdgjk])h'), (m) => m[1]!);
    s = s.replaceAll('th', 't').replaceAll('ph', 'f');
    s = s.replaceAll('c', 'k').replaceAll('@', 'c');
    s = s.replaceAll('w', 'v').replaceAll('z', 'j').replaceAll('q', 'k').replaceAll('x', 'ks');
    s = s.replaceAll('ee', 'i').replaceAll('oo', 'u');
    final b = StringBuffer();
    var last = '';
    for (final ch in s.split('')) {
      if (ch != last) b.write(ch);
      last = ch;
    }
    return b.toString();
  }

  static String _fold(String ch) {
    switch (ch) {
      case 'g':
        return 'k';
      case 'd':
        return 't';
      case 'b':
        return 'p';
      case 'v':
        return 'f';
      case 'j':
        return 'c';
      default:
        return ch;
    }
  }

  // Consonant skeleton: vowels removed, similar sounds folded (g~k, d~t, b~p...).
  static String skel(String c) {
    if (c.isEmpty) return c;
    final b = StringBuffer(_fold(c[0]));
    for (var i = 1; i < c.length; i++) {
      final ch = c[i];
      if ('aeiouy'.contains(ch)) continue;
      b.write(_fold(ch));
    }
    final s = b.toString();
    final o = StringBuffer();
    var last = '';
    for (final ch in s.split('')) {
      if (ch != last) o.write(ch);
      last = ch;
    }
    return o.toString();
  }

  static int _lev(String a, String b) {
    if (a == b) return 0;
    if (a.isEmpty) return b.length;
    if (b.isEmpty) return a.length;
    var prev = List<int>.generate(b.length + 1, (i) => i);
    for (var i = 1; i <= a.length; i++) {
      final cur = List<int>.filled(b.length + 1, 0);
      cur[0] = i;
      for (var j = 1; j <= b.length; j++) {
        final cost = a[i - 1] == b[j - 1] ? 0 : 1;
        cur[j] = math.min(math.min(cur[j - 1] + 1, prev[j] + 1), prev[j - 1] + cost);
      }
      prev = cur;
    }
    return prev[b.length];
  }

  static double sim(String a, String b) {
    final m = math.max(a.length, b.length);
    if (m == 0) return 1;
    return 1 - _lev(a, b) / m;
  }

  // Splits a name or a spoken name into sound-spelled words.
  static List<String> prep(String s) {
    return s
        .split(RegExp(r'[\s,._\-/()+@]+'))
        .map(canon)
        .where((t) => t.isNotEmpty)
        .toList();
  }

  static double _tok(String q, String n) {
    if (q == n) return 1;
    if (q.length >= 2 && n.startsWith(q)) return q.length >= 3 ? 0.93 : 0.82;
    if (n.length >= 3 && q.startsWith(n)) return 0.8;
    if (q.length >= 3 && n.contains(q)) return 0.78;
    var best = sim(q, n);
    final sq = skel(q);
    final sn = skel(n);
    if (sq.length >= 2 && sn.length >= 2) best = math.max(best, sim(sq, sn) * 0.9);
    if (n.length > q.length && q.length >= 3) {
      best = math.max(best, sim(q, n.substring(0, q.length)) * 0.9);
    }
    return best;
  }

  // 0..1 how well the spoken [query] fits [name] (both already passed through prep()).
  static double scorePrepared(List<String> q, List<String> n) {
    if (q.isEmpty || n.isEmpty) return 0;
    var total = 0.0;
    for (final t in q) {
      var best = 0.0;
      for (final u in n) {
        final s = _tok(t, u);
        if (s > best) best = s;
      }
      total += best;
    }
    final avg = total / q.length;
    final jq = q.join();
    final jn = n.join();
    final whole = math.max(sim(jq, jn), sim(skel(jq), skel(jn)) * 0.9);
    return math.max(avg, whole * 0.98);
  }

  static double score(String query, String name) => scorePrepared(prep(query), prep(name));

  // Words that are never a person's name (used when looking for names inside a sentence).
  static const Set<String> stop = {
    'mail', 'email', 'send', 'sent', 'write', 'reply', 'gmail', 'inbox', 'draft', 'the', 'and', 'for', 'with', 'from', //
    'that', 'this', 'please', 'call', 'karo', 'kar', 'bhej', 'bhejo', 'ko', 'ka', 'ki', 'ke', 'se', 'mera', 'meri', //
    'mere', 'dost', 'wala', 'wale', 'wali', 'number', 'phone', 'about', 'tell', 'ask', 'give', 'show', 'photo', 'what',
    'मेल', 'ईमेल', 'भेज', 'भेजो', 'को', 'का', 'की', 'के', 'से', 'मेरा', 'मेरी', 'मेरे', 'दोस्त', 'वाला', 'वाले', 'वाली', //
    'करो', 'कर', 'कॉल', 'नंबर', 'फोन', 'लिखो', 'जवाब',
  };

  static const List<String> _fillers = [
    'call', 'karo', 'kar', 'do', 'dena', 'wala', 'wale', 'wali', 'ko', 'number', 'no', 'one', 'please', 'plz', 'the', 'ek', //
    'वाला', 'वाले', 'वाली', 'को', 'कॉल', 'करो', 'कर', 'दो', 'नंबर', 'नम्बर', 'एक', 'प्लीज',
  ];

  static const Map<String, int> _ordinals = {
    'first': 0, '1st': 0, 'pehla': 0, 'pehle': 0, 'pahla': 0, 'pahle': 0, 'पहला': 0, 'पहले': 0, 'पहली': 0, //
    'second': 1, '2nd': 1, 'dusra': 1, 'dusre': 1, 'doosra': 1, 'दूसरा': 1, 'दूसरे': 1, 'दूसरी': 1, //
    'third': 2, '3rd': 2, 'teesra': 2, 'tisra': 2, 'तीसरा': 2, 'तीसरे': 2, 'तीसरी': 2, //
    'fourth': 3, '4th': 3, 'chautha': 3, 'चौथा': 3, 'चौथे': 3, 'चौथी': 3, //
    'fifth': 4, '5th': 4, 'panchva': 4, 'paanchva': 4, 'पाँचवा': 4, 'पांचवा': 4, 'पाँचवें': 4, 'पांचवें': 4,
  };

  static const List<String> _lastWords = ['last', 'aakhri', 'akhri', 'आखिरी', 'आख़िरी', 'अंतिम'];

  static final RegExp _cancel = RegExp(
    r'^(cancel|nahi|nahin|no\b|nope|rehne do|rahne do|mat\b|stop|forget|छोड़ो|छोड़ दो|नहीं|रहने दो|कैंसल)',
    caseSensitive: false,
  );

  // The answer to a numbered list: an index (0-based), -1 = cancelled, null = not an answer to the list.
  static int? resolvePick(String text, List<String> names) {
    final t = text.trim().toLowerCase();
    final n = names.length;
    if (t.isEmpty || n == 0 || t.length > 70) return null;
    if (_cancel.hasMatch(t)) return -1;

    final dm = RegExp(r'(?<![0-9])([0-9]{1,2})(?![0-9])').firstMatch(t);
    if (dm != null) {
      final v = int.tryParse(dm.group(1)!) ?? 0;
      if (v >= 1 && v <= n) return v - 1;
    }

    final words = t.split(RegExp(r'[\s,.!?।]+')).where((w) => w.isNotEmpty).toList();
    for (final w in words) {
      final i = _ordinals[w];
      if (i != null && i < n) return i;
      if (_lastWords.contains(w)) return n - 1;
    }

    final rest = words.where((w) => !_fillers.contains(w)).join(' ');
    if (rest.isEmpty) return null;
    final q = prep(rest);
    if (q.isEmpty) return null;

    var best = 0.0;
    var second = 0.0;
    var bi = -1;
    for (var i = 0; i < n; i++) {
      final s = scorePrepared(q, prep(names[i]));
      if (s > best) {
        second = best;
        best = s;
        bi = i;
      } else if (s > second) {
        second = s;
      }
    }
    if (bi >= 0 && best >= 0.8 && best - second >= 0.08) return bi;
    return null;
  }
}

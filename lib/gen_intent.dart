// Decides, on the phone, whether a message asks for a generated image or generated file(s).
// Ordinary questions ("how do I make a pdf?") must stay normal chat, so "how to / what is" style
// questions are excluded.

enum GenKind { none, image, file }

class GenIntent {
  static final RegExp _question = RegExp(
    r'^\s*(how\s+(to|do|can|does)|what\s+is|what\s+are|why|explain|difference|can\s+you\s+explain|kaise|kya\s+hai|क्या\s+है|कैसे|ক্যামন|কীভাবে|কিভাবে)\b',
    caseSensitive: false,
    unicode: true,
  );

  static final RegExp _verb = RegExp(
    r'\b(generate|create|make|draw|design|produce|build|write|give|prepare|export|convert|paint|render|show)\b|बना|बनाओ|बनाइए|बनाना|दो|दीजिए|तैयार|जनरेट|तैयार|তৈরি|বানাও|বানিয়ে|দাও|আঁক|আকো',
    caseSensitive: false,
    unicode: true,
  );

  static final RegExp _imageNoun = RegExp(
    r'\b(image|images|picture|pictures|photo|photos|logo|poster|wallpaper|illustration|artwork|portrait|avatar|banner|thumbnail|sketch|drawing|painting|icon|cartoon)\b|इमेज|तस्वीर|फोटो|चित्र|पोस्टर|लोगो|वॉलपेपर|ছবি|ইমেজ|পোস্টার|লোগো',
    caseSensitive: false,
    unicode: true,
  );

  static final RegExp _fileFormat = RegExp(
    r'(\.?\b(pdf|docx|doc|word\s+(file|document)|txt|text\s+file|rtf|xlsx|excel|spreadsheet|csv|pptx|ppt|powerpoint|presentation|slides?|zip|zip\s+file)\b)',
    caseSensitive: false,
  );

  static final RegExp _codeFile = RegExp(
    r'\b(python|javascript|js|html|css|json|xml|dart|java|php|c\+\+|cpp)\s+(file|script|code\s+file)\b|\b\w+\.(py|js|html|css|json|xml|dart|java|c|cpp|php)\b|\b(website|web\s*site|web\s*page|landing\s+page|portfolio)\s+(project|files?|zip)\b|\b(complete|full)\s+(website|project)\b',
    caseSensitive: false,
  );

  static final RegExp _fileHint = RegExp(
    r'\b(file|files|document|resume|cv|invoice|report|letter|worksheet|notes)\b|फाइल|फ़ाइल|डॉक्यूमेंट|ফাইল|ডকুমেন্ট',
    caseSensitive: false,
    unicode: true,
  );

  static GenKind detect(String text) {
    final t = text.trim();
    if (t.length < 4) return GenKind.none;
    if (_question.hasMatch(t)) return GenKind.none;
    if (!_verb.hasMatch(t)) return GenKind.none;

    // A named file format or code file wins over the word "image" (e.g. "make a pdf with images").
    final wantsFormat = _fileFormat.hasMatch(t) || _codeFile.hasMatch(t);
    final wantsImage = _imageNoun.hasMatch(t);

    if (wantsFormat) return GenKind.file;
    if (wantsImage) return GenKind.image;

    // "make a file / document / resume" with no format named: only when "file" itself is asked for.
    if (RegExp(r'\b(file|files)\b|फाइल|फ़ाइल|ফাইল', caseSensitive: false, unicode: true).hasMatch(t) && _fileHint.hasMatch(t)) {
      return GenKind.file;
    }
    return GenKind.none;
  }

  // A broad, cheap check: "could this message be a picture / file / photo-edit request?"
  // Only when it says yes does the app ask the AI router (which really understands the sentence).
  static final RegExp _maybeImage = RegExp(
    r'(image|img|pic|picture|photo|foto|tasv?ee?r|poa?ster|logo|wallpaper|banner|thumbnail|sketch|drawing|painting|cartoon|avatar|illustration|icon|ছবি|ইমেজ|পোস্টার|লোগো|तस्वीर|फोटो|इमेज|पोस्टर|लोगो|चित्र)',
    caseSensitive: false,
    unicode: true,
  );

  static final RegExp _maybeFile = RegExp(
    r'(pdf|docx?|word|excel|xlsx|csv|pptx?|powerpoint|slides?|presentation|zip|rtf|txt|\bfile\b|फाइल|फ़ाइल|ফাইল|\.(py|js|html|css|json|xml|dart|java|cpp|php)\b|website|resume|\bcv\b|invoice|report)',
    caseSensitive: false,
    unicode: true,
  );

  static final RegExp _maybeEdit = RegExp(
    r'(edit|change|convert|improve|enhance|realistic|cartoon|anime|style|background|remove|replace|add|colou?r|bright|blur|sharp|handwrit|sketch|ghibli|filter|badal|badlo|hatao|hata|lagao|laga|banao|banaou|banau|bana|bnao|kar\s*do|kardo|बदल|हटा|बना|कर\s*दो|लगा|বদল|বানা|করো)',
    caseSensitive: false,
    unicode: true,
  );

  static bool maybe(String text, {required bool hasImage, required bool hasLast}) {
    final t = text.trim();
    if (t.length < 3) return false;
    if (_maybeFile.hasMatch(t) && _verb.hasMatch(t)) return true;
    if (_maybeImage.hasMatch(t) && (_verb.hasMatch(t) || _maybeEdit.hasMatch(t))) return true;
    if ((hasImage || hasLast) && _maybeEdit.hasMatch(t)) return true;
    return false;
  }
}

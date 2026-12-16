// The personal profile of one signed-in user.
// Only details that help Zara talk naturally are collected.

class ZaraProfile {
  final String fullName;
  final String nickname;
  final DateTime? dob; // date only
  final String favoriteGame;
  final String favoriteFood;
  final List<String> hobbies;
  final List<String> interests;
  final String language;
  final String style;
  final List<String> topics;
  final String goals;

  const ZaraProfile({
    this.fullName = '',
    this.nickname = '',
    this.dob,
    this.favoriteGame = '',
    this.favoriteFood = '',
    this.hobbies = const [],
    this.interests = const [],
    this.language = '',
    this.style = '',
    this.topics = const [],
    this.goals = '',
  });

  // The three mandatory fields for a completed profile.
  bool get isComplete =>
      fullName.trim().isNotEmpty && nickname.trim().isNotEmpty && dob != null;

  bool get hasOptional =>
      favoriteGame.isNotEmpty ||
      favoriteFood.isNotEmpty ||
      hobbies.isNotEmpty ||
      interests.isNotEmpty ||
      language.isNotEmpty ||
      style.isNotEmpty ||
      topics.isNotEmpty ||
      goals.isNotEmpty;

  int? get age {
    final d = dob;
    if (d == null) return null;
    final now = DateTime.now();
    var a = now.year - d.year;
    if (now.month < d.month || (now.month == d.month && now.day < d.day)) a--;
    return a < 0 ? null : a;
  }

  ZaraProfile copyWith({
    String? fullName,
    String? nickname,
    DateTime? dob,
    String? favoriteGame,
    String? favoriteFood,
    List<String>? hobbies,
    List<String>? interests,
    String? language,
    String? style,
    List<String>? topics,
    String? goals,
  }) =>
      ZaraProfile(
        fullName: fullName ?? this.fullName,
        nickname: nickname ?? this.nickname,
        dob: dob ?? this.dob,
        favoriteGame: favoriteGame ?? this.favoriteGame,
        favoriteFood: favoriteFood ?? this.favoriteFood,
        hobbies: hobbies ?? this.hobbies,
        interests: interests ?? this.interests,
        language: language ?? this.language,
        style: style ?? this.style,
        topics: topics ?? this.topics,
        goals: goals ?? this.goals,
      );

  // Same profile with every optional personalization detail removed.
  ZaraProfile clearedOptional() =>
      ZaraProfile(fullName: fullName, nickname: nickname, dob: dob);

  static String dateOnly(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static String ddmmyyyy(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')} / ${d.month.toString().padLeft(2, '0')} / ${d.year.toString().padLeft(4, '0')}';

  // Row for the Supabase table "zara_profiles".
  Map<String, dynamic> toRow(String userId) => {
        'user_id': userId,
        'full_name': fullName.trim(),
        'nickname': nickname.trim(),
        'date_of_birth': dob == null ? null : dateOnly(dob!),
        'favorite_game': favoriteGame.isEmpty ? null : favoriteGame,
        'favorite_food': favoriteFood.isEmpty ? null : favoriteFood,
        'hobbies': hobbies,
        'interests': interests,
        'preferred_language': language.isEmpty ? null : language,
        'conversation_style': style.isEmpty ? null : style,
        'favorite_topics': topics,
        'personal_goals': goals.isEmpty ? null : goals,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      };

  static List<String> _list(dynamic v) {
    if (v is List) {
      return v.map((e) => e.toString().trim()).where((e) => e.isNotEmpty).toList();
    }
    return const [];
  }

  static String _str(dynamic v) => v == null ? '' : v.toString().trim();

  static DateTime? _date(dynamic v) {
    if (v == null) return null;
    final p = DateTime.tryParse(v.toString());
    return p == null ? null : DateTime(p.year, p.month, p.day);
  }

  factory ZaraProfile.fromRow(Map<String, dynamic> r) => ZaraProfile(
        fullName: _str(r['full_name']),
        nickname: _str(r['nickname']),
        dob: _date(r['date_of_birth']),
        favoriteGame: _str(r['favorite_game']),
        favoriteFood: _str(r['favorite_food']),
        hobbies: _list(r['hobbies']),
        interests: _list(r['interests']),
        language: _str(r['preferred_language']),
        style: _str(r['conversation_style']),
        topics: _list(r['favorite_topics']),
        goals: _str(r['personal_goals']),
      );

  // Small, safe summary sent with a chat request so Zara can personalize replies.
  // It never contains the exact date of birth, only the age.
  Map<String, dynamic> toPromptMap() {
    String cut(String s, int n) => s.length > n ? s.substring(0, n) : s;
    List<String> cutList(List<String> l) =>
        l.take(10).map((e) => cut(e, 40)).toList();

    final m = <String, dynamic>{};
    if (nickname.isNotEmpty) m['nickname'] = cut(nickname, 40);
    if (age != null) m['age'] = age;
    if (favoriteGame.isNotEmpty) m['favoriteGame'] = cut(favoriteGame, 60);
    if (favoriteFood.isNotEmpty) m['favoriteFood'] = cut(favoriteFood, 60);
    if (hobbies.isNotEmpty) m['hobbies'] = cutList(hobbies);
    if (interests.isNotEmpty) m['interests'] = cutList(interests);
    if (language.isNotEmpty) m['language'] = cut(language, 30);
    if (style.isNotEmpty) m['style'] = cut(style, 40);
    if (topics.isNotEmpty) m['topics'] = cutList(topics);
    if (goals.isNotEmpty) m['goals'] = cut(goals, 200);
    return m;
  }
}

// Result of checking a typed date of birth.
class DobResult {
  final DateTime? date;
  final String? error;
  const DobResult(this.date, this.error);
}

// Text is the digits typed in the DD / MM / YYYY box.
DobResult parseDob(String text) {
  final digits = text.replaceAll(RegExp(r'[^0-9]'), '');

  if (digits.isEmpty) return const DobResult(null, 'Enter your date of birth.');
  if (digits.length < 8) {
    return const DobResult(null, 'Use the format DD / MM / YYYY with a 4-digit year.');
  }

  final d = int.parse(digits.substring(0, 2));
  final m = int.parse(digits.substring(2, 4));
  final y = int.parse(digits.substring(4, 8));

  if (m < 1 || m > 12) return const DobResult(null, 'The month must be between 01 and 12.');
  if (y < 1900) return const DobResult(null, 'The year must be 1900 or later.');
  if (d < 1) return const DobResult(null, 'The day must be 01 or more.');

  final date = DateTime(y, m, d);
  if (date.year != y || date.month != m || date.day != d) {
    return const DobResult(null, 'This date does not exist on the calendar.');
  }

  final now = DateTime.now();
  if (date.isAfter(DateTime(now.year, now.month, now.day))) {
    return const DobResult(null, 'The date of birth cannot be in the future.');
  }

  return DobResult(date, null);
}

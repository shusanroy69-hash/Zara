import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'glass_ui.dart';
import 'mascot.dart';
import 'profile_model.dart';
import 'profile_service.dart';

const _gameOptions = ['BGMI', 'Minecraft', 'Free Fire', 'Roblox'];
const _hobbyOptions = [
  'Gaming', 'Video editing', 'Photography', 'Music', 'Drawing', 'Sports', 'Reading',
];
const _interestOptions = [
  'Technology', 'AI', 'Science', 'Gaming', 'Programming', 'Movies', 'Education', 'Creative work',
];
const _languageOptions = ['English', 'Hindi', 'Bengali'];
const _styleOptions = [
  'Friendly and casual',
  'Short and direct',
  'Detailed explanations',
  'Professional',
  'Fun and playful',
];
const _topicOptions = ['Gaming', 'Technology', 'Editing', 'AI', 'Science', 'Entertainment'];

// Types digits only and shows them as  DD / MM / YYYY
class _DobFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final all = newValue.text.replaceAll(RegExp(r'[^0-9]'), '');
    final d = all.length > 8 ? all.substring(0, 8) : all;

    final b = StringBuffer();
    for (var i = 0; i < d.length; i++) {
      if (i == 2 || i == 4) b.write(' / ');
      b.write(d[i]);
    }

    final t = b.toString();
    return TextEditingValue(
      text: t,
      selection: TextSelection.collapsed(offset: t.length),
    );
  }
}

// Used both for first-time setup (setup: true) and for "Change Your Details".
class ProfileScreen extends StatefulWidget {
  final bool setup;
  const ProfileScreen({super.key, this.setup = false});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _name = TextEditingController();
  final _nick = TextEditingController();
  final _dob = TextEditingController();
  final _game = TextEditingController();
  final _food = TextEditingController();
  final _goals = TextEditingController();
  final _lang = TextEditingController();
  final _hobbyAdd = TextEditingController();
  final _interestAdd = TextEditingController();
  final _topicAdd = TextEditingController();

  List<String> _hobbies = [];
  List<String> _interests = [];
  List<String> _topics = [];
  String _style = '';

  String? _nameErr;
  String? _nickErr;
  String? _dobErr;
  String _error = '';

  bool _busy = false;
  bool _loading = true;

  bool _openFav = false;
  bool _openInterest = false;
  bool _openPrefs = false;
  bool _openGoals = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [_name, _nick, _dob, _game, _food, _goals, _lang, _hobbyAdd, _interestAdd, _topicAdd]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final local = await ProfileService.loadLocal();
    if (mounted && local != null) _fill(local);

    final remote = await ProfileService.refresh();
    if (mounted && remote != null) _fill(remote);

    // Suggest the name from the Google account (the user can edit it).
    if (mounted && _name.text.isEmpty) {
      final md = Supabase.instance.client.auth.currentUser?.userMetadata ?? {};
      final g = (md['full_name'] ?? md['name'] ?? '').toString().trim();
      if (g.isNotEmpty) _name.text = g;
    }

    if (mounted) setState(() => _loading = false);
  }

  void _fill(ZaraProfile p) {
    // Do not overwrite what the user is typing right now.
    if (_name.text.isEmpty) _name.text = p.fullName;
    if (_nick.text.isEmpty) _nick.text = p.nickname;
    if (_dob.text.isEmpty && p.dob != null) _dob.text = ZaraProfile.ddmmyyyy(p.dob!);
    if (_game.text.isEmpty) _game.text = p.favoriteGame;
    if (_food.text.isEmpty) _food.text = p.favoriteFood;
    if (_goals.text.isEmpty) _goals.text = p.goals;
    if (_lang.text.isEmpty) _lang.text = p.language;

    setState(() {
      if (_hobbies.isEmpty) _hobbies = List.of(p.hobbies);
      if (_interests.isEmpty) _interests = List.of(p.interests);
      if (_topics.isEmpty) _topics = List.of(p.topics);
      if (_style.isEmpty) _style = p.style;

      _openFav = _openFav || p.favoriteGame.isNotEmpty || p.favoriteFood.isNotEmpty;
      _openInterest = _openInterest || p.hobbies.isNotEmpty || p.interests.isNotEmpty || p.topics.isNotEmpty;
      _openPrefs = _openPrefs || p.language.isNotEmpty || p.style.isNotEmpty;
      _openGoals = _openGoals || p.goals.isNotEmpty;
    });
  }

  // ---------- helpers ----------

  InputDecoration _dec(
    String label, {
    String? hint,
    String? helper,
    String? error,
    Widget? suffix,
  }) {
    final fg = fgOf(context);
    OutlineInputBorder b(Color c, [double w = 1]) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: c, width: w),
        );

    return InputDecoration(
      labelText: label,
      hintText: hint,
      helperText: helper,
      errorText: error,
      suffixIcon: suffix,
      filled: true,
      fillColor: fg.withAlpha(14),
      labelStyle: TextStyle(color: fg.withAlpha(170)),
      hintStyle: TextStyle(color: fg.withAlpha(110)),
      helperStyle: TextStyle(color: fg.withAlpha(130)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: b(fg.withAlpha(50)),
      enabledBorder: b(fg.withAlpha(50)),
      focusedBorder: b(const Color(0xFF6C8CFF), 1.6),
      errorBorder: b(const Color(0xFFFF6B6B)),
      focusedErrorBorder: b(const Color(0xFFFF6B6B), 1.6),
    );
  }

  Widget _chip(String label, bool selected, VoidCallback onTap) {
    final fg = fgOf(context);

    return Pop(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          gradient: selected
              ? const LinearGradient(colors: [Color(0xFF4F8DFF), Color(0xFF7B5CFF)])
              : null,
          color: selected ? null : fg.withAlpha(16),
          border: Border.all(
            color: selected ? Colors.white.withAlpha(120) : fg.withAlpha(50),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.white : fg,
            fontSize: 13.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ),
    );
  }

  // A glass section with a title; optional sections can be opened and closed.
  Widget _section({
    required String title,
    required IconData icon,
    required Widget child,
    bool optional = true,
    bool open = true,
    VoidCallback? onToggle,
  }) {
    final fg = fgOf(context);

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: GlassBox(
        radius: 22,
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onToggle,
              child: Row(
                children: [
                  Icon(icon, size: 20, color: fg.withAlpha(220)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      title,
                      style: TextStyle(color: fg, fontSize: 16, fontWeight: FontWeight.w800),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(10),
                      color: optional
                          ? fg.withAlpha(18)
                          : const Color(0xFF4F8DFF).withAlpha(60),
                    ),
                    child: Text(
                      optional ? 'Optional' : 'Required',
                      style: TextStyle(color: fg.withAlpha(200), fontSize: 11, fontWeight: FontWeight.w600),
                    ),
                  ),
                  if (onToggle != null) ...[
                    const SizedBox(width: 6),
                    Icon(
                      open ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                      color: fg.withAlpha(200),
                    ),
                  ],
                ],
              ),
            ),
            if (open) ...[
              const SizedBox(height: 12),
              child,
            ],
          ],
        ),
      ),
    );
  }

  Widget _chipsMulti({
    required List<String> options,
    required List<String> selected,
    required TextEditingController custom,
    required String customLabel,
  }) {
    void toggle(String v) {
      setState(() {
        if (selected.contains(v)) {
          selected.remove(v);
        } else {
          selected.add(v);
        }
      });
    }

    void addCustom() {
      final v = custom.text.trim();
      if (v.isEmpty) return;
      setState(() {
        if (!selected.contains(v)) selected.add(v);
        custom.clear();
      });
    }

    final extra = selected.where((e) => !options.contains(e)).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final o in options) _chip(o, selected.contains(o), () => toggle(o)),
            for (final o in extra) _chip(o, true, () => toggle(o)),
          ],
        ),
        const SizedBox(height: 10),
        TextField(
          controller: custom,
          style: TextStyle(color: fgOf(context)),
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => addCustom(),
          decoration: _dec(
            customLabel,
            suffix: IconButton(
              icon: const Icon(Icons.add_circle_outline_rounded),
              onPressed: addCustom,
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _pickDate() async {
    final parsed = parseDob(_dob.text).date;
    final now = DateTime.now();

    final d = await showDatePicker(
      context: context,
      initialDate: parsed ?? DateTime(now.year - 15, now.month, now.day),
      firstDate: DateTime(1900),
      lastDate: now,
      helpText: 'Date of birth',
    );

    if (d == null || !mounted) return;

    setState(() {
      _dob.text = ZaraProfile.ddmmyyyy(d);
      _dobErr = null;
    });
  }

  void _clearOptional() {
    setState(() {
      _game.clear();
      _food.clear();
      _goals.clear();
      _lang.clear();
      _hobbies = [];
      _interests = [];
      _topics = [];
      _style = '';
      _error = 'Optional details cleared. Press Save Profile to apply.';
    });
  }

  Future<void> _save() async {
    if (_busy) return;

    final name = _name.text.trim();
    final nick = _nick.text.trim();
    final dob = parseDob(_dob.text);

    setState(() {
      _nameErr = name.isEmpty ? 'Full name is required.' : null;
      _nickErr = nick.isEmpty ? 'Nickname is required.' : null;
      _dobErr = dob.error;
      _error = '';
    });

    if (name.isEmpty || nick.isEmpty || dob.date == null) return;

    // Pending text in the "add your own" boxes is kept, not lost.
    final hobbies = List<String>.of(_hobbies);
    final interests = List<String>.of(_interests);
    final topics = List<String>.of(_topics);
    for (final pair in [
      [_hobbyAdd, hobbies],
      [_interestAdd, interests],
      [_topicAdd, topics],
    ]) {
      final t = (pair[0] as TextEditingController).text.trim();
      final l = pair[1] as List<String>;
      if (t.isNotEmpty && !l.contains(t)) l.add(t);
    }

    final profile = ZaraProfile(
      fullName: name,
      nickname: nick,
      dob: dob.date,
      favoriteGame: _game.text.trim(),
      favoriteFood: _food.text.trim(),
      hobbies: hobbies,
      interests: interests,
      language: _lang.text.trim(),
      style: _style,
      topics: topics,
      goals: _goals.text.trim(),
    );

    setState(() => _busy = true);

    try {
      await ProfileService.save(profile);

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Profile saved.'),
          behavior: SnackBarBehavior.floating,
          duration: Duration(seconds: 2),
        ),
      );

      // First-time setup: the app moves to the chat by itself once the login profile updates.
      if (!widget.setup) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _skip() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = '';
    });

    try {
      await ProfileService.skip();
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not skip right now. Check your internet and try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ---------- screen ----------

  @override
  Widget build(BuildContext context) {
    final fg = fgOf(context);
    final text = TextStyle(color: fg);

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Column(
        children: [
          SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
              child: Glass(
                radius: 26,
                blur: 20,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                child: Row(
                  children: [
                    if (!widget.setup)
                      GlassIconButton(
                        icon: Icons.arrow_back_rounded,
                        tip: 'Back',
                        onTap: () => Navigator.pop(context),
                      )
                    else
                      const Padding(
                        padding: EdgeInsets.all(2),
                        child: ZaraMascot(size: 34),
                      ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        widget.setup ? 'Zara' : 'Change Your Details',
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: fg),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Expanded(
            child: ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 24),
              children: [
                if (widget.setup) ...[
                  Text(
                    'Set Up Your Profile',
                    style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: fg),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Help Zara understand your preferences so conversations can feel more natural and personalized.',
                    style: TextStyle(fontSize: 14.5, height: 1.35, color: fg.withAlpha(190)),
                  ),
                  const SizedBox(height: 16),
                ],
                if (_loading) const LinearProgressIndicator(minHeight: 3),

                // ----- Basic information (required) -----
                _section(
                  title: 'Basic Information',
                  icon: Icons.person_rounded,
                  optional: false,
                  child: Column(
                    children: [
                      TextField(
                        controller: _name,
                        style: text,
                        textCapitalization: TextCapitalization.words,
                        textInputAction: TextInputAction.next,
                        onChanged: (_) {
                          if (_nameErr != null) setState(() => _nameErr = null);
                        },
                        decoration: _dec('Full Name *', error: _nameErr),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _nick,
                        style: text,
                        textInputAction: TextInputAction.next,
                        onChanged: (_) {
                          if (_nickErr != null) setState(() => _nickErr = null);
                        },
                        decoration: _dec(
                          'Nickname *',
                          helper: 'Zara can use this when talking to you.',
                          error: _nickErr,
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _dob,
                        style: text,
                        keyboardType: TextInputType.number,
                        inputFormatters: [_DobFormatter()],
                        onChanged: (v) {
                          final digits = v.replaceAll(RegExp(r'[^0-9]'), '');
                          setState(() => _dobErr = digits.length == 8 ? parseDob(v).error : null);
                        },
                        decoration: _dec(
                          'Date of Birth *',
                          hint: 'DD / MM / YYYY',
                          helper: 'Type it, for example 15 / 08 / 2008',
                          error: _dobErr,
                          suffix: IconButton(
                            icon: const Icon(Icons.calendar_month_rounded),
                            tooltip: 'Pick from calendar',
                            onPressed: _pickDate,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // ----- Favorites -----
                _section(
                  title: 'Favorites',
                  icon: Icons.favorite_rounded,
                  open: _openFav,
                  onToggle: () => setState(() => _openFav = !_openFav),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final g in _gameOptions)
                            _chip(g, _game.text.trim() == g, () {
                              setState(() => _game.text = _game.text.trim() == g ? '' : g);
                            }),
                        ],
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _game,
                        style: text,
                        onChanged: (_) => setState(() {}),
                        decoration: _dec('Favorite Game (or type your own)'),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _food,
                        style: text,
                        decoration: _dec('Favorite Food'),
                      ),
                    ],
                  ),
                ),

                // ----- Interests and hobbies -----
                _section(
                  title: 'Interests and Hobbies',
                  icon: Icons.interests_rounded,
                  open: _openInterest,
                  onToggle: () => setState(() => _openInterest = !_openInterest),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Hobbies', style: TextStyle(color: fg, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 8),
                      _chipsMulti(
                        options: _hobbyOptions,
                        selected: _hobbies,
                        custom: _hobbyAdd,
                        customLabel: 'Other hobby (tap + to add)',
                      ),
                      const SizedBox(height: 16),
                      Text('Interests', style: TextStyle(color: fg, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 8),
                      _chipsMulti(
                        options: _interestOptions,
                        selected: _interests,
                        custom: _interestAdd,
                        customLabel: 'Other interest (tap + to add)',
                      ),
                      const SizedBox(height: 16),
                      Text('Favorite Topics', style: TextStyle(color: fg, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 8),
                      _chipsMulti(
                        options: _topicOptions,
                        selected: _topics,
                        custom: _topicAdd,
                        customLabel: 'Other topic (tap + to add)',
                      ),
                    ],
                  ),
                ),

                // ----- Conversation preferences -----
                _section(
                  title: 'Conversation Preferences',
                  icon: Icons.chat_rounded,
                  open: _openPrefs,
                  onToggle: () => setState(() => _openPrefs = !_openPrefs),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Preferred Language', style: TextStyle(color: fg, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final l in _languageOptions)
                            _chip(l, _lang.text.trim() == l, () {
                              setState(() => _lang.text = _lang.text.trim() == l ? '' : l);
                            }),
                        ],
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _lang,
                        style: text,
                        onChanged: (_) => setState(() {}),
                        decoration: _dec('Language (or type another one)'),
                      ),
                      const SizedBox(height: 16),
                      Text('Conversation Style', style: TextStyle(color: fg, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final s in _styleOptions)
                            _chip(s, _style == s, () {
                              setState(() => _style = _style == s ? '' : s);
                            }),
                        ],
                      ),
                    ],
                  ),
                ),

                // ----- Goals -----
                _section(
                  title: 'Goals',
                  icon: Icons.flag_rounded,
                  open: _openGoals,
                  onToggle: () => setState(() => _openGoals = !_openGoals),
                  child: TextField(
                    controller: _goals,
                    style: text,
                    minLines: 2,
                    maxLines: 5,
                    keyboardType: TextInputType.multiline,
                    decoration: _dec(
                      'Personal Goals',
                      hint: 'For example: learning programming, improving editing skills',
                    ),
                  ),
                ),

                if (_error.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(
                      _error,
                      style: TextStyle(
                        color: _error.startsWith('Optional details cleared')
                            ? fg.withAlpha(190)
                            : const Color(0xFFFF6B6B),
                        fontSize: 13.5,
                      ),
                    ),
                  ),

                // ----- Save (primary) -----
                Pop(
                  onTap: _busy ? null : _save,
                  child: Container(
                    height: 52,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(26),
                      gradient: const LinearGradient(
                        colors: [Color(0xFF3F7BFF), Color(0xFF6C5CFF)],
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF3F7BFF).withAlpha(90),
                          blurRadius: 16,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: _busy
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white),
                          )
                        : const Text(
                            'Save Profile',
                            style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800),
                          ),
                  ),
                ),

                // ----- Secondary actions -----
                const SizedBox(height: 6),
                if (widget.setup)
                  Center(
                    child: TextButton(
                      onPressed: _busy ? null : _skip,
                      child: Text(
                        'Skip for now',
                        style: TextStyle(color: fg.withAlpha(170), fontSize: 14),
                      ),
                    ),
                  )
                else
                  Center(
                    child: TextButton(
                      onPressed: _busy ? null : _clearOptional,
                      child: Text(
                        'Clear optional details',
                        style: TextStyle(color: fg.withAlpha(170), fontSize: 14),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

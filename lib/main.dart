import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:photo_manager/photo_manager.dart' show AssetEntity;
import 'package:url_launcher/url_launcher.dart';

import 'account_screen.dart';
import 'chat_store.dart';
import 'glass_ui.dart';
import 'config.dart';
import 'consent.dart';
import 'chat_blocks.dart';
import 'attachment_models.dart';
import 'attachment_pipeline.dart';
import 'attachment_service.dart';
import 'attachment_widgets.dart';
import 'export_screen.dart';
import 'file_preview.dart';
import 'gen_engine.dart';
import 'gen_intent.dart';
import 'gen_io.dart';
import 'gen_models.dart';
import 'gen_service.dart';
import 'gen_widgets.dart';
import 'contact_match.dart';
import 'device_service.dart';
import 'extra_service.dart';
import 'gmail_service.dart';
import 'live_ui.dart';
import 'local_music.dart';
import 'memory_service.dart';
import 'music_player.dart';
import 'tts_service.dart';
import 'voice_input.dart';
import 'notif_service.dart';
import 'home_shell.dart';
import 'update_check.dart';
import 'zara_plus.dart';
import 'zara_player.dart';
import 'assistant_panel.dart';
import 'agent_screen.dart';
import 'dart:math' as math;
import 'media_control.dart';
import 'md_view.dart' show LinkText;
import 'phone_actions.dart';
import 'push_service.dart';
import 'schedule_service.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'image_viewer.dart';
import 'poster_compose.dart';
import 'google_logo.dart';
import 'mascot.dart';
import 'profile_model.dart';
import 'profile_screen.dart';
import 'profile_service.dart';
import 'reliability.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final p = await SharedPreferences.getInstance();
  darkMode.value = p.getBool('dark') ?? false;

  var authReady = false;
  var authError = '';
  try {
    if (supabaseUrl.startsWith('https://') &&
        supabasePublishableKey.isNotEmpty &&
        supabasePublishableKey != 'none') {
      await Supabase.initialize(
        url: supabaseUrl,
        anonKey: supabasePublishableKey,
      );
      await Consent.enforce();
      authReady = true;
    } else {
      authError = 'Supabase URL or Publishable Key is not configured in lib/config.dart.';
    }
  } catch (e) {
    authError = 'Supabase could not initialize. Check lib/config.dart and the project settings.';
  }

  runApp(MyApp(authReady: authReady, authError: authError));
}

ThemeData zaraTheme(bool dark) => ThemeData(
            useMaterial3: true,
            brightness: dark ? Brightness.dark : Brightness.light,
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFF5B7CFA),
              brightness: dark ? Brightness.dark : Brightness.light,
            ).copyWith(
              primary: Zt.text(dark),
              onPrimary: Zt.bg(dark),
              surface: Zt.surface(dark),
              onSurface: Zt.text(dark),
              outline: Zt.line(dark),
              outlineVariant: Zt.line(dark),
              onSurfaceVariant: Zt.text(dark).withAlpha(210),
              surfaceTint: Colors.transparent,
              surfaceContainerLowest: Zt.bg(dark),
              surfaceContainerLow: Zt.surface(dark),
              surfaceContainer: Zt.surface(dark),
              surfaceContainerHigh: Zt.surface(dark),
              surfaceContainerHighest: Zt.raised(dark),
            ),
            scaffoldBackgroundColor: Colors.transparent,
            dividerColor: Zt.line(dark),
            dialogTheme: DialogThemeData(
              backgroundColor: Zt.surface(dark),
              surfaceTintColor: Colors.transparent,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            ),
          );

// Started by PanelActivity (the digital assistant): only the small panel, over the home screen.
@pragma('vm:entry-point')
Future<void> panelMain() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  darkMode.value = true;
  var ready = false;
  try {
    await Supabase.initialize(url: supabaseUrl, anonKey: supabasePublishableKey);
    await Consent.enforce();
    ready = true;
  } catch (_) {}
  runApp(MaterialApp(
    title: 'Zara',
    debugShowCheckedModeBanner: false,
    color: Colors.transparent,
    theme: zaraTheme(true),
    builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.light,
      ),
      child: child ?? const SizedBox.shrink(),
    ),
    home: !ready
        ? const SizedBox.shrink()
        : Consent.accepted && Supabase.instance.client.auth.currentSession != null
            ? const ChatScreen(panel: true)
            : const PanelSignIn(),
  ));
}

class MyApp extends StatelessWidget {
  final bool authReady;
  final String authError;
  const MyApp({super.key, required this.authReady, required this.authError});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
        valueListenable: darkMode,
        builder: (_, dark, __) => MaterialApp(
          title: 'Zara',
          debugShowCheckedModeBanner: false,
          theme: zaraTheme(dark),
          builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
            value: SystemUiOverlayStyle(
              statusBarColor: Colors.transparent,
              statusBarIconBrightness:
                  dark ? Brightness.light : Brightness.dark,
              systemNavigationBarColor: Zt.bg(dark),
              systemNavigationBarIconBrightness:
                  dark ? Brightness.light : Brightness.dark,
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                GlassBackground(dark: dark),
                if (child != null) child,
              ],
            ),
          ),
          home: authReady ? const AuthGate() : SetupRequiredScreen(message: authError),
        ),
      );
}


// ======================================================
// AUTHENTICATION GATE / LOGIN
// ======================================================

class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    final client = Supabase.instance.client;
    return StreamBuilder<AuthState>(
      stream: client.auth.onAuthStateChange,
      builder: (context, snapshot) {
        final session = snapshot.data?.session ?? client.auth.currentSession;
        if (session == null || !Consent.accepted) return const AuthScreen();

        final metadata = session.user.userMetadata ?? {};
        final nickname = (metadata['nickname'] ?? '').toString().trim();
        final skipped = metadata['profile_skipped_v2'] == true;
        final done = metadata['profile_done'] == true;

        // Google already supplies a name, so the profile is judged by "done",
        // not by the name. Shown once after login; never again after Save or Skip.
        if (!done && !skipped && nickname.isEmpty) {
          return const ProfileScreen(setup: true);
        }

        return const HomeShell();
      },
    );
  }
}

// Google is the only sign-in method shown.
class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen>
    with WidgetsBindingObserver, TickerProviderStateMixin {
  bool _busy = false;
  bool _privacy = false;
  bool _terms = false;
  bool _warn = false; // the button was pressed before both boxes were ticked
  // Soft glow that draws the eye to the checkboxes, and a shake for a blocked tap.
  late final AnimationController _pulse =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat(reverse: true);
  late final AnimationController _shake =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 450));

  bool get _agreed => _privacy && _terms;
  String _message = '';
  Timer? _timeout;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timeout?.cancel();
    _pulse.dispose();
    _shake.dispose();
    super.dispose();
  }

  // Coming back from the browser without finishing the sign-in (for example the user
  // pressed back) must free the button again.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _busy) {
      Future.delayed(const Duration(seconds: 3), () {
        if (mounted && _busy) setState(() => _busy = false);
      });
    }
  }

  Future<void> _google() async {
    if (_busy) return; // no repeated taps while signing in

    if (!_agreed) {
      HapticFeedback.mediumImpact();
      setState(() => _warn = true);
      _shake.forward(from: 0);
      return;
    }

    setState(() {
      _busy = true;
      _message = '';
    });

    _timeout?.cancel();
    _timeout = Timer(const Duration(seconds: 45), () {
      if (mounted && _busy) setState(() => _busy = false);
    });

    try {
      await Consent.accept();
      final opened = await Supabase.instance.client.auth.signInWithOAuth(
        OAuthProvider.google,
        redirectTo: 'io.srehub.yourzara://login-callback/',
      );

      if (!opened && mounted) {
        setState(() {
          _busy = false;
          _message = 'Google sign-in could not be opened. Please try again.';
        });
      }
    } on AuthException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _message = e.message;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _message = 'Google sign-in could not start. Check your internet and try again.';
        });
      }
    }
  }

  Future<void> _openPage(String url) async {
    var ok = false;
    try {
      ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (_) {}
    if (!ok && mounted) setState(() => _message = 'Could not open the page. Please try again.');
  }

  void _tick(bool privacy, bool value) {
    setState(() {
      if (privacy) {
        _privacy = value;
      } else {
        _terms = value;
      }
      if (_agreed) {
        _warn = false;
        _pulse.stop();
      } else if (!_pulse.isAnimating) {
        _pulse.repeat(reverse: true);
      }
    });
  }

  Widget _consentRow(Color fg, bool privacy, String before, String link, String url) {
    final value = privacy ? _privacy : _terms;
    final style = TextStyle(fontSize: 13, height: 1.35, color: fg);
    return Row(
      children: [
        Checkbox(
          value: value,
          activeColor: const Color(0xFF4285F4),
          checkColor: Colors.white,
          side: BorderSide(color: _warn && !value ? const Color(0xFFFF6B6B) : fg.withAlpha(190), width: 2),
          onChanged: (v) => _tick(privacy, v ?? false),
        ),
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _tick(privacy, !value),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Text.rich(
                TextSpan(
                  style: style,
                  children: [
                    TextSpan(text: before),
                    WidgetSpan(
                      alignment: PlaceholderAlignment.baseline,
                      baseline: TextBaseline.alphabetic,
                      child: GestureDetector(
                        onTap: () => _openPage(url),
                        child: Text(
                          link,
                          style: style.copyWith(
                            color: const Color(0xFF5B9BFF),
                            fontWeight: FontWeight.w700,
                            decoration: TextDecoration.underline,
                          ),
                        ),
                      ),
                    ),
                    const TextSpan(text: '.'),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _consentBox(Color fg) {
    return AnimatedBuilder(
      animation: Listenable.merge([_pulse, _shake]),
      builder: (_, __) {
        final t = _shake.value;
        final dx = _shake.isAnimating ? 9 * (1 - t) * ((t * 8).floor().isEven ? 1 : -1) : 0.0;
        final Color edge = _agreed
            ? const Color(0xFF4CAF50)
            : _warn
                ? const Color(0xFFFF6B6B)
                : const Color(0xFF4285F4).withAlpha(90 + (165 * _pulse.value).round());
        return Transform.translate(
          offset: Offset(dx.toDouble(), 0),
          child: Container(
            padding: const EdgeInsets.fromLTRB(4, 12, 10, 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: edge, width: 1.8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(left: 12, bottom: 2),
                  child: Text('Before you continue',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: fg)),
                ),
                _consentRow(fg, true, 'I have read and agree to the ', 'Privacy Policy', kPrivacyUrl),
                _consentRow(fg, false, 'I am 18 or older and agree to the ', 'Terms of Use', kTermsUrl),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final fg = fgOf(context);

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(22),
            child: Glass(
              radius: 32,
              blur: 24,
              padding: const EdgeInsets.fromLTRB(22, 30, 22, 22),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Center(child: ZaraMascot(size: 112)),
                  const SizedBox(height: 14),
                  Text(
                    'Zara',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800, color: fg),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Sign in to continue',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 15, color: fg.withAlpha(220)),
                  ),
                  const SizedBox(height: 22),
                  _consentBox(fg),
                  if (_warn) ...[
                    const SizedBox(height: 8),
                    const Text(
                      'Please accept the Privacy Policy and Terms of Use to continue.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Color(0xFFFF6B6B), fontSize: 13),
                    ),
                  ],
                  const SizedBox(height: 18),

                  // The one and only sign-in button. Dimmed until both boxes are ticked.
                  Pop(
                    onTap: _busy ? null : _google,
                    child: AnimatedOpacity(
                      duration: const Duration(milliseconds: 250),
                      opacity: _agreed ? 1 : 0.45,
                      child: Container(
                      height: 58,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(29),
                        border: Border.all(
                          color: const Color(0xFF4285F4).withAlpha(210),
                          width: 1.8,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFF4285F4).withAlpha(90),
                            blurRadius: 22,
                            offset: const Offset(0, 8),
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_busy)
                            const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(strokeWidth: 2.4),
                            )
                          else
                            const GoogleGLogo(size: 24),
                          const SizedBox(width: 12),
                          Text(
                            _busy ? 'Opening Google...' : 'Continue with Google',
                            style: const TextStyle(
                              color: Color(0xFF1F1F1F),
                              fontSize: 17.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(width: 10),
                          const Icon(
                            Icons.arrow_forward_rounded,
                            size: 22,
                            color: Color(0xFF4285F4),
                          ),
                        ],
                      ),
                    ),
                    ),
                  ),

                  if (_message.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Text(
                      _message,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Color(0xFFFF6B6B), fontSize: 13.5),
                    ),
                  ],
                  const SizedBox(height: 22),
                  Text(
                    'Your account and chats are protected by Supabase authentication.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 11, color: fg.withAlpha(190)),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class SetupRequiredScreen extends StatelessWidget {
  final String message;
  const SetupRequiredScreen({super.key, required this.message});

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.transparent,
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Glass(
          padding: const EdgeInsets.all(20),
          child: Text('Zara setup required\n\n$message\n\nCheck lib/config.dart.',
              textAlign: TextAlign.center, style: TextStyle(color: fgOf(context))),
        ),
      ),
    ),
  );
}


String _speedLine(String name, dynamic v) {
  if (v is! Map) return '$name: no data';
  final ms = v['ms'] ?? 0;
  if (v['ok'] == true) return '$name: OK (${(ms / 1000).toStringAsFixed(1)}s)';
  return '$name: FAILED (${v['err'] ?? 'error'})';
}

class Reply {
  final String text;
  final bool isError;
  final String? info;
  final bool verify; // the backend says this answer needs independent checking

  Reply(this.text, this.isError, [this.info, this.verify = false]);
}

const _langs = [
  ['English', 'en_IN'],
  ['हिंदी', 'hi_IN'],
  ['বাংলা', 'bn_IN'],
];

class ChatScreen extends StatefulWidget {
  final bool panel; // true = the digital assistant panel
  const ChatScreen({super.key, this.panel = false});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _scaffoldKey = GlobalKey<ScaffoldState>();

  Chat _chat = Chat(id: ChatStore.newId());
  List<Chat> _chats = [];

  final _ctrl = TextEditingController();
  final _scroll = ScrollController();
  final _speech = SpeechToText();
  final _voice = VoiceInput();
  String _micBase = '';
  String _micHint = '';
  Timer? _liveTimer;
  bool _liveBusy = false;
  int _liveFails = 0;
  Future<void>? _stopping;
  final _tts = FlutterTts();

  // One connection that stays open and is reused for every message (faster than a new one each time)
  http.Client _http = http.Client();

  bool _speechReady = false;
  bool _micWaiting = false; // speech is still being converted to text
  bool _micIgnore = false; // a message was sent: ignore late results of that recording
  bool _sendWaiting = false;
  String _nick = '';
  bool _listening = false;
  bool _loading = false;
  bool _stopRequested = false;

  // Attachments chosen with the "+" button, waiting for Send.
  final List<ZaraAttachment> _pending = [];
  bool _preparing = false; // uploading / reading attachments before the AI is asked
  bool _cancelPrep = false;
  http.Client _upClient = http.Client();
  // Uploads start as soon as a file is attached; one connection per file, so one can be removed.
  final Map<String, http.Client> _jobs = {};
  final Set<String> _removedIds = {};
  Future<void> _readQueue = Future<void>.value(); // files are read by the backend one at a time

  Msg? _bot;
  // A numbered list Zara just showed ("which Alok?"): the next message may be the answer ("1", "the second one").
  Map<String, dynamic>? _numberPick;
  Msg? _speaking;

  String _micLocale = 'en_IN'; // English by default (the language button was removed)
  String _activity = '';

  // Image / file generation state
  String _genKind = ''; // 'image', 'file' or '' (not generating)
  String _genStatus = '';
  String _genDetail = '';
  double _genAspect = 1;
  List<Map<String, String>> _fileJobs = [];
  int _chatStage = 0; // 0 = start, 1 = sources being analyzed, 2 = answer streaming

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        if (!widget.panel) {
          _dropCh.setMethodCallHandler(_onDrop);
          UpdateCheck.run(context);
          PushService.start(context);
          ZaraPlus.askOverlayOnce(context);
        }
        ZaraPlus.hidden.addListener(_onHidden);
        ZaraPlus.assist.addListener(_onAssist);
        ZaraPlus.init();
      }
    });

    if (!backendUrl.startsWith('PASTE')) {
      _http.get(Uri.parse(backendUrl)).timeout(
        const Duration(seconds: 8),
      ).catchError((_) => http.Response('', 0));
    }

    _life = AppLifecycleListener(onResume: _syncSession);

    _tts.setCompletionHandler(() {
      _queueStep();
      if (mounted && _speaking != null) {
        setState(() => _speaking = null);
      }
    });

    _tts.setErrorHandler((_) {
      _queueStep();
      if (mounted && _speaking != null) {
        setState(() => _speaking = null);
      }
    });

    // Load this user's saved profile in the background (used to personalize replies).
    _loadNick();
    ProfileService.refresh().then((_) => _loadNick());
    GmailService.refresh();
    DeviceService.load();
    ExtraService.load().then((_) => ExtraService.telegramStatus());

    SharedPreferences.getInstance().then((p) {
      if (!mounted) return;
      setState(() {});
    });
  }

  @override
  void dispose() {
    _http.close();
    for (final c in _jobs.values.toList()) {
      c.close();
    }
    _jobs.clear();
    _upClient.close();
    _ctrl.dispose();
    _scroll.dispose();
    _liveTimer?.cancel();
    _voice.dispose();
    _speech.stop();
    ZaraPlus.assist.removeListener(_onAssist);
    ZaraPlus.hidden.removeListener(_onHidden);
    _life?.dispose();
    _talkTimer?.cancel();
    _tts.stop();
    NaturalTts.instance.stop();
    super.dispose();
  }

  void _note(String text) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  // ---------- theme ----------

  Future<void> _toggleTheme() async {
    darkMode.value = !darkMode.value;

    final p = await SharedPreferences.getInstance();
    await p.setBool('dark', darkMode.value);
  }

  // ---------- chats ----------

  Future<void> _refreshChats() async {
    final l = await ChatStore.loadAll();

    if (mounted) {
      setState(() => _chats = l);
    }
  }

  Future<void> _newChat() async {
    if (_loading || _preparing) {
      _note('Stop the current response before starting a new chat.');
      return;
    }

    await _stopSpeaking();

    if (!mounted) return;

    setState(() {
      _chat = Chat(id: ChatStore.newId());
      _bot = null;
      _activity = '';
    });
  }

  Future<void> _openChat(Chat c) async {
    if (_loading || _preparing) {
      _note('Stop the current response before opening another chat.');
      return;
    }

    Navigator.pop(context);

    if (c.id == _chat.id) return;

    await _stopSpeaking();

    if (!mounted) return;

    setState(() {
      _chat = c;
      _bot = null;
      _activity = '';
    });

    _scrollDown(jump: true);
  }

  Future<void> _deleteChat(Chat c) async {
    if ((_loading || _preparing) && c.id == _chat.id) {
      _note('Stop the current response before deleting this chat.');
      return;
    }

    final dark = isDark(context);

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Zt.surface(dark),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
        title: const Text('Delete this chat?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (ok != true) return;

    final filePaths = [
      for (final m in c.msgs)
        for (final a in m.attachments)
          if (a.path != null) a.path!
    ];

    await ChatStore.delete(c.id);

    // Also remove this chat's files from private storage (best effort).
    if (filePaths.isNotEmpty) AttachmentPipeline.deleteRemote(filePaths);

    if (!mounted) return;

    if (c.id == _chat.id) {
      await _stopSpeaking();

      if (!mounted) return;

      setState(() {
        _chat = Chat(id: ChatStore.newId());
        _bot = null;
      });
    }

    _refreshChats();
  }

  DateTime _lastStreamPaint = DateTime.fromMillisecondsSinceEpoch(0);

  void _scrollDown({bool jump = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;

      final end = _scroll.position.maxScrollExtent;

      if (jump) {
        _scroll.jumpTo(end);
      } else {
        _scroll.animateTo(
          end,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
    });
  }

  // ---------- voice ----------

  String _ttsLang(String t) {
    if (RegExp(r'[\u0980-\u09FF]').hasMatch(t)) return 'bn-IN';
    if (RegExp(r'[\u0900-\u097F]').hasMatch(t)) return 'hi-IN';
    // Hindi written in English letters ("aap kaise ho") is read with the Hindi voice
    final hinglish = RegExp(
        r'\b(hai|hain|nahi|nahin|kya|aap|main|mein|mera|meri|tum|tumhara|kaise|kaisi|accha|achha|theek|thik|bahut|bhi|toh|kar|karo|karna|raha|rahi|rahe|hoga|hogi|liye|lekin|aur|yeh|woh|abhi|mujhe|tumhe|batao|bolo|chalo|kyun|kyu|ji|haan|dost|yaar)\b',
        caseSensitive: false);
    if (hinglish.allMatches(t).length >= 3) return 'hi-IN';
    return 'en-IN';
  }

  String _speakable(String t) => t
      .replaceAll(RegExp(r'```[\s\S]*?```'), ' ')
      .replaceAllMapped(RegExp(r'\[([^\]]+)\]\(https?://[^)]+\)'), (m) => m.group(1) ?? '')
      .replaceAll(RegExp(r'https?://\S+'), ' link ')
      .replaceAll(RegExp(r'^\s*\|?[\s:|-]+\|[\s:|-]*$', multiLine: true), '')
      .replaceAll('|', ', ')
      .replaceAll(RegExp(r'^\s*#{1,6}\s*', multiLine: true), '')
      .replaceAll(RegExp(r'^\s*[-*•]\s+', multiLine: true), '')
      .replaceAll(RegExp(r'[\u{1F000}-\u{1FAFF}\u{2600}-\u{27BF}\u{FE0F}\u{200D}]', unicode: true), '')
      .replaceAll(RegExp(r'[*_`>~]'), '');

  Future<void> _stopSpeaking() async {
    await NaturalTts.instance.stop();
    _ttsPending = 0;
    await _tts.stop();

    if (mounted && _speaking != null) {
      setState(() => _speaking = null);
    }
  }

  Future<void> _togglePlay(Msg m) async {
    if (identical(_speaking, m)) {
      await _stopSpeaking();
      return;
    }

    await _stopSpeaking();

    if (!mounted) return;

    setState(() => _speaking = m);

    final lang = _ttsLang(m.text);

    await NaturalTts.instance.speak(
      _speakable(m.text),
      lang,
      // when no natural voice works, the phone's own voice reads the rest
      fallback: (rest) async {
        if (!mounted || !identical(_speaking, m)) return;
        await _tts.setLanguage(lang);
        await _tts.speak(rest);
      },
      done: () {
        if (mounted && identical(_speaking, m)) setState(() => _speaking = null);
      },
    );
  }

  Future<void> _togglePin(Msg m) async {
    setState(() => m.isPinned = !m.isPinned);
    _chat.updated = DateTime.now().millisecondsSinceEpoch;
    await ChatStore.save(_chat);
    if (mounted) _note(m.isPinned ? 'Message pinned' : 'Message unpinned');
  }

  Future<void> _copy(Msg m) async {
    await Clipboard.setData(ClipboardData(text: m.text));

    if (mounted) _note('Copied');
  }

  // The greeting uses the nickname the user entered in the profile (falls back to the Google name).
  Future<void> _loadNick() async {
    var n = '';
    try {
      final p = await ProfileService.loadLocal();
      n = (p?.nickname ?? '').trim();
      if (n.isEmpty) n = (p?.fullName ?? '').trim().split(' ').first;
    } catch (_) {}
    if (n.isEmpty) {
      final md = Supabase.instance.client.auth.currentUser?.userMetadata;
      n = ((md?['nickname'] ?? md?['full_name'] ?? md?['name'] ?? '').toString()).trim().split(' ').first;
    }
    if (n.isNotEmpty) n = n[0].toUpperCase() + n.substring(1);
    if (mounted && n != _nick) setState(() => _nick = n);
  }

  // Opened as the phone's digital assistant: a fresh conversation with Live already on.
  void _onAssist() {
    if (widget.panel) _openFresh();
  }

  bool _wasHidden = true;
  AppLifecycleListener? _life;

  Future<void> _openFresh() async {
    await _syncSession();
    if (!mounted) return;
    if (_wasHidden && !_loading && !_preparing) {
      _numberPick = null;
      _ctrl.clear();
      setState(() {
        _chat = Chat(id: ChatStore.newId());
        _bot = null;
      });
    }
    _wasHidden = false;
    await Future.delayed(const Duration(milliseconds: 150));
    if (mounted && !_listening && !_talking && Supabase.instance.client.auth.currentUser != null) {
      await _startTalk(live: true);
    }
  }

  void _onHidden() {
    if (!widget.panel) return;
    _wasHidden = true;
    _endTalk().then((_) => _stopSpeaking());
  }

  // The panel keeps running in the background, so read the newest saved login before using it.
  Future<void> _syncSession() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.reload();
      final ref = Uri.parse(supabaseUrl).host.split('.').first;
      final saved = p.getString('sb-$ref-auth-token');
      if (saved == null) return;
      final token = (jsonDecode(saved) as Map)['refresh_token'];
      final auth = Supabase.instance.client.auth;
      if (token != null && token != auth.currentSession?.refreshToken) await auth.recoverSession(saved);
    } catch (_) {}
  }

  // ---------- panel: hands-free talking ----------
  // One turn (mic) or again and again (Live): listen, stop when you pause, do it, and in Live speak the answer.
  Timer? _talkTimer;
  bool _talking = false;
  bool _liveMode = false;
  bool _talkBusy = false;
  bool _heard = false;
  int _quiet = 0;
  int _loud = 0;
  int _ticks = 0;
  double _floor = 0; // background noise
  double _peak = 0; // your voice

  Future<void> _startTalk({required bool live}) async {
    if (_talking || _loading || _preparing || _micWaiting) return;
    _talking = true;
    _talkBusy = true;
    setState(() => _liveMode = live);
    FocusManager.instance.primaryFocus?.unfocus();
    await _listen();
    _talkBusy = false;
    if (!_listening) {
      await _endTalk();
      return;
    }
    _talkTimer?.cancel();
    _talkTimer = Timer.periodic(const Duration(milliseconds: 100), (_) => _talkTick());
  }

  Future<void> _listen() async {
    _heard = false;
    _quiet = 0;
    _loud = 0;
    _ticks = 0;
    _floor = 0;
    _peak = 0;
    _ctrl.clear();
    if (!_listening) await _toggleMic();
  }

  Future<void> _talkTick() async {
    if (!mounted || !_talking || _talkBusy) return;
    // the microphone must not listen to a playing song
    final phoneSong = ZPlayer.instance.state.value;
    if (MusicController.instance.playing || (phoneSong.kind == 'music' && phoneSong.playing)) {
      await _endTalk();
      return;
    }
    if (_ttsPending > 0 && DateTime.now().difference(_ttsSince).inSeconds > 45) _ttsPending = 0;
    if (_speaking != null || _ttsPending > 0 || _loading || _micWaiting) return;
    if (!_listening) {
      _talkBusy = true;
      await _listen();
      _talkBusy = false;
      if (!_listening) await _endTalk();
      return;
    }
    final level = _voice.rms;
    if (level <= 0) return;
    _ticks++;
    _floor = _floor == 0 ? level : math.min(_floor * 1.02 + 1, level);
    _peak = math.max(_peak, level);
    final line = math.max(350.0, math.max(math.min(_floor * 2.2, 1500.0), _peak * 0.22));
    if (level > line) {
      _quiet = 0;
      if (++_loud >= 2) _heard = true;
    } else {
      _loud = 0;
      if (_heard) _quiet++;
    }
    // about 1.2 seconds of silence after you spoke
    if (_heard && (_quiet >= 12 || _ticks >= 200)) {
      await _talkTurn();
    } else if (!_heard && _ticks >= 300) {
      await _endTalk();
    }
  }

  // ---------- fast voice: speak each sentence while the answer is still arriving ----------
  int _ttsPending = 0;
  DateTime _ttsSince = DateTime.now();
  Msg? _feedMsg;
  String _fed = '';
  Future<void> _feeding = Future.value();

  void _queueStep() {
    if (_ttsPending > 0) {
      _ttsPending--;
      _ttsSince = DateTime.now();
    }
  }

  void _feed(int before, bool done) {
    if (!mounted || !_talking || !_liveMode || _chat.msgs.length <= before) return;
    Msg? m;
    for (final x in _chat.msgs.skip(before)) {
      if (!x.mine && !x.isNotice) m = x;
    }
    if (m == null) return;
    final text = NaturalTts.clean(_speakable(m.text));
    if (!identical(m, _feedMsg) || !text.startsWith(_fed)) {
      _feedMsg = m;
      _fed = '';
    }
    var rest = text.substring(_fed.length);
    if (!done) {
      final ends = RegExp(r'[.!?।॥\n](?=\s)').allMatches(rest);
      if (ends.isEmpty) return;
      rest = rest.substring(0, ends.last.end);
    }
    _fed += rest;
    final say = rest.trim();
    if (say.isEmpty) return;
    _ttsPending++;
    _ttsSince = DateTime.now();
    _feeding = _feeding.then((_) async {
      if (!_talking) return;
      try {
        await _tts.setLanguage(_ttsLang(say));
        await _tts.setQueueMode(1);
        await _tts.speak(say);
      } catch (_) {
        _queueStep();
      }
    });
  }

  Future<void> _talkTurn() async {
    if (_talkBusy) return;
    _talkBusy = true;
    await _stopMic();
    if (mounted && _talking && _ctrl.text.trim().isNotEmpty) {
      final before = _chat.msgs.length;
      final p = await SharedPreferences.getInstance();
      final fast = _liveMode && (p.getBool(ZaraPlus.fastVoiceKey) ?? true);
      _feedMsg = null;
      _fed = '';
      final feeder = fast ? Timer.periodic(const Duration(milliseconds: 150), (_) => _feed(before, false)) : null;
      await _send();
      feeder?.cancel();
      if (fast) {
        _feed(before, true);
        await _feeding;
      } else if (mounted && _talking && _liveMode && _chat.msgs.length > before) {
        final last = _chat.msgs.last;
        if (!last.mine && !last.isError && last.text.trim().isNotEmpty) {
          _togglePlay(last);
          for (var i = 0; i < 40 && !identical(_speaking, last); i++) {
            await Future.delayed(const Duration(milliseconds: 50));
          }
        }
      }
    }
    _talkBusy = false;
    if (!_liveMode) await _endTalk();
  }

  Future<void> _endTalk() async {
    _talkTimer?.cancel();
    _talking = false;
    _talkBusy = false;
    if (_listening) {
      _micIgnore = true;
      await _stopMic();
    }
    if (mounted) setState(() => _liveMode = false);
  }

  Future<void> _closePanel() async {
    _wasHidden = true;
    await _endTalk();
    await _stopSpeaking();
    MusicController.instance.stop();
    // signed out: start clean next time
    if (Supabase.instance.client.auth.currentUser == null) await ZaraPlus.dropPanelEngine();
    await SystemNavigator.pop();
  }

  Widget _panel() {
    final typing = _loading && _bot == null;
    final msgs = _chat.msgs;
    try {
      WakelockPlus.toggle(enable: _liveMode || _loading);
    } catch (_) {}
    return ListenableBuilder(
      listenable: MusicController.instance,
      builder: (context, _) => AssistantPanel(
        messages: msgs.isEmpty && !_loading
            ? null
            : ListView.builder(
                controller: _scroll,
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                itemCount: msgs.length + (typing ? 1 : 0),
                itemBuilder: (_, i) => i == msgs.length
                    ? const Padding(padding: EdgeInsets.all(10), child: TypingDots())
                    : RepaintBoundary(child: _item(msgs[i])),
              ),
        players: const [MusicBar(), LocalMusicBar()],
        controller: _ctrl,
        wave: _voice.wave,
        signedIn: Supabase.instance.client.auth.currentUser != null,
        listening: _listening,
        writing: _micWaiting,
        thinking: _loading || _preparing,
        speaking: _speaking != null || _ttsPending > 0,
        live: _liveMode,
        onSend: () async {
          if (_talking) await _endTalk();
          await _send();
        },
        onMic: () {
          if (_talking && _listening) {
            _heard = true;
            _talkTurn();
          } else {
            _endTalk().then((_) => _stopSpeaking()).then((_) => _startTalk(live: false));
          }
        },
        onLive: () {
          if (_liveMode) {
            _endTalk().then((_) => _stopSpeaking());
          } else {
            _endTalk().then((_) => _stopSpeaking()).then((_) => _startTalk(live: true));
          }
        },
        onClose: _closePanel,
        onOpenApp: () async {
          await ZaraPlus.openApp();
          await _closePanel();
        },
      ),
    );
  }

  Future<void> _initSpeech() async {
    _speechReady = await _speech.initialize(
      onStatus: (s) {
        // Listening stops automatically after a pause.
        // Recognized text stays in the input box; it is NOT sent.
        if (s == 'done' || s == 'notListening') {
          if (mounted && _listening) {
            setState(() => _listening = false);
          }
          // The last words arrive a moment after listening stops. If they never do
          // (bad network), stop waiting after a few seconds so Send is not blocked forever.
          Future.delayed(const Duration(seconds: 4), () {
            if (mounted && !_listening && _micWaiting) {
              setState(() => _micWaiting = false);
            }
          });
        }
      },
      onError: (_) {
        if (mounted) {
          setState(() {
            _listening = false;
            _micWaiting = false;
          });
          _note('Speech recognition stopped. Please try again.');
        }
      },
    );
  }

  String _joinText(String base, String add) {
    final a = add.trim();
    if (a.isEmpty) return base;
    if (base.trim().isEmpty) return a;
    return base.endsWith(' ') || base.endsWith('\n') ? '$base$a' : '$base $a';
  }

  String get _sttLang {
    if (_micLocale.startsWith('hi')) return 'hi';
    if (_micLocale.startsWith('bn')) return 'bn';
    return 'auto';
  }

  void _setText(String t) {
    _ctrl.text = t;
    _ctrl.selection = TextSelection.fromPosition(TextPosition(offset: t.length));
  }

  // Tap once: Zara records until you tap again (a pause never stops it, and the box is never cleared).
  // While you speak she writes a live draft if the internet is fast; at the end she converts the whole
  // recording into the most accurate text.
  Future<void> _toggleMic() async {
    if (_listening) {
      await _stopMic();
      return;
    }
    if (_micWaiting) return;

    if (_loading || _preparing) {
      _note('Wait until Zara finishes responding.');
      return;
    }

    await _stopSpeaking();

    _micIgnore = false;
    _micBase = _ctrl.text;
    _voice.onMax = () {
      if (_listening) _stopMic();
    };

    final ok = await _voice.start();
    if (!ok) {
      if (mounted) _note('Microphone is not available. Please allow microphone permission.');
      return;
    }
    if (!mounted) {
      await _voice.stop();
      return;
    }

    setState(() => _listening = true);
    _liveFails = 0;
    _liveBusy = false;
    _liveTimer?.cancel();
    _liveTimer = Timer.periodic(const Duration(seconds: 4), (_) => _liveTick());

    // names in your contacts help to spell them the way you have them
    DeviceService.nameHints().then((h) {
      var all = h;
      if (_nick.isNotEmpty) all = all.isEmpty ? _nick : '$_nick, $all';
      _micHint = all;
    });
  }

  Future<void> _liveTick() async {
    if (_talking || !_listening || _liveBusy || _liveFails >= 2) return;
    final sec = _voice.seconds;
    if (sec < 3 || sec > 45) return;
    _liveBusy = true;
    final base = _micBase;
    final t = await Stt.transcribe(_voice.snapshot(), live: true, lang: _sttLang, hint: _micHint);
    _liveBusy = false;
    if (!mounted || !_listening || _micIgnore) return;
    if (t == null) {
      _liveFails++; // slow internet: stop live drafts, the final text is made when you stop
      return;
    }
    _liveFails = 0;
    if (t.isNotEmpty) setState(() => _setText(_joinText(base, t)));
  }

  Future<void> _stopMic() {
    return _stopping ??= _doStopMic().whenComplete(() => _stopping = null);
  }

  Future<void> _doStopMic() async {
    _liveTimer?.cancel();
    if (!_listening) return;
    setState(() {
      _listening = false;
      _micWaiting = true;
    });

    final wav = await _voice.stop();
    String? text;
    if (wav != null) {
      text = await Stt.transcribe(wav, lang: _sttLang, hint: _micHint);
    }
    if (!mounted) return;

    if (_micIgnore) {
      setState(() => _micWaiting = false);
      return;
    }

    setState(() {
      _micWaiting = false;
      if (text != null && text.isNotEmpty) _setText(_joinText(_micBase, text));
    });

    if (wav == null) {
      _note('I did not hear anything. Please try again.');
    } else if (text == null && _ctrl.text.trim() == _micBase.trim()) {
      _note('Could not convert your voice. Please check the internet and try again.');
    } else if (text != null && text.isEmpty && _ctrl.text.trim() == _micBase.trim()) {
      _note('I could not make out any words. Please try again.');
    }
  }

  void _pickLanguage() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Glass(
            radius: 28,
            blur: 24,
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Microphone language',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: fgOf(ctx),
                  ),
                ),
                const SizedBox(height: 12),
                for (final l in _langs)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Pop(
                      onTap: () async {
                        Navigator.pop(ctx);

                        setState(() => _micLocale = l[1]);

                        final p = await SharedPreferences.getInstance();
                        await p.setString('mic_locale', l[1]);
                      },
                      child: GlassBox(
                        highlight: _micLocale == l[1],
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                l[0],
                                style: TextStyle(
                                  fontSize: 16,
                                  color: fgOf(ctx),
                                ),
                              ),
                            ),
                            if (_micLocale == l[1])
                              Icon(Icons.check_rounded, color: fgOf(ctx)),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ---------- settings ----------

  Future<void> _openSettings() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const SettingsScreen()),
    );

    if (!mounted) return;

    // Chat history may have been cleared in Settings.
    await _refreshChats();

    if (!mounted || _loading || _preparing) return;

    if (_chat.msgs.isNotEmpty && !_chats.any((c) => c.id == _chat.id)) {
      setState(() {
        _chat = Chat(id: ChatStore.newId());
        _bot = null;
        _activity = '';
      });
    }
  }

  // ---------- attachments (+ button) ----------

  void _openAttachMenu() {
    if (_loading || _preparing) return;

    FocusScope.of(context).unfocus();

    showAttachSheet(
      context,
      onFiles: () => _pick(AttachmentService.pickFiles),
      onCamera: _takePhoto,
      onGallery: () => _pick(AttachmentService.pickGallery),
    );
  }

  Future<void> _pick(Future<List<ZaraAttachment>> Function() picker) async {
    try {
      final list = await picker();
      if (!mounted) return;
      _addAttachments(list);
    } catch (_) {
      _note('Could not open the picker. Please try again.');
    }
  }

  Future<void> _takePhoto() async {
    try {
      final a = await AttachmentService.takePhoto();
      if (!mounted || a == null) return;
      _addAttachments([a]);
    } catch (_) {
      _note('Camera could not be opened. Please allow camera permission for Zara and try again.');
    }
  }

  void _addAttachments(List<ZaraAttachment> list) {
    if (list.isEmpty) return;

    var skipped = 0;
    final added = <ZaraAttachment>[];

    setState(() {
      for (final a in list) {
        if (_pending.any((p) => p.path == a.path)) continue;

        if (_pending.length >= kMaxAttachCount) {
          skipped++;
          continue;
        }

        _pending.add(a);
        added.add(a);
      }
    });

    for (final a in added) {
      _startUpload(a);
    }

    if (skipped > 0) {
      _note('Only $kMaxAttachCount attachments can be sent in one message.');
    }
  }

  // Upload one file and let the backend read it, in the background.
  void _startUpload(ZaraAttachment a) {
    if (a.status == AttachStatus.unsupported || a.status == AttachStatus.ready) return;
    if (_jobs.containsKey(a.id)) return;

    final client = http.Client();
    _jobs[a.id] = client;
    _runUpload(a, client, _chat.id);
  }

  Future<void> _runUpload(ZaraAttachment a, http.Client client, String chatId) async {
    bool alive() => mounted && identical(_jobs[a.id], client);
    void Function()? release;

    try {
      if (a.remotePath == null) {
        setState(() {
          a.status = AttachStatus.uploading;
          a.progress = 0;
          a.error = null;
        });

        await AttachmentPipeline.upload(
          a,
          chatId: chatId,
          client: client,
          onProgress: (p) {
            if (alive() && (p - a.progress >= 0.02 || p >= 1)) {
              setState(() => a.progress = p);
            }
          },
        );
      }

      if (alive()) {
        setState(() {
          a.status = AttachStatus.processing;
          a.error = null;
        });

        final before = _readQueue;
        final turn = Completer<void>();
        _readQueue = turn.future;
        release = turn.complete;
        await before;

        if (alive()) {
          await AttachmentPipeline.process(
            [a],
            client: client,
            onUpdate: () {
              if (mounted) setState(() {});
            },
          );
        }
      }
    } catch (e) {
      if (alive()) {
        setState(() {
          a.status = AttachStatus.failed;
          a.error = AttachmentPipeline.friendly(e);
        });
      }
    } finally {
      release?.call();
      // Removed while it was on the way: do not leave the file in Storage.
      final path = a.remotePath;
      if (_removedIds.remove(a.id) && path != null) AttachmentPipeline.deleteRemote([path]);
      if (identical(_jobs[a.id], client)) {
        _jobs.remove(a.id);
        if (mounted) setState(() {});
      }
      client.close();
    }
  }

  void _removeAttachment(ZaraAttachment a) {
    final client = _jobs.remove(a.id);
    if (client != null) _removedIds.add(a.id);
    client?.close(); // stops the running upload
    setState(() => _pending.remove(a));

    final path = a.remotePath;
    if (client == null && path != null) AttachmentPipeline.deleteRemote([path]);
  }

  void _cancelPreparation() {
    if (!_preparing) return;

    _cancelPrep = true;
    DeviceService.cancel();

    // Closing the connection stops the running upload; a fresh one is made for the next try.
    _upClient.close();
    _upClient = http.Client();
  }

  // Validate -> upload -> let the backend read the files. Returns true only when every
  // attachment is ready. Files that were already uploaded are never uploaded again.
  Future<bool> _prepareAttachments() async {
    final blocked = _pending
        .where((a) => a.status == AttachStatus.unsupported && a.remotePath == null)
        .toList();

    if (blocked.isNotEmpty) {
      _note('${blocked.first.name}: ${blocked.first.error ?? 'not supported'}. Remove it to continue.');
      return false;
    }

    setState(() => _preparing = true);
    _cancelPrep = false;

    try {
      for (final a in _pending.toList()) {
        _startUpload(a); // does nothing for finished or running ones
      }

      while (_pending.any((a) => _jobs.containsKey(a.id))) {
        if (_cancelPrep || !mounted) return false;
        await Future<void>.delayed(const Duration(milliseconds: 150));
      }

      if (!mounted || _cancelPrep) return false;

      return _pending.every((a) =>
          a.status == AttachStatus.ready ||
          (a.status == AttachStatus.unsupported && a.remotePath != null));
    } finally {
      if (mounted) setState(() => _preparing = false);
    }
  }

  // ---------- stop generation ----------

  Future<void> _stopGeneration() async {
    if (!_loading) return;

    _stopRequested = true;
    GmailService.cancel();
    ExtraService.cancel();
    DeviceService.cancel();

    if (mounted) {
      setState(() {
        _activity = 'Stopping...';
      });
    }

    // Closing the client interrupts the active HTTP stream; a fresh one is made for the next message.
    _http.close();
    _http = http.Client();
  }

  // ---------- sending ----------

  Future<void> _send() async {
    if (_loading || _preparing) return;

    if (_sendWaiting) return;

    // Voice input: Send waits until the speech has been fully converted to text,
    // so a half-finished sentence is never sent.
    if (_listening || _micWaiting) {
      _sendWaiting = true;
      _note('Converting your voice to text...');
      if (_listening) {
        await _stopMic();
      } else {
        await _stopping;
      }
      _sendWaiting = false;
      if (!mounted) return;
      if (_micWaiting) {
        _note('Your voice is still being converted. Please wait a moment and press Send again.');
        return;
      }
    }

    // Phone connectors (Contacts / Gallery): a cheap keyword check first, then the AI decides.
    Map<String, dynamic>? devicePlan;
    final peek = _ctrl.text.trim();

    // The user is answering a numbered list ("1", "second one", "Alok wala").
    if (_numberPick != null && _pending.isEmpty && peek.isNotEmpty) {
      final opts = (_numberPick!['opts'] as List).whereType<Map>().toList();
      final idx = ContactMatch.resolvePick(peek, opts.map((o) => (o['name'] ?? '').toString()).toList());
      _numberPick = null;
      if (idx != null) {
        final hi = _hasDeva(peek);
        if (idx < 0) {
          await _deviceExchange(
            peek,
            hi ? 'ठीक है, रद्द कर दिया।' : 'Okay, cancelled.',
            {'kind': 'contacts', 'title': 'Call', 'status': 'done', 'steps': ['Cancelled by you']},
          );
          return;
        }
        final o = opts[idx];
        final number = (o['number'] ?? '').toString();
        final ok = await DeviceService.dial(number);
        await _deviceExchange(
          peek,
          ok
              ? (hi
                  ? '${o['name']} ($number) के लिए डायलर खोल दिया। कॉल का हरा बटन दबाइए।'
                  : 'Opening the dialer for ${o['name']} ($number). Press the call button to call.')
              : 'Could not open the dialer.',
          {
            'kind': 'contacts',
            'title': 'Call',
            'status': ok ? 'done' : 'error',
            'steps': ['You picked number ${idx + 1}', 'Found ${o['name']}', ok ? 'Opened the phone dialer with $number' : 'Could not open the dialer'],
            'items': [
              {'name': o['name'], 'phones': [number], 'emails': <String>[]},
            ],
          },
        );
        return;
      }
    }

    // "Remember that ..." / "show what you remember"
    if (_pending.isEmpty && peek.isNotEmpty && MemoryService.wantsList(peek)) {
      _ctrl.clear();
      await MemoryService.showList(context);
      return;
    }
    final fact = _pending.isEmpty ? MemoryService.factIn(peek) : null;
    if (fact != null) {
      final answer = await MemoryService.add(fact);
      if (!mounted) return;
      final chat = _chat;
      if (chat.title == kNewChatTitle) chat.title = _makeChatTitle(peek);
      setState(() {
        chat.msgs.add(Msg(peek, true));
        chat.msgs.add(Msg(answer, false, info: 'Memory'));
        _ctrl.clear();
        _loading = false;
        _activity = '';
      });
      _scrollDown();
      chat.updated = DateTime.now().millisecondsSinceEpoch;
      await ChatStore.save(chat);
      return;
    }

    // Zara Plus: timers, song list, mail alerts, volume, brightness, settings, contacts
    if (_pending.isEmpty && peek.isNotEmpty) {
      final done = await ZaraPlus.handle(context, peek);
      if (!mounted) return;
      if (done != null) {
        if (done.isEmpty) {
          _ctrl.clear();
          return;
        }
        final chat = _chat;
        if (chat.title == kNewChatTitle) chat.title = _makeChatTitle(peek);
        setState(() {
          chat.msgs.add(Msg(peek, true));
          chat.msgs.add(Msg(done, false, info: 'Zara Plus'));
          _ctrl.clear();
          _loading = false;
          _activity = '';
        });
        _scrollDown();
        chat.updated = DateTime.now().millisecondsSinceEpoch;
        await ChatStore.save(chat);
        return;
      }
    }

    // "Play the songs on my phone"
    if (_pending.isEmpty && peek.isNotEmpty && LocalMusic.looks(peek)) {
      _ctrl.clear();
      FocusManager.instance.primaryFocus?.unfocus();
      await LocalMusic.open(context);
      return;
    }

    // "Send this tomorrow at 9" / "show scheduled messages"
    if (_pending.isEmpty && peek.isNotEmpty && ScheduleService.wantsList(peek)) {
      _ctrl.clear();
      await ScheduleService.showList(context);
      return;
    }
    if (_pending.isEmpty && peek.isNotEmpty && ScheduleService.looks(peek)) {
      Map<String, dynamic>? plan;
      _cancelPrep = false;
      setState(() => _preparing = true);
      try {
        plan = await ScheduleService.parse(peek);
      } catch (_) {
        if (mounted) setState(() => _preparing = false);
        _note('Scheduling could not be checked. Your message is still in the box.');
        return;
      }
      if (mounted) setState(() => _preparing = false);
      if (!mounted || _cancelPrep) return;
      if (plan != null) {
        final reply = await ScheduleService.confirm(context, plan);
        if (!mounted) return;
        if (reply == null) {
          _note('Not scheduled. Your message is still in the box.');
          return;
        }
        final chat = _chat;
        if (chat.title == kNewChatTitle) chat.title = _makeChatTitle(peek);
        setState(() {
          chat.msgs.add(Msg(peek, true));
          chat.msgs.add(Msg(reply, false, info: 'Schedule'));
          _ctrl.clear();
          _loading = false;
          _activity = '';
        });
        _scrollDown();
        chat.updated = DateTime.now().millisecondsSinceEpoch;
        await ChatStore.save(chat);
        return;
      }
    }

    // Alarm / timer / reminder / open app / WhatsApp & SMS draft / Maps: done on the phone itself.
    if (_pending.isEmpty && peek.isNotEmpty) {
      PhoneResult? pr;
      try {
        if (NotifService.looks(peek)) {
          _cancelPrep = false;
          if (mounted) setState(() => _preparing = true);
          _note('Reading your notifications...');
          pr = await NotifService.run(peek);
          if (mounted) setState(() => _preparing = false);
          if (_cancelPrep) return; // stopped: the message stays in the box
        } else {
          pr = await PhoneActions.handle(peek);
        }
      } catch (_) {
        pr = null;
        if (mounted && _preparing) setState(() => _preparing = false);
      }
      final res = pr;
      if (res != null) {
        final chat = _chat;
        if (chat.title == kNewChatTitle) chat.title = _makeChatTitle(peek);
        if (mounted) {
          setState(() {
            chat.msgs.add(Msg(peek, true));
            chat.msgs.add(Msg(res.reply, false, info: 'Phone'));
            _ctrl.clear();
            _loading = false;
            _activity = '';
          });
          _scrollDown();
        }
        chat.updated = DateTime.now().millisecondsSinceEpoch;
        await ChatStore.save(chat);
        return;
      }
    }

    if (_pending.isEmpty && peek.isNotEmpty && DeviceService.maybe(peek)) {
      _cancelPrep = false;
      setState(() => _preparing = true);
      devicePlan = await DeviceService.plan(peek);
      if (mounted) setState(() => _preparing = false);
      if (!mounted) return;
      if (_cancelPrep) return; // stopped: the message stays in the box

      final tool0 = (devicePlan?['tool'] ?? '').toString();

      // Find a photo: live scan, then "Is this the photo?"
      if (devicePlan != null && tool0 == 'gallery_pick') {
        final found = await DeviceService.findPhotos(
          album: (devicePlan['album'] ?? '').toString(),
          since: (devicePlan['since'] ?? '').toString(),
          until: (devicePlan['until'] ?? '').toString(),
          limit: 12,
        );
        if (!mounted) return;

        if (found.isEmpty) {
          _note('No matching photo was found in your gallery. Your message is still in the box.');
          return;
        }

        final chosen = await Navigator.of(context).push<List<AssetEntity>>(
          MaterialPageRoute(builder: (_) => PhotoFinderScreen(candidates: found, mode: 'find')),
        );
        if (!mounted) return;

        if (chosen == null || chosen.isEmpty) {
          _note('Okay, no photo was used. Your message is still in the box.');
          return;
        }

        if (devicePlan['show_only'] == true) {
          final paths = await DeviceService.pathsOf(chosen);
          await _deviceExchange(
            peek,
            'Here is the photo you confirmed.',
            {
              'kind': 'photos',
              'title': 'Gallery',
              'status': 'done',
              'steps': ['Searched your gallery', 'Found ${found.length} candidate photo(s)', 'You confirmed this photo'],
              'paths': paths,
              'ids': chosen.map((e) => e.id).toList(),
            },
          );
          return;
        }

        final photos = await DeviceService.toAttachments(chosen);
        if (!mounted) return;
        if (photos.isEmpty) {
          _note('The photo could not be opened.');
          return;
        }
        _addAttachments(photos); // continues as a normal message with the photo attached
        devicePlan = null;
      }

      // Delete photos: preview, tick, Zara asks, then Android asks once more.
      if (devicePlan != null && tool0 == 'gallery_delete') {
        final cnt = (devicePlan['count'] is num) ? (devicePlan['count'] as num).toInt().clamp(1, 5) : 1;
        final found = await DeviceService.findPhotos(
          album: (devicePlan['album'] ?? '').toString(),
          since: (devicePlan['since'] ?? '').toString(),
          until: (devicePlan['until'] ?? '').toString(),
          limit: cnt,
        );
        if (!mounted) return;

        if (found.isEmpty) {
          _note('No matching photo was found in your gallery. Your message is still in the box.');
          return;
        }

        final chosen = await Navigator.of(context).push<List<AssetEntity>>(
          MaterialPageRoute(builder: (_) => PhotoFinderScreen(candidates: found, mode: 'delete')),
        );
        if (!mounted) return;

        if (chosen == null || chosen.isEmpty) {
          _note('Nothing was deleted. Your message is still in the box.');
          return;
        }

        final n = await DeviceService.deletePhotos(chosen);
        if (!mounted) return;

        await _deviceExchange(
          peek,
          n > 0 ? 'Deleted $n photo${n == 1 ? '' : 's'} from your gallery.' : 'Nothing was deleted (the Android confirmation was declined).',
          {
            'kind': 'photos',
            'title': 'Gallery',
            'status': n > 0 ? 'done' : 'error',
            'steps': [
              'Searched your gallery',
              'You selected ${chosen.length} photo(s) to delete',
              n > 0 ? 'Deleted $n photo(s)' : 'Android confirmation was declined',
            ],
          },
        );
        return;
      }
    }

    final text = _ctrl.text.trim();
    final hasAtt = _pending.isNotEmpty;

    if (text.isEmpty && !hasAtt) return;

    // Anything the speech engine still reports for this recording is ignored from now on.
    _micIgnore = true;

    // Plain text messages keep exactly the old fast path.
    if (!hasAtt) _ctrl.clear();

    _stopRequested = false;

    await _stopSpeaking();

    if (!mounted) return;

    var refs = <AttachmentRef>[];

    // One attached photo + a sentence that may be an edit request ("make it realistic"):
    // ask the router first, so the photo is edited instead of being uploaded for analysis.
    Map<String, dynamic>? editRoute;
    Uint8List? editSource;
    String? editSrcPath;

    final lastPath = _lastGenImagePath();
    final oneImage = hasAtt && _pending.length == 1 && _pending.first.kind == AttachKind.image;

    if (oneImage && GenIntent.maybe(text, hasImage: true, hasLast: lastPath != null)) {
      setState(() => _preparing = true);
      final r0 = await GenService.route(
        _http,
        text,
        hasImage: true,
        hasLast: lastPath != null,
        context: _routeContext(_chat),
      );
      if (mounted) setState(() => _preparing = false);
      if (!mounted) return;

      if (r0 != null && r0['action'] == 'image_edit' && _pending.isNotEmpty) {
        editSrcPath = _pending.first.path;
        editSource = await GenIO.prepareEditImage(editSrcPath);
        if (editSource != null) editRoute = r0;
      }
    }

    if (hasAtt && editRoute == null) {
      final ready = await _prepareAttachments();
      if (!ready || !mounted) return; // the text and files stay in the box so you can retry

      if (_pending.isEmpty && text.isEmpty) return; // every file was removed meanwhile

      refs = _pending.map((a) => a.toRef()).toList();
      _ctrl.clear();
    } else if (hasAtt) {
      // The photo is being edited from the phone, so its upload is not needed any more.
      for (final a in _pending) {
        _jobs.remove(a.id)?.close();
      }
      refs = _pending.map((a) => a.toRef()).toList();
      _ctrl.clear();
    }

    final chat = _chat;

    if (chat.title == kNewChatTitle) {
      chat.title = _makeChatTitle(text.isNotEmpty ? text : refs.first.name);
    }

    setState(() {
      chat.msgs.add(Msg(text, true, attachments: refs));
      _pending.clear();
      _loading = true;
      _bot = null;
      _activity = refs.isEmpty
          ? 'Thinking...'
          : 'Analyzing ${refs.length} attachment${refs.length == 1 ? '' : 's'}...';
    });

    _scrollDown();

    // Photo edit decided before upload
    if (editRoute != null && editSource != null) {
      await _runGeneration(
        chat,
        (editRoute['prompt'] ?? text).toString(),
        GenKind.image,
        aspect: (editRoute['aspect'] ?? 'square').toString(),
        source: editSource,
        sourcePath: editSrcPath,
        strength: (editRoute['strength'] is num) ? (editRoute['strength'] as num).toDouble() : 0.55,
      );
      return;
    }

    // Contacts / gallery questions decided above.
    if (refs.isEmpty && devicePlan != null) {
      final handled = await _deviceTurn(chat, text, devicePlan);
      if (handled) return;
      if (mounted) setState(() => _activity = 'Thinking...');
    }

    // "pause / next / stop": control the music (Zara's player, or the app that is playing)
    if (refs.isEmpty) {
      final cmd = MediaControl.commandFor(text);
      if (cmd != null && (MusicController.instance.active || MediaControl.externalMusicLikely)) {
        final msg = await MediaControl.run(cmd);
        if (msg.isNotEmpty && mounted) {
          setState(() {
            chat.msgs.add(Msg(msg, false, isNotice: true));
            _loading = false;
            _activity = '';
          });
          _scrollDown();
          await ChatStore.save(chat);
          return;
        }
      }
    }

    // Gmail: when Gmail is connected and the message is about email, the Gmail assistant handles it.
    if (refs.isEmpty && GmailService.connected) {
      var followUp = false;
      if (chat.msgs.length >= 2) {
        final prev = chat.msgs[chat.msgs.length - 2];
        followUp = !prev.mine && prev.info == 'Gmail';
      }
      if (GmailService.looksLikeMail(text, followUp: followUp)) {
        final handled = await _gmailTurn(chat, text);
        if (handled) return;
        if (mounted) setState(() => _activity = 'Thinking...');
      }
    }

    // Google Calendar / Tasks / Drive / YouTube / Telegram (only the ones the user turned on).
    if (refs.isEmpty && ExtraService.anyEnabled) {
      var followUp = false;
      if (chat.msgs.length >= 2) {
        final prev = chat.msgs[chat.msgs.length - 2];
        followUp = !prev.mine && prev.info == 'Connectors';
      }
      final feats = ExtraService.featuresFor(text, followUp: followUp);
      if (feats.isNotEmpty) {
        final handled = await _extraTurn(chat, text, feats);
        if (handled) return;
        if (mounted) setState(() => _activity = 'Thinking...');
      }
    }

    // Plain message: let the AI router understand what is wanted (picture, file, edit, or just chat).
    if (refs.isEmpty) {
      final hasLast = lastPath != null;
      GenKind genKind = GenKind.none;
      var genPrompt = text;
      var genAspect = 'square';
      var genStrength = 0.55;
      Uint8List? genSource;
      String? genSrcPath;
      Map<String, dynamic>? genOverlay;

      if (GenIntent.maybe(text, hasImage: false, hasLast: hasLast)) {
        final r = await GenService.route(
          _http,
          text,
          hasImage: false,
          hasLast: hasLast,
          context: _routeContext(chat),
        );

        if (!mounted) return;

        if (_stopRequested) {
          setState(() {
            chat.msgs.add(Msg(
              'You stopped this response. No further response was generated.',
              false,
              isNotice: true,
            ));
            _loading = false;
            _activity = '';
          });
          _stopRequested = false;
          await ChatStore.save(chat);
          return;
        }

        if (r != null) {
          final action = (r['action'] ?? 'chat').toString();
          genAspect = (r['aspect'] ?? 'square').toString();
          if (r['strength'] is num) genStrength = (r['strength'] as num).toDouble();

          if (action == 'image') {
            genKind = GenKind.image;
            genPrompt = (r['prompt'] ?? text).toString();
            if (r['overlay'] is Map) genOverlay = Map<String, dynamic>.from(r['overlay'] as Map);
          } else if (action == 'image_edit' && lastPath != null) {
            genSource = await GenIO.prepareEditImage(lastPath);
            if (genSource != null) {
              genKind = GenKind.image;
              genSrcPath = lastPath;
              genPrompt = (r['prompt'] ?? text).toString();
            }
          } else if (action == 'file') {
            genKind = GenKind.file;
          }
        } else {
          // The router could not be reached: fall back to the simple keyword check.
          genKind = GenIntent.detect(text);
        }
      }

      if (genKind != GenKind.none) {
        await _runGeneration(
          chat,
          genKind == GenKind.file ? text : genPrompt,
          genKind,
          aspect: genAspect,
          source: genSource,
          sourcePath: genSrcPath,
          strength: genStrength,
          overlay: genOverlay,
        );
        return;
      }
    }

    // Ask the server (in parallel) whether this message really needs a web search,
    // so "Searching the Web..." is only shown when that is true.
    _chatStage = 0;
    if (refs.isEmpty) {
      GenService.plan(_http, text).then((p) {
        if (p == null || !mounted || !_loading || _bot != null || _stopRequested) return;
        if (p['search'] == true && _chatStage == 0) {
          setState(() => _activity = 'Searching the Web...');
        }
      });
    }

    final r = await _askBackend(chat, (t) {
      if (!mounted || _stopRequested) return;

      _chatStage = 2;

      // Redraw at most ~15 times a second while text streams in (keeps scrolling smooth).
      if (_bot != null) {
        _bot!.text = t;
        final now = DateTime.now();
        if (now.difference(_lastStreamPaint).inMilliseconds < 70) return;
        _lastStreamPaint = now;
      } else {
        _lastStreamPaint = DateTime.now();
      }

      setState(() {
        _activity = 'Generating Response...';

        if (_bot == null) {
          _bot = Msg(t, false);
          chat.msgs.add(_bot!);
        } else {
          _bot!.text = t;
        }
      });

      _scrollDown(jump: true);
    });

    if (!mounted) return;

    final wasStopped = _stopRequested;
    final warn = !wasStopped && !r.isError && needsVerification(r.text, r.verify);
    setState(() {
      if (wasStopped) {
        // Keep any partial response already streamed into the chat.
        if (_bot != null && r.text.trim().isNotEmpty) {
          _bot!.text = r.text;
          _bot!.info = r.info;
        } else if (_bot == null && r.text.trim().isNotEmpty) {
          chat.msgs.add(Msg(r.text, false, info: r.info));
        }
        chat.msgs.add(Msg(
          'You stopped this response. No further response was generated.',
          false,
          isNotice: true,
        ));
      } else if (r.isError) {
        chat.msgs.add(Msg(r.text, false, isError: true));
      } else if (_bot != null) {
        _bot!.text = r.text;
        _bot!.info = r.info;
        _bot!.check = warn;
      } else if (r.text.trim().isNotEmpty) {
        chat.msgs.add(Msg(r.text, false, info: r.info, check: warn));
      }

      _bot = null;
      _loading = false;
      _activity = '';
    });

    _scrollDown();

    chat.updated = DateTime.now().millisecondsSinceEpoch;

    await ChatStore.save(chat);

    _stopRequested = false;
  }

  // ---------- phone connectors ----------

  // Adds your message and Zara's reply (with a live card) to the chat, for tasks done before sending.
  Future<void> _deviceExchange(String userText, String reply, Map<String, dynamic> live) async {
    final chat = _chat;
    if (chat.title == kNewChatTitle) chat.title = _makeChatTitle(userText);
    setState(() {
      chat.msgs.add(Msg(userText, true));
      chat.msgs.add(Msg(reply, false, live: live, info: 'Phone'));
      _ctrl.clear();
      _loading = false;
      _activity = '';
    });
    _scrollDown();
    chat.updated = DateTime.now().millisecondsSinceEpoch;
    await ChatStore.save(chat);
  }

  Future<void> _deviceFinish(Chat chat, String reply, {bool error = false, Map<String, dynamic>? live}) async {
    if (!mounted) return;
    if (_stopRequested) {
      _stopRequested = false;
      setState(() {
        chat.msgs.add(Msg('You stopped this response. No further response was generated.', false, isNotice: true));
        _bot = null;
        _loading = false;
        _activity = '';
      });
      await ChatStore.save(chat);
      return;
    }
    setState(() {
      chat.msgs.add(Msg(reply, false, isError: error, info: error ? null : 'Phone', live: live));
      _bot = null;
      _loading = false;
      _activity = '';
    });
    _scrollDown();
    chat.updated = DateTime.now().millisecondsSinceEpoch;
    await ChatStore.save(chat);
  }

  // Returns true when handled here (false = carry on as a normal chat message).
  Future<bool> _deviceTurn(Chat chat, String text, Map<String, dynamic> plan) async {
    final tool = (plan['tool'] ?? '').toString();

    try {
      if (mounted) setState(() => _activity = 'Checking your phone...');

      if (tool == 'contacts_search') {
        final res = await DeviceService.searchContacts(
          (plan['query'] ?? '').toString(),
          alt: (plan['alt'] ?? '').toString(),
        );
        final reply = await DeviceService.answer(text, tool, res);
        await _deviceFinish(
          chat,
          reply ?? (res.isEmpty ? 'No matching contact found.' : res.map((c) => '${c['name']}: ${(c['phones'] as List).join(', ')}').join('\n')),
          live: {
            'kind': 'contacts',
            'title': 'Contacts',
            'status': 'done',
            'steps': ['Searched your contacts for "${plan['query']}"', res.isEmpty ? 'No match found' : 'Found ${res.length} contact(s)'],
            'items': res,
          },
        );
        return true;
      }

      if (tool == 'contact_call') {
        final query = (plan['query'] ?? '').toString();
        final hi = _hasDeva(text);
        final res = await DeviceService.searchContacts(query, alt: (plan['alt'] ?? '').toString());
        final withPhone = res.where((c) => (c['phones'] as List).isNotEmpty).toList();

        if (withPhone.isEmpty) {
          await _deviceFinish(
            chat,
            hi
                ? 'इस नाम का कोई कॉन्टैक्ट नहीं मिला: "$query"। दूसरी स्पेलिंग से कोशिश करें।'
                : 'I could not find a contact like "$query". Try another spelling.',
            live: {
              'kind': 'contacts',
              'title': 'Call',
              'status': 'done',
              'steps': ['Searched your contacts for "$query"', 'No match found'],
            },
          );
          return true;
        }

        final opts = DeviceService.phoneOptions(DeviceService.isClear(withPhone) ? [withPhone.first] : withPhone);

        if (opts.length == 1) {
          final o = opts.first;
          final number = o['number'].toString();
          final ok = _stopRequested ? false : await DeviceService.dial(number);
          await _deviceFinish(
            chat,
            ok
                ? (hi
                    ? '${o['name']} ($number) के लिए डायलर खोल दिया। कॉल का हरा बटन दबाइए।'
                    : 'Opening the dialer for ${o['name']} ($number). Press the call button to call.')
                : 'Could not open the dialer.',
            error: !ok,
            live: ok
                ? {
                    'kind': 'contacts',
                    'title': 'Call',
                    'status': 'done',
                    'steps': ['Searched your contacts for "$query"', 'Found ${o['name']}', 'Opened the phone dialer with $number'],
                    'items': [
                      {'name': o['name'], 'phones': [number], 'emails': o['emails'] ?? <String>[]},
                    ],
                  }
                : null,
          );
          return true;
        }

        // Several people (or numbers) fit: show a numbered list and wait for the answer.
        _numberPick = {'opts': opts};
        await _deviceFinish(
          chat,
          _pickText(opts, hi),
          live: {
            'kind': 'contacts',
            'title': 'Which one?',
            'status': 'waiting',
            'steps': ['Searched your contacts for "$query"', 'Found ${opts.length} matching numbers', 'Waiting for your choice'],
            'items': [
              for (var i = 0; i < opts.length; i++)
                {'n': i + 1, 'name': opts[i]['name'], 'phones': [opts[i]['number']], 'emails': opts[i]['emails'] ?? <String>[]},
            ],
          },
        );
        return true;
      }

      if (tool == 'pcal_add') {
        final hi = _hasDeva(text);
        final title = (plan['title'] ?? '').toString();
        final r = await DeviceService.addPhoneEvent(
          title: title,
          start: (plan['start'] ?? '').toString(),
          end: (plan['end'] ?? '').toString(),
          allDay: plan['all_day'] == true,
          location: (plan['location'] ?? '').toString(),
          notes: (plan['notes'] ?? '').toString(),
          reminderMin: (plan['reminder_min'] is num) ? (plan['reminder_min'] as num).toInt() : 30,
        );
        final ok = r['ok'] == true;
        final err = (r['error'] ?? '').toString();

        String reply;
        if (ok) {
          final when = r['all_day'] == true ? '${r['start']} (all day)' : '${r['start']}';
          final rem = (r['reminder_min'] is num && (r['reminder_min'] as num) > 0)
              ? (hi ? '\nरिमाइंडर: ${r['reminder_min']} मिनट पहले' : '\nReminder: ${r['reminder_min']} min before')
              : '';
          reply = hi
              ? 'फ़ोन के कैलेंडर में जोड़ दिया ✅\n$title\n$when$rem'
              : 'Added to your phone calendar ✅\n$title\n$when$rem';
        } else if (err == 'no_calendar') {
          reply = hi
              ? 'फ़ोन में ऐसा कैलेंडर नहीं मिला जिसमें लिख सकें। फ़ोन का Calendar ऐप एक बार खोलकर देखिए।'
              : 'No writable calendar was found on this phone. Open the phone Calendar app once and try again.';
        } else if (err == 'bad_date') {
          reply = hi ? 'तारीख़ समझ नहीं आई। तारीख़ और समय के साथ दोबारा बताइए।' : 'I could not understand the date. Please say the date and time again.';
        } else {
          reply = hi
              ? 'इवेंट सेव नहीं हो पाया। Settings में Phone calendar को दोबारा Connect करके Calendar की अनुमति दीजिए।'
              : 'The event could not be saved. In Settings, connect Phone calendar again and allow the Calendar permission.';
        }

        await _deviceFinish(
          chat,
          reply,
          error: !ok,
          live: {
            'kind': 'calendar',
            'title': 'Phone calendar',
            'status': ok ? 'done' : 'error',
            'steps': ['Understood: "$title"', 'Opened your phone calendar', ok ? 'Event added' : 'Could not save the event'],
            if (ok)
              'details': [
                {
                  'title': title,
                  'sub': [r['start'], r['location']].where((e) => e != null && e.toString().isNotEmpty).join(' · '),
                  'url': '',
                },
              ],
          },
        );
        return true;
      }

      if (tool == 'pcal_list') {
        final events = await DeviceService.listPhoneEvents((plan['from'] ?? '').toString(), (plan['to'] ?? '').toString());
        final reply = await DeviceService.answer(text, tool, events);
        await _deviceFinish(
          chat,
          reply ??
              (events.isEmpty
                  ? 'Nothing is on your phone calendar for that time.'
                  : events.map((e) => '${e['start']}  ${e['title']}').join('\n')),
          live: {
            'kind': 'calendar',
            'title': 'Phone calendar',
            'status': 'done',
            'steps': ['Opened your phone calendar', events.isEmpty ? 'No events found' : 'Found ${events.length} event(s)'],
            if (events.isNotEmpty)
              'details': [
                for (final e in events)
                  {'title': e['title'], 'sub': [e['start'], e['location']].where((x) => x != null && x.toString().isNotEmpty).join(' · '), 'url': ''},
              ],
          },
        );
        return true;
      }

      if (tool == 'gallery_search') {
        return await _gallerySearchTurn(chat, text, plan);
      }

      if (tool == 'contacts_add') {
        final name = (plan['name'] ?? '').toString();
        final phone = (plan['phone'] ?? '').toString();
        final email = (plan['email'] ?? '').toString();

        if (mounted) setState(() => _loading = false);

        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Save this contact?'),
            content: Text('Name: $name\nPhone: $phone${email.isEmpty ? '' : '\nEmail: $email'}'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
            ],
          ),
        );

        if (ok != true) {
          await _deviceFinish(chat, 'Cancelled. The contact was not saved.');
          return true;
        }

        final saved = await DeviceService.addContact(name, phone, email);
        await _deviceFinish(
          chat,
          saved ? 'Saved $name ($phone) to your contacts.' : 'Could not save the contact. Please allow the Contacts permission.',
          error: !saved,
        );
        return true;
      }

      if (tool == 'gallery_info') {
        final info = await DeviceService.galleryInfo();
        final reply = await DeviceService.answer(text, tool, info);
        await _deviceFinish(chat, reply ?? 'You have ${info['total_photos'] ?? 0} photos.');
        return true;
      }
    } catch (_) {
      // fall through: answer as a normal chat message instead
    }

    return false;
  }

  bool _hasDeva(String t) => RegExp(r'[\u0900-\u097F]').hasMatch(t);

  String _pickText(List<Map<String, dynamic>> opts, bool hi) {
    final b = StringBuffer(hi ? 'किसे कॉल करूँ? नंबर बताइए:\n' : 'Which one should I call? Tell me the number:\n');
    for (var i = 0; i < opts.length; i++) {
      b.writeln('${i + 1}. ${opts[i]['name']} — ${opts[i]['number']}');
    }
    return b.toString().trim();
  }

  // Finds photos by what is in them (objects, places, text), on the phone. Shows live progress.
  Future<bool> _gallerySearchTurn(Chat chat, String text, Map<String, dynamic> plan) async {
    final terms = (plan['terms'] is List) ? (plan['terms'] as List).map((e) => e.toString()).toList() : <String>[];
    final person = (plan['person'] ?? '').toString();
    final count = plan['mode'] == 'count';

    // Zara cannot tell WHO is in a photo. Say so instead of giving a wrong count.
    if (person.isNotEmpty) {
      final reply = await DeviceService.answer(text, 'gallery_search', {
        'note': 'people_not_recognised',
        'detail': 'Zara cannot recognise who is in a photo. It can search by what is in the picture (objects, places, food, animals) or by text written in it.',
        'asked_person': person,
      });
      await _deviceFinish(
        chat,
        reply ??
            'I cannot recognise who is in a photo, so I cannot count photos of a person. I can search by what is in the picture (food, beach, dog...) or by text written in it.',
        live: {
          'kind': 'photos',
          'title': 'Gallery search',
          'status': 'done',
          'steps': ['Understood: photos of "$person"', 'Zara cannot identify people in photos'],
        },
      );
      return true;
    }

    final live = <String, dynamic>{
      'kind': 'photos',
      'title': 'Gallery search',
      'status': 'running',
      'steps': <String>['Looking for: ${terms.join(', ')}'],
      'paths': <String>[],
      'ids': <String>[],
    };
    final liveMsg = Msg('', false, live: live);
    setState(() {
      chat.msgs.add(liveMsg);
      _bot = liveMsg;
      _activity = 'Searching your gallery...';
    });
    _scrollDown();

    final steps = live['steps'] as List;
    var progressIndex = -1;

    final res = await DeviceService.searchGallery(
      terms: terms,
      since: (plan['since'] ?? '').toString(),
      until: (plan['until'] ?? '').toString(),
      cancelled: () => _stopRequested,
      onProgress: (done, total) {
        if (!mounted) return;
        final line = 'Looking at your photos: $done / $total';
        if (progressIndex < 0) {
          steps.add(line);
          progressIndex = steps.length - 1;
        } else {
          steps[progressIndex] = line;
        }
        LiveBus.instance.ping();
        setState(() => _activity = line);
      },
    );
    if (!mounted) return true;

    if (res['ok'] != true) {
      setState(() {
        chat.msgs.remove(liveMsg);
        chat.msgs.add(Msg('I could not open your gallery. Please connect Gallery in Settings and allow the permission.', false, isError: true));
        _bot = null;
        _loading = false;
        _activity = '';
      });
      await ChatStore.save(chat);
      return true;
    }

    final matches = (res['matches'] as List).cast<AssetEntity>();
    final scanned = (res['scanned'] as num).toInt();
    steps.add('Found ${matches.length} matching photo(s) among $scanned scanned');

    if (!count && matches.isNotEmpty) {
      final shown = matches.take(24).toList();
      live['paths'] = await DeviceService.pathsOf(shown);
    }
    live['status'] = 'done';
    LiveBus.instance.ping();

    final reply = await DeviceService.answer(text, 'gallery_search', {
      'matching_photos': matches.length,
      'scanned_total': scanned,
      'partial': res['partial'] == true,
      'mode': count ? 'count' : 'show',
      'searched_for': terms,
    });

    if (!mounted) return true;
    setState(() {
      liveMsg.text = reply ?? 'Found ${matches.length} matching photo(s) among the $scanned I looked at.';
      liveMsg.info = 'Phone';
      _bot = null;
      _loading = false;
      _activity = '';
    });
    _stopRequested = false;
    _scrollDown();
    chat.updated = DateTime.now().millisecondsSinceEpoch;
    await ChatStore.save(chat);
    return true;
  }

  // ---------- Google Calendar / Tasks / Drive / YouTube / Telegram ----------

  Future<bool> _extraTurn(Chat chat, String text, List<String> features) async {
    final prior = chat.msgs.where((m) => !m.isError && !m.isNotice && m.text.trim().isNotEmpty).toList();
    if (prior.isNotEmpty) prior.removeLast(); // the message just sent
    final tail = prior.length > 6 ? prior.sublist(prior.length - 6) : prior;
    final history = tail
        .map((m) => {
              'role': m.mine ? 'user' : 'zara',
              'text': m.text.length > 500 ? m.text.substring(0, 500) : m.text,
            })
        .toList();

    ExtraService.lastFeatures = features;
    if (mounted) setState(() => _activity = 'Checking your accounts...');

    const titles = {
      'calendar': 'Google Calendar',
      'tasks': 'Google Tasks',
      'drive': 'Google Drive',
      'youtube': 'YouTube',
      'telegram': 'Telegram',
    };

    final live = <String, dynamic>{
      'kind': features.length == 1 ? features.first : 'extras',
      'title': features.length == 1 ? (titles[features.first] ?? 'Zara') : 'Zara',
      'status': 'running',
      'steps': <String>[],
    };
    final liveMsg = Msg('', false, live: live);

    setState(() {
      chat.msgs.add(liveMsg);
      _bot = liveMsg;
    });
    _scrollDown();

    final r = _stopRequested
        ? const GmailReply()
        : await ExtraService.askLive(
      text,
      history,
      features,
      onStep: (step, data) {
        if (!mounted) return;
        (live['steps'] as List).add(step);
        if (data != null) live.addAll(data);
        LiveBus.instance.ping();
        setState(() => _activity = step);
        _scrollDown();
      },
    );
    if (!mounted) return true;

    if (_stopRequested) {
      setState(() {
        chat.msgs.remove(liveMsg);
        chat.msgs.add(Msg('You stopped this response. No further response was generated.', false, isNotice: true));
        _bot = null;
        _loading = false;
        _activity = '';
      });
      _stopRequested = false;
      await ChatStore.save(chat);
      return true;
    }

    if (r.fallback) {
      setState(() {
        chat.msgs.remove(liveMsg);
        _bot = null;
      });
      return false;
    }

    if (r.isError) {
      setState(() {
        chat.msgs.remove(liveMsg);
        chat.msgs.add(Msg(r.text.trim().isEmpty ? 'This could not be finished.' : r.text, false, isError: true));
        _bot = null;
        _loading = false;
        _activity = '';
      });
      _scrollDown();
      await ChatStore.save(chat);
      return true;
    }

    live['status'] = r.pending != null ? 'waiting' : 'done';
    LiveBus.instance.ping();

    // "play ..." with YouTube results: start the in-app player
    if (features.contains('youtube') &&
        RegExp(r'\b(play|chala|chalao|baja|bajao|bajado|sunao|suna do)\b|चला|बजा|सुना', caseSensitive: false).hasMatch(text)) {
      final vids = <Map<String, String>>[];
      for (final row in (live['details'] is List ? live['details'] as List : const [])) {
        if (row is! Map) continue;
        final id = youtubeIdFromUrl((row['url'] ?? '').toString());
        if (id != null) vids.add({'id': id, 'title': (row['title'] ?? '').toString()});
      }
      if (vids.isNotEmpty) MusicController.instance.playList(vids, 0);
    }

    setState(() {
      liveMsg.text = r.text.trim().isEmpty ? 'Done.' : r.text;
      liveMsg.info = 'Connectors';
      _bot = null;
      _loading = false;
      _activity = '';
    });
    _scrollDown();
    chat.updated = DateTime.now().millisecondsSinceEpoch;
    await ChatStore.save(chat);

    if (r.pending != null && mounted) {
      await _confirmExtra(chat, r.pending!, live);
    }
    return true;
  }

  // Deleting, inviting people and messaging other people always need the user's own OK.
  Future<void> _confirmExtra(Chat chat, Map<String, dynamic> a, Map<String, dynamic> live) async {
    void liveStep(String t, {String? status}) {
      (live['steps'] as List).add(t);
      if (status != null) live['status'] = status;
      LiveBus.instance.ping();
      if (mounted) setState(() {});
    }

    final type = (a['type'] ?? '').toString();
    final fg = fgOf(context);
    final dark = isDark(context);

    String title;
    String body;
    String yes;
    var danger = false;
    switch (type) {
      case 'cal_delete':
        title = 'Delete this event?';
        body = (a['title'] ?? '').toString().isEmpty ? 'The calendar event will be deleted.' : a['title'].toString();
        yes = 'Delete';
        danger = true;
        break;
      case 'task_delete':
        title = 'Delete this task?';
        body = (a['title'] ?? '').toString().isEmpty ? 'The task will be deleted.' : a['title'].toString();
        yes = 'Delete';
        danger = true;
        break;
      case 'cal_add':
        final ev = (a['event'] is Map) ? Map<String, dynamic>.from(a['event'] as Map) : <String, dynamic>{};
        final who = (ev['attendees'] is List) ? (ev['attendees'] as List).map((x) => (x as Map)['email']).join(', ') : '';
        title = 'Create event and invite?';
        body = '${ev['summary'] ?? ''}\n${((ev['start'] as Map?)?['dateTime'] ?? (ev['start'] as Map?)?['date'] ?? '').toString().replaceAll('T', ' ')}\nInvitations go by email to: $who';
        yes = 'Create';
        break;
      case 'tg_send':
        title = 'Send this Telegram message?';
        body = 'To: ${a['chat'] ?? ''}\n\n${a['text'] ?? ''}';
        yes = 'Send';
        break;
      default:
        return;
    }

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Zt.surface(dark),
        title: Text(title, style: TextStyle(color: fg, fontWeight: FontWeight.w800)),
        content: SingleChildScrollView(child: Text(body, style: TextStyle(color: fg, height: 1.3))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: danger ? FilledButton.styleFrom(backgroundColor: const Color(0xFFE5484D)) : null,
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(yes),
          ),
        ],
      ),
    );

    if (!mounted) return;

    if (ok != true) {
      liveStep('Cancelled by you', status: 'done');
      setState(() => chat.msgs.add(Msg('Cancelled. Nothing was changed.', false, isNotice: true)));
      await ChatStore.save(chat);
      return;
    }

    setState(() {
      _loading = true;
      _activity = 'Working...';
    });
    liveStep('You confirmed. Working...', status: 'running');

    final err = await ExtraService.execute(a);
    if (!mounted) return;

    liveStep(err == null ? 'Done' : 'Failed: $err', status: err == null ? 'done' : 'error');

    setState(() {
      _loading = false;
      _activity = '';
      chat.msgs.add(err == null ? Msg('Done \u2705', false, info: 'Connectors') : Msg(err, false, isError: true));
    });
    _scrollDown();
    chat.updated = DateTime.now().millisecondsSinceEpoch;
    await ChatStore.save(chat);
  }

  // ---------- Gmail ----------

  // Returns true when the Gmail assistant answered (false = not about email, continue as normal chat).
  Future<bool> _gmailTurn(Chat chat, String text) async {
    final prior = chat.msgs
        .where((m) => !m.isError && !m.isNotice && m.text.trim().isNotEmpty)
        .toList();
    if (prior.isNotEmpty) prior.removeLast(); // the message just sent
    final tail = prior.length > 6 ? prior.sublist(prior.length - 6) : prior;
    final history = tail
        .map((m) => {
              'role': m.mine ? 'user' : 'zara',
              'text': m.text.length > 500 ? m.text.substring(0, 500) : m.text,
            })
        .toList();

    if (mounted) setState(() => _activity = 'Checking Gmail...');

    // Live preview card: it fills with the real steps while the backend works.
    final live = <String, dynamic>{
      'kind': 'email',
      'title': 'Gmail',
      'status': 'running',
      'steps': <String>[],
    };
    final liveMsg = Msg('', false, live: live);

    setState(() {
      chat.msgs.add(liveMsg);
      _bot = liveMsg;
    });
    _scrollDown();

    final hints = await DeviceService.contactHints(text);

    final r = _stopRequested
        ? const GmailReply()
        : await GmailService.askLive(
      text,
      history,
      hints: hints,
      onStep: (step, data) {
        if (!mounted) return;
        (live['steps'] as List).add(step);
        if (data != null) live.addAll(data);
        LiveBus.instance.ping();
        setState(() => _activity = step);
        _scrollDown();
      },
    );
    if (!mounted) return true;

    if (_stopRequested) {
      setState(() {
        chat.msgs.remove(liveMsg);
        chat.msgs.add(Msg(
          'You stopped this response. No further response was generated.',
          false,
          isNotice: true,
        ));
        _bot = null;
        _loading = false;
        _activity = '';
      });
      _stopRequested = false;
      await ChatStore.save(chat);
      return true;
    }

    if (r.fallback) {
      setState(() {
        chat.msgs.remove(liveMsg);
        _bot = null;
      });
      return false;
    }

    if (r.isError) {
      setState(() {
        chat.msgs.remove(liveMsg);
        chat.msgs.add(Msg(r.text.trim().isEmpty ? 'Gmail could not finish this.' : r.text, false, isError: true));
        _bot = null;
        _loading = false;
        _activity = '';
      });
      _scrollDown();
      await ChatStore.save(chat);
      return true;
    }

    live['status'] = r.pending != null ? 'waiting' : 'done';
    LiveBus.instance.ping();

    setState(() {
      liveMsg.text = r.text.trim().isEmpty ? 'Done.' : r.text;
      liveMsg.info = 'Gmail';
      _bot = null;
      _loading = false;
      _activity = '';
    });

    _scrollDown();
    chat.updated = DateTime.now().millisecondsSinceEpoch;
    await ChatStore.save(chat);

    if (r.pending != null && mounted) {
      await _confirmGmail(chat, r.pending!, live);
    }
    return true;
  }

  // Sending and permanent deleting always need the user's own OK.
  Future<void> _confirmGmail(Chat chat, Map<String, dynamic> a, [Map<String, dynamic>? live]) async {
    void liveStep(String t, {String? status}) {
      if (live == null) return;
      (live['steps'] as List).add(t);
      if (status != null) live['status'] = status;
      LiveBus.instance.ping();
      if (mounted) setState(() {});
    }

    final isDelete = a['type'] == 'delete';
    final fg = fgOf(context);
    final dark = isDark(context);

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Zt.surface(dark),
        title: Text(
          isDelete ? 'Delete forever?' : 'Send this email?',
          style: TextStyle(color: fg, fontWeight: FontWeight.w800),
        ),
        content: SingleChildScrollView(
          child: isDelete
              ? Text(
                  '${(a['ids'] as List?)?.length ?? 0} message(s) will be deleted permanently. This cannot be undone.',
                  style: TextStyle(color: fg),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('To: ${a['to'] ?? ''}', style: TextStyle(color: fg, fontWeight: FontWeight.w700)),
                    if ((a['cc'] ?? '').toString().isNotEmpty)
                      Text('Cc: ${a['cc']}', style: TextStyle(color: fg)),
                    const SizedBox(height: 4),
                    Text('Subject: ${a['subject'] ?? ''}', style: TextStyle(color: fg, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 10),
                    Text((a['body'] ?? '').toString(), style: TextStyle(color: fg, height: 1.3)),
                  ],
                ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: isDelete ? FilledButton.styleFrom(backgroundColor: const Color(0xFFE5484D)) : null,
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(isDelete ? 'Delete forever' : 'Send'),
          ),
        ],
      ),
    );

    if (!mounted) return;

    if (ok != true) {
      liveStep('Cancelled by you', status: 'done');
      setState(() => chat.msgs.add(Msg(
            isDelete ? 'Cancelled. Nothing was deleted.' : 'Cancelled. The email was not sent.',
            false,
            isNotice: true,
          )));
      await ChatStore.save(chat);
      return;
    }

    setState(() {
      _loading = true;
      _activity = isDelete ? 'Deleting...' : 'Sending email...';
    });
    liveStep(isDelete ? 'You confirmed. Deleting...' : 'You confirmed. Sending the email...', status: 'running');

    final err = await GmailService.execute(a);
    if (!mounted) return;

    liveStep(
      err == null ? (isDelete ? 'Deleted permanently' : 'Email sent to ${a['to']}') : 'Failed: $err',
      status: err == null ? 'done' : 'error',
    );

    setState(() {
      _loading = false;
      _activity = '';
      chat.msgs.add(err == null
          ? Msg(
              isDelete ? 'Deleted permanently.' : 'Email sent to ${a['to']} \u2705',
              false,
              info: 'Gmail',
            )
          : Msg(err, false, isError: true));
    });

    _scrollDown();
    chat.updated = DateTime.now().millisecondsSinceEpoch;
    await ChatStore.save(chat);
  }

  // ---------- image / file generation ----------

  double _aspectFor(String t) {
    final l = t.toLowerCase();
    if (RegExp(r'wide|landscape|banner|16:9|wallpaper for (pc|laptop|desktop)').hasMatch(l)) return 16 / 9;
    if (RegExp(r'portrait|9:16|phone wallpaper|story|poster|tall').hasMatch(l)) return 9 / 16;
    return 1;
  }

  String _aspectName(double a) => a > 1.2 ? 'wide' : a < 0.8 ? 'tall' : 'square';

  String _routeContext(Chat chat) {
    final recent = chat.msgs.where((m) => !m.isError && !m.isNotice && m.text.trim().isNotEmpty).toList();
    final tail = recent.length > 5 ? recent.sublist(recent.length - 5) : recent;
    return tail
        .map((m) => '${m.mine ? 'User' : 'Zara'}: ${m.text.length > 400 ? m.text.substring(0, 400) : m.text}')
        .join('\n');
  }

  // The most recent image Zara generated in this chat that is still on the phone.
  String? _lastGenImagePath() {
    for (var i = _chat.msgs.length - 1; i >= 0; i--) {
      for (final g in _chat.msgs[i].gen) {
        if (g['k'] == 'img' && g['path'] != null) {
          final p = g['path'].toString();
          if (File(p).existsSync()) return p;
        }
      }
    }
    return null;
  }

  Future<void> _runGeneration(
    Chat chat,
    String text,
    GenKind kind, {
    String aspect = '',
    Uint8List? source,
    String? sourcePath,
    double strength = 0.55,
    Map<String, dynamic>? overlay,
  }) async {
    final isImage = kind == GenKind.image;

    setState(() {
      _genKind = isImage ? 'image' : 'file';
      _genStatus = isImage ? 'Preparing Image' : 'Preparing Content';
      _genDetail = '';
      _genAspect = !isImage ? 1 : aspect == 'wide' ? 16 / 9 : aspect == 'tall' ? 9 / 16 : aspect == 'square' ? 1 : _aspectFor(text);
      _fileJobs = [];
      _activity = _genStatus;
    });

    _scrollDown();

    final client = _http;
    Msg? out;

    try {
      out = isImage
          ? await _genImage(client, text, source: source, sourcePath: sourcePath, strength: strength, overlay: overlay)
          : await _genFiles(chat, client, text);
    } catch (_) {
      if (!_stopRequested) {
        out = Msg(
          'Zara could not finish this request. Check the connection and try again.',
          false,
          isError: true,
          gen: [
            {
              'k': 'retry',
              'kind': isImage ? 'image' : 'file',
              'req': text,
              if (sourcePath != null) 'src': sourcePath,
              'strength': strength,
              'aspect': _aspectName(_genAspect),
              if (overlay != null) 'overlay': overlay,
            }
          ],
        );
      }
    }

    if (!mounted) return;

    final stopped = _stopRequested;
    final Msg? made = out;

    setState(() {
      if (stopped) {
        chat.msgs.add(Msg(
          'You stopped this request. Nothing was generated.',
          false,
          isNotice: true,
        ));
      } else if (made != null) {
        chat.msgs.add(made);
      }
      _genKind = '';
      _genStatus = '';
      _genDetail = '';
      _fileJobs = [];
      _loading = false;
      _activity = '';
    });

    _scrollDown();

    chat.updated = DateTime.now().millisecondsSinceEpoch;
    await ChatStore.save(chat);

    _stopRequested = false;
  }

  Msg _genError(String text, String kind, String req, {String? src, double strength = 0.55, Map<String, dynamic>? overlay}) => Msg(
        text,
        false,
        isError: true,
        gen: [
          {
            'k': 'retry',
            'kind': kind,
            'req': req,
            if (src != null) 'src': src,
            'strength': strength,
            'aspect': _aspectName(_genAspect),
            if (overlay != null) 'overlay': overlay,
          }
        ],
      );

  Future<Msg> _genImage(
    http.Client client,
    String text, {
    Uint8List? source,
    String? sourcePath,
    double strength = 0.55,
    Map<String, dynamic>? overlay,
  }) async {
    final aspect = _aspectName(_genAspect);

    final body = <String, dynamic>{
      'prompt': text,
      'aspect': aspect,
      if (source != null) 'image_b64': base64Encode(source),
      if (source != null) 'strength': strength,
      if (overlay != null) 'no_text': true,
    };

    await for (final ev in GenService.stream(client, '/generate/image', body)) {
      if (_stopRequested) break;
      if (!mounted) break;

      final e = ev['e'];

      if (e == 'status') {
        final st = ev['s'];
        setState(() {
          if (st == 'preparing') {
            _genStatus = 'Preparing Image';
            _genDetail = '';
          } else if (st == 'queued') {
            _genStatus = 'Image Generating';
            _genDetail = ev['pos'] is int ? 'Waiting in queue: position ${ev['pos']}' : 'Waiting in queue';
          } else if (st == 'generating') {
            _genStatus = 'Image Generating';
            _genDetail = '';
          } else if (st == 'finalizing') {
            _genStatus = 'Finalizing Image';
            _genDetail = '';
          }
          _activity = _genStatus;
        });
      } else if (e == 'image') {
        var bytes = base64Decode((ev['b64'] ?? '').toString());
        var mime = (ev['mime'] ?? 'image/png').toString();

        // Bengali / Hindi poster text is written here with the phone's own fonts.
        if (overlay != null) {
          if (mounted) {
            setState(() {
              _genStatus = 'Finalizing Image';
              _activity = _genStatus;
            });
          }
          final done = await PosterComposer.compose(bytes, overlay);
          if (done != null) {
            bytes = done;
            mime = 'image/png';
          }
        }

        final path = await GenIO.saveImage(bytes, mime);
        return Msg(
          'Image Ready',
          false,
          info: (ev['model'] ?? '').toString().isEmpty ? null : 'Made with ${ev['model']}',
          gen: [
            {'k': 'img', 'path': path, 'prompt': (ev['prompt'] ?? '').toString()}
          ],
        );
      } else if (e == 'error') {
        final code = (ev['code'] ?? 'failed').toString();
        final msg = (ev['msg'] ?? 'Image generation failed.').toString();
        return code == 'blocked' ? Msg(msg, false, isError: true) : _genError(msg, 'image', text, src: sourcePath, strength: strength, overlay: overlay);
      }
    }

    return _genError('The image could not be generated. Please try again.', 'image', text, src: sourcePath, strength: strength, overlay: overlay);
  }

  Future<Msg> _genFiles(Chat chat, http.Client client, String text) async {
    // A little earlier conversation helps with requests like "put that in a PDF".
    final recent = chat.msgs.where((m) => !m.isError && !m.isNotice && m.text.trim().isNotEmpty).toList();
    final tail = recent.length > 5 ? recent.sublist(recent.length - 5) : recent;
    final ctx = tail
        .map((m) => '${m.mine ? 'User' : 'Zara'}: ${m.text.length > 700 ? m.text.substring(0, 700) : m.text}')
        .join('\n');

    Map<String, dynamic>? plan;

    await for (final ev in GenService.stream(client, '/generate/file', {'request': text, 'context': ctx})) {
      if (_stopRequested || !mounted) break;

      final e = ev['e'];

      if (e == 'status') {
        setState(() {
          _genStatus = ev['s'] == 'generating' ? 'Generating File' : 'Preparing Content';
          _activity = _genStatus;
        });
      } else if (e == 'plan') {
        plan = ev['plan'] is Map ? Map<String, dynamic>.from(ev['plan'] as Map) : null;
      } else if (e == 'error') {
        final code = (ev['code'] ?? 'failed').toString();
        final msg = (ev['msg'] ?? 'File generation failed.').toString();
        return code == 'auth' ? Msg(msg, false, isError: true) : _genError(msg, 'file', text);
      }
    }

    if (_stopRequested) return Msg('', false);

    if (plan == null) {
      return _genError('Zara could not prepare the file content. Please try again.', 'file', text);
    }

    final lang = (plan['language'] ?? 'en').toString();
    final specs = <Map<String, dynamic>>[];

    for (final f in (plan['files'] is List ? plan['files'] as List : const [])) {
      final spec = normalizeSpec(f, lang);
      if (spec != null) specs.add(spec);
    }

    if (specs.isEmpty) {
      return _genError('The file content came back empty. Please try again.', 'file', text);
    }

    // Build each file once here so a problem shows up now (and is reported) instead of at download time.
    if (mounted) {
      setState(() {
        _fileJobs = specs.map<Map<String, String>>((s) => {'name': s['name'].toString(), 'status': 'Generating File'}).toList();
      });
    }

    final failed = <String>[];

    for (var i = 0; i < specs.length; i++) {
      if (_stopRequested || !mounted) break;
      try {
        await GenEngine.build(specs[i]);
        if (mounted) {
          setState(() {
            _fileJobs[i]['status'] = 'File Ready';
            _genStatus = 'Finalizing File';
            _activity = _genStatus;
          });
        }
      } catch (_) {
        failed.add(specs[i]['name'].toString());
      }
    }

    if (_stopRequested) return Msg('', false);

    final ok = specs.where((s) => !failed.contains(s['name'].toString())).toList();

    if (ok.isEmpty) {
      return _genError('The file could not be created on this phone. Please try again.', 'file', text);
    }

    var summary = (plan['summary'] ?? '').toString().trim();
    if (summary.isEmpty) summary = ok.length == 1 ? 'Your file is ready.' : 'Your ${ok.length} files are ready.';
    if (failed.isNotEmpty) summary = '$summary\n\nCould not create: ${failed.join(', ')}.';

    return Msg(
      summary,
      false,
      gen: ok.map<Map<String, dynamic>>((s) => {'k': 'file', 'spec': s}).toList(),
    );
  }

  Future<void> _retryGeneration(Msg m, String kind, String req, {Map<String, dynamic>? extra}) async {
    if (_loading || _preparing) return;

    Uint8List? source;
    final src = extra?['src']?.toString();
    if (src != null && src.isNotEmpty) {
      source = await GenIO.prepareEditImage(src);
      if (!mounted) return;
    }

    final chat = _chat;

    setState(() {
      chat.msgs.remove(m);
      _loading = true;
      _bot = null;
    });

    _stopRequested = false;

    await _runGeneration(
      chat,
      req,
      kind == 'image' ? GenKind.image : GenKind.file,
      aspect: (extra?['aspect'] ?? '').toString(),
      source: source,
      sourcePath: source == null ? null : src,
      overlay: extra?['overlay'] is Map ? Map<String, dynamic>.from(extra!['overlay'] as Map) : null,
      strength: (extra?['strength'] is num) ? (extra!['strength'] as num).toDouble() : 0.55,
    );
  }

  void _openImage(String path) {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => ImageViewerScreen(path: path)));
  }

  void _openFile(Msg m, int index) {
    final entry = m.gen[index];
    final spec = Map<String, dynamic>.from(entry['spec'] as Map);

    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => FilePreviewScreen(
        spec: spec,
        onSave: (updated) {
          m.gen[index] = {'k': 'file', 'spec': updated};
          ChatStore.save(_chat);
          if (mounted) setState(() {});
        },
        onSaveAsNew: (created) {
          m.gen.insert(index + 1, {'k': 'file', 'spec': created});
          ChatStore.save(_chat);
          if (mounted) setState(() {});
        },
      ),
    ));
  }

  Widget _genParts(Msg m, Color fg) {
    final w = MediaQuery.of(context).size.width * 0.86;
    final parts = <Widget>[];

    for (var i = 0; i < m.gen.length; i++) {
      final g = m.gen[i];

      if (g['k'] == 'img') {
        parts.add(SizedBox(
          width: w,
          child: GenImageCard(path: (g['path'] ?? '').toString(), onTap: () => _openImage((g['path'] ?? '').toString())),
        ));
      } else if (g['k'] == 'file' && g['spec'] is Map) {
        final idx = i;
        parts.add(SizedBox(
          width: w,
          child: GenFileCard(
            key: ValueKey('${m.ts}_${(g['spec'] as Map)['name']}_$idx'),
            spec: Map<String, dynamic>.from(g['spec'] as Map),
            onOpen: () => _openFile(m, idx),
          ),
        ));
      } else if (g['k'] == 'retry') {
        parts.add(OutlinedButton.icon(
          onPressed: (_loading || _preparing) ? null : () => _retryGeneration(m, (g['kind'] ?? 'file').toString(), (g['req'] ?? '').toString(), extra: g),
          icon: const Icon(Icons.refresh_rounded, size: 18),
          label: const Text('Retry'),
        ));
      }

      parts.add(const SizedBox(height: 8));
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: parts);
  }

  // A short title based on the first user message.
  // This does not call an AI summarization service.
  String _makeChatTitle(String text) {
    final clean = text.replaceAll(RegExp(r'\s+'), ' ').trim();

    if (clean.length <= 40) return clean;

    final cut = clean.substring(0, 40);
    final lastSpace = cut.lastIndexOf(' ');

    if (lastSpace > 18) {
      return '${cut.substring(0, lastSpace)}...';
    }

    return '$cut...';
  }

  // ---------- backend ----------

  Future<Reply> _askBackend(
    Chat chat,
    void Function(String) onText,
  ) async {
    if (backendUrl.startsWith('PASTE')) {
      return Reply(
        'The backend is not connected yet. Add its address in lib/config.dart.',
        true,
      );
    }

    final sw = Stopwatch()..start();
    final now = DateTime.now();

    final ok = chat.msgs.where((m) => !m.isError).toList();
    final recent = ok.length > 20 ? ok.sublist(ok.length - 20) : ok;

    // Content of the files sent in the last two messages that had attachments,
    // so follow-up questions about them work.
    final ctxMap = <Msg, List<Map<String, dynamic>>>{};
    String? bearer;

    final withFiles = <Msg>[];
    for (var i = recent.length - 1; i >= 0 && withFiles.length < 2; i--) {
      if (recent[i].mine && recent[i].attachments.isNotEmpty) withFiles.add(recent[i]);
    }

    // every backend call needs the signed-in user's login
    try {
      bearer = await AttachmentPipeline.accessToken();
    } catch (_) {}

    if (withFiles.isNotEmpty) {
      try {
        bearer = await AttachmentPipeline.accessToken();

        for (final m in withFiles) {
          ctxMap[m] = await AttachmentPipeline.contextsFor(m.attachments, client: _upClient);
        }
      } catch (e) {
        return Reply(AttachmentPipeline.friendly(e), true);
      }

      if (_stopRequested) return Reply('', false);
    }

    final hasAtt = ctxMap.isNotEmpty;

    String textFor(Msg m) {
      if (m.text.trim().isNotEmpty) return m.text;
      if (m.attachments.isEmpty) return m.text;
      if (ctxMap.containsKey(m)) return 'Please analyze the attached file(s).';
      return '[The user attached: ${m.attachments.map((a) => a.name).join(', ')}]';
    }

    // Saved preferences of the signed-in user, so Zara can talk in the way they like.
    final saved = await ProfileService.promptMap();
    final memories = await MemoryService.all();
    final profile = <String, dynamic>{...?saved, if (memories.isNotEmpty) 'memories': memories};

    final body = jsonEncode({
      if (profile.isNotEmpty) 'profile': profile,
      'messages': [
        for (final m in recent)
          {
            'role': m.mine ? 'user' : 'assistant',
            'text': textFor(m),
            if (ctxMap.containsKey(m)) 'attachments': ctxMap[m],
          }
      ],
      // Short earlier messages of this chat, so the backend can keep remembering an owner
      // verification even after it has scrolled out of the recent-message window.
      'ownerProbe': [
        for (final m in ok.reversed.where((m) => m.mine && m.text.length <= 300).take(150)) m.text,
      ],
      'now': now.toIso8601String(),
      'tz': now.timeZoneName,
    });

    final firstWait = Duration(seconds: hasAtt ? 90 : 30);

    var lastError = '';

    for (var attempt = 0; attempt < 2; attempt++) {
      if (_stopRequested) {
        return Reply('', false);
      }

      var full = '';
      int? firstMs;
      var model = 'ai';
      var web = false;
      var verify = false;

      String info() {
        final first =
            ((firstMs ?? sw.elapsedMilliseconds) / 1000).toStringAsFixed(1);
        final total = (sw.elapsedMilliseconds / 1000).toStringAsFixed(1);

        return '$model${web ? ' · web' : ''} · first ${first}s · total ${total}s'
            '${attempt > 0 ? ' · try 2' : ''}';
      }

      final requestClient = _http;

      try {
        final req = http.Request(
          'POST',
          Uri.parse('$backendUrl/chat'),
        );

        req.headers['Content-Type'] = 'application/json';
        if (bearer != null) req.headers['Authorization'] = 'Bearer $bearer';
        req.body = body;

        final res = await requestClient.send(req).timeout(firstWait);

        if (_stopRequested) {
          return Reply(full.trim(), false, full.isNotEmpty ? info() : null);
        }

        if (res.statusCode != 200) {
          final raw = await res.stream.bytesToString();

          var msg = raw;

          try {
            msg = jsonDecode(raw)['error'] ?? raw;
          } catch (_) {}

          if (res.statusCode == 401) {
            if (hasAtt && msg.toLowerCase().contains('login')) {
              return Reply(msg, true);
            }

            return Reply(
              'Your login could not be verified. Please sign out and sign in again with Google.',
              true,
            );
          }

          lastError = 'Error ${res.statusCode}: $msg';

          // Retry once, but only if the failure came fast (otherwise you would wait twice).
          if ((res.statusCode == 502 || res.statusCode == 503) &&
              attempt == 0 &&
              sw.elapsedMilliseconds < 12000) {
            await Future.delayed(const Duration(milliseconds: 500));
            continue;
          }

          return Reply(lastError, true);
        }

        model = res.headers['x-model'] ?? 'ai';
        web = (res.headers['x-search'] ?? 'none') != 'none';
        verify = res.headers['x-verify'] == '1';

        if (web && mounted && !_stopRequested && _chatStage < 1) {
          setState(() {
            _chatStage = 1;
            _activity = 'Analyzing Sources...';
          });
        }

        await for (final chunk in res.stream
            .transform(utf8.decoder)
            .timeout(Duration(seconds: hasAtt ? 60 : 30))) {
          if (_stopRequested) break;
          if (chunk.isEmpty) continue;

          firstMs ??= sw.elapsedMilliseconds;
          full += chunk;

          onText(full);
        }

        if (_stopRequested) {
          return Reply(
            full.trim(),
            false,
            full.trim().isNotEmpty ? info() : null,
          );
        }

        if (full.trim().isNotEmpty) {
          return Reply(full.trim(), false, info(), verify);
        }

        lastError = 'The AI did not return an answer. Please try again.';
      } catch (e) {
        if (_stopRequested) {
          return Reply(
            full.trim(),
            false,
            full.trim().isNotEmpty ? info() : null,
          );
        }

        // A stuck connection: drop it and open a fresh one.
        _http.close();
        _http = http.Client();

        if (full.trim().isNotEmpty) {
          return Reply(full.trim(), false, info(), verify);
        }

        lastError = e is TimeoutException
            ? 'The backend is taking too long. Please try again.'
            : 'Network error. Check your internet and try again.';
      }
    }

    return Reply(lastError, true);
  }

  // ---------- header ----------

  Widget _header(bool dark) => SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 10, 4),
          child: Row(
            children: [
              GlassIconButton(
                icon: Icons.menu_rounded,
                tip: 'Chat history',
                onTap: () => _scaffoldKey.currentState?.openDrawer(),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  'Zara',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.2,
                    color: fgOf(context),
                  ),
                ),
              ),
              GlassIconButton(
                icon: Icons.account_circle_outlined,
                tip: 'Account',
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const AccountScreen()),
                ),
              ),
              const SizedBox(width: 6),
              ThemePill(dark: dark, onTap: _toggleTheme),
            ],
          ),
        ),
      );

  // ---------- message item ----------

  Widget _item(Msg m) {
    final fg = fgOf(context);

    final showActions =
        !m.mine && !m.isError && !m.isNotice && !identical(m, _bot) && m.gen.isEmpty;

    final playing = identical(_speaking, m);

    final tint = m.isError
        ? const Color(0xFFE5484D)
        : m.isNotice
            ? const Color(0xFF8B93A7)
            : null;
    final plainReply = !m.mine && tint == null;

    return Column(
      crossAxisAlignment:
          m.mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        Align(
          alignment: m.mine ? Alignment.centerRight : Alignment.centerLeft,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.of(context).size.width * 0.86,
            ),
            child: GlassBox(
              tint: tint,
              highlight: m.mine,
              plain: plainReply,
              radius: 18,
              padding: plainReply
                  ? const EdgeInsets.symmetric(horizontal: 2, vertical: 6)
                  : const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: m.mine
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (m.attachments.isNotEmpty)
                          MsgAttachments(items: m.attachments, fg: fg),
                        if (m.attachments.isNotEmpty && m.text.isNotEmpty)
                          const SizedBox(height: 8),
                        if (m.text.isNotEmpty)
                          LinkText(
                            text: m.text,
                            style: TextStyle(
                              color: fg,
                              fontSize: 15.5,
                              height: 1.35,
                            ),
                          ),
                      ],
                    )
                  : (m.live != null
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            LiveCard(live: m.live!),
                            if (m.text.trim().isNotEmpty) MessageBody(text: m.text, fg: fg),
                          ],
                        )
                      : MessageBody(
                          text: m.text,
                          fg: fg,
                        )),
            ),
          ),
        ),

        if (m.gen.isNotEmpty && !m.mine)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Align(alignment: Alignment.centerLeft, child: _genParts(m, fg)),
          ),

        // Reliability note: only under replies that really need it (see reliability.dart).
        if (m.check && !m.mine && !m.isError && !m.isNotice && !identical(m, _bot))
          Padding(
            padding: const EdgeInsets.only(left: 5, top: 5, bottom: 2),
            child: Text(
              'AI can make mistakes. Please verify important information.',
              style: TextStyle(
                fontSize: 10.5,
                color: fg.withAlpha(195),
              ),
            ),
          ),

        if (showActions)
          Padding(
            padding: const EdgeInsets.only(top: 5, left: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                GlassIconButton(
                  icon: Icons.copy_rounded,
                  size: 30,
                  tip: 'Copy',
                  onTap: () => _copy(m),
                ),
                const SizedBox(width: 6),
                GlassIconButton(
                  icon: m.isPinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
                  size: 30,
                  tip: m.isPinned ? 'Unpin message' : 'Pin message',
                  onTap: () => _togglePin(m),
                ),
                const SizedBox(width: 8),
                GlassIconButton(
                  icon: playing
                      ? Icons.stop_rounded
                      : Icons.volume_up_rounded,
                  size: 30,
                  tip: playing ? 'Stop' : 'Listen',
                  onTap: () => _togglePlay(m),
                ),
                if (m.info != null)
                  Flexible(
                    child: Padding(
                      padding: const EdgeInsets.only(left: 10),
                      child: Text(
                        m.info!,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: fg.withAlpha(190),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),

        const SizedBox(height: 8),
      ],
    );
  }

  // ---------- empty screen ----------

  String _greeting() {
    final h = DateTime.now().hour;
    if (h >= 5 && h < 12) return 'Good morning';
    if (h == 12) return 'Good noon';
    if (h >= 13 && h < 17) return 'Good afternoon';
    if (h >= 17 && h < 21) return 'Good evening';
    return 'Good night';
  }

  Widget _emptyState() {
    final fg = fgOf(context);
    final name = _nick.trim();
    final hello = name.isEmpty ? _greeting() : '${_greeting()}, $name';

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ZaraMascot(size: 88),
            const SizedBox(height: 22),
            Text(
              hello,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 27,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.3,
                height: 1.15,
                color: fg,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              "I'm Zara",
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w400,
                color: fg.withAlpha(235),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'How can I help you?',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w400,
                fontStyle: FontStyle.italic,
                color: fg.withAlpha(175),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------- input bar ----------
  // Layout:  +  [ text pill ........ mic ]  (send)

  Widget _inputBar() {
    final fg = fgOf(context);
    final narrow = MediaQuery.of(context).size.width < 360;
    final btn = narrow ? 40.0 : 44.0;
    final gap = narrow ? 5.0 : 8.0;
    final busy = _loading || _preparing;

    return SafeArea(
      top: false,
      bottom: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(narrow ? 8 : 10, 2, narrow ? 8 : 10, 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Previews of the chosen files, above the text box.
            AttachTray(
              items: _pending,
              onRemove: _removeAttachment,
              onRetry: _startUpload,
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                // 1) Plus: outside the pill, far left, quiet.
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Pop(
                    onTap: busy ? null : _openAttachMenu,
                    child: Tooltip(
                      message: 'Attach',
                      child: Container(
                        width: btn,
                        height: btn,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: fg.withAlpha(14),
                        ),
                        child: Icon(
                          Icons.add_rounded,
                          size: 26,
                          color: fg.withAlpha(busy ? 80 : 190),
                        ),
                      ),
                    ),
                  ),
                ),
                SizedBox(width: gap),

                // 2) Glass pill with the microphone INSIDE on the right.
                Expanded(
                  child: Glass(
                    radius: 24,
                    padding: const EdgeInsets.only(left: 16, right: 2),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // live wave while you speak (flat and calm when you are quiet)
                              if (_listening)
                                Padding(
                                  padding: EdgeInsets.only(top: 10, bottom: _ctrl.text.isEmpty ? 10 : 0, right: 6),
                                  child: LiveWave(
                                    levels: _voice.wave,
                                    color: const Color(0xFF6C8CFF),
                                    height: _ctrl.text.isEmpty ? 28 : 22,
                                  ),
                                ),
                              if (!(_listening && _ctrl.text.isEmpty))
                                TextField(
                                  controller: _ctrl,
                                  readOnly: _listening,
                                  minLines: 1,
                                  maxLines: 4,
                                  keyboardType: TextInputType.multiline,
                                  textInputAction: TextInputAction.newline,
                                  style: TextStyle(
                                    color: fg,
                                    fontSize: 16,
                                  ),
                                  cursorColor: fg,
                                  decoration: InputDecoration(
                                    hintText: _micWaiting
                                        ? 'Writing what you said...'
                                        : _pending.isNotEmpty
                                            ? 'Add a message (optional)...'
                                            : 'Type a message...',
                                    hintStyle: TextStyle(
                                      color: fg.withAlpha(190),
                                    ),
                                    border: InputBorder.none,
                                    isDense: true,
                                    contentPadding: EdgeInsets.symmetric(
                                      horizontal: 0,
                                      vertical: _listening ? 8 : 14,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        Pop(
                          onTap: _toggleMic,
                          child: Tooltip(
                            message: _listening ? 'Stop recording' : 'Speak',
                            child: Padding(
                              padding: const EdgeInsets.all(10),
                              child: _micWaiting
                                  ? SizedBox(
                                      width: 22,
                                      height: 22,
                                      child: Padding(
                                        padding: const EdgeInsets.all(2),
                                        child: CircularProgressIndicator(strokeWidth: 2, color: fg.withAlpha(220)),
                                      ),
                                    )
                                  : Icon(
                                      _listening ? Icons.stop_rounded : Icons.mic_rounded,
                                      size: 22,
                                      color: _listening ? const Color(0xFFFF5252) : fg.withAlpha(220),
                                    ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                SizedBox(width: gap),

                // 3) Send: outside the pill, far right, clearly blue.
                //    It becomes Stop while Zara is working.
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Pop(
                    onTap: _loading
                        ? _stopGeneration
                        : _preparing
                            ? _cancelPreparation
                            : _send,
                    child: Container(
                      width: btn,
                      height: btn,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: fg,
                      ),
                      child: Icon(
                        busy ? Icons.stop_rounded : Icons.arrow_upward_rounded,
                        color: Zt.bg(isDark(context)),
                        size: 24,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ---------- drawer ----------

  // ---------- chat history grouped by day (newest day first, newest chat first) ----------

  static const _monthNames = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  String _clock12(DateTime d) {
    final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
    return '$h:${d.minute.toString().padLeft(2, '0')} ${d.hour >= 12 ? 'PM' : 'AM'}';
  }

  String _dayTitle(DateTime d) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final that = DateTime(d.year, d.month, d.day);
    final diff = today.difference(that).inDays;
    final date = '${d.day} ${_monthNames[d.month - 1]} ${d.year}';
    if (diff == 0) return 'Today  ·  $date';
    if (diff == 1) return 'Yesterday  ·  $date';
    return date;
  }

  bool _searching = false;
  String _chatQuery = '';

  // one flat line in the drawer: chat bubble, title, optional small second line
  Widget _drawerRow(Color fg, String title, {String? sub, bool selected = false, required VoidCallback onTap, VoidCallback? onLongPress}) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
      child: Material(
        color: selected ? fg.withAlpha(22) : Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          onLongPress: onLongPress,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            child: Row(
              children: [
                Icon(Icons.chat_bubble_outline_rounded, size: 20, color: fg),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, color: fg)),
                      if (sub != null) Text(sub, style: TextStyle(fontSize: 12, color: fg.withAlpha(190))),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _drawerHeading(Color fg, String text, {bool small = false}) => Padding(
        padding: EdgeInsets.fromLTRB(20, small ? 10 : 22, 20, 6),
        child: Text(text,
            style: TextStyle(
                fontSize: small ? 12.5 : 16,
                fontWeight: small ? FontWeight.w600 : FontWeight.w800,
                color: small ? fg.withAlpha(190) : fg)),
      );

  List<Widget> _chatRows(Color fg, String query) {
    final list = List<Chat>.from(_chats)..sort((a, b) => b.updated.compareTo(a.updated));
    final out = <Widget>[];
    var lastKey = '';

    for (final c in list) {
      if (query.isNotEmpty && !c.title.toLowerCase().contains(query) && !c.msgs.any((m) => m.text.toLowerCase().contains(query))) {
        continue;
      }
      final d = DateTime.fromMillisecondsSinceEpoch(c.updated);
      final key = '${d.year}-${d.month}-${d.day}';
      if (key != lastKey) {
        lastKey = key;
        out.add(_drawerHeading(fg, _dayTitle(d), small: true));
      }
      out.add(_drawerRow(fg, c.title, selected: c.id == _chat.id, onTap: () => _openChat(c), onLongPress: () => _deleteChat(c)));
    }
    if (out.isEmpty) {
      out.add(Padding(
        padding: const EdgeInsets.all(20),
        child: Text(query.isEmpty ? 'No chats yet' : 'Nothing found', style: TextStyle(color: fg.withAlpha(200))),
      ));
    }
    return out;
  }

  Widget _drawerCircle(Color fg, IconData icon, String tip, VoidCallback onTap, {double size = 48, Color? fill}) => Tooltip(
        message: tip,
        child: Material(
          color: fill ?? fg.withAlpha(20),
          shape: CircleBorder(side: BorderSide(color: fg.withAlpha(60))),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(width: size, height: size, child: Icon(icon, color: fg, size: size * 0.5)),
          ),
        ),
      );

  Widget _drawer() {
    final fg = fgOf(context);
    final back = Zt.surface(isDark(context));
    final query = _searching ? _chatQuery.trim().toLowerCase() : '';

    final pinned = <Widget>[];
    for (final chat in _chats) {
      for (final message in chat.msgs.where((m) => m.isPinned)) {
        if (query.isNotEmpty && !message.text.toLowerCase().contains(query)) continue;
        String? when;
        if (message.ts > 0) {
          final t = DateTime.fromMillisecondsSinceEpoch(message.ts);
          when = '${t.day} ${_monthNames[t.month - 1]} ${t.year}, ${_clock12(t)}';
        }
        pinned.add(_drawerRow(fg, message.text.replaceAll('\n', ' '), sub: when, onTap: () => _openChat(chat)));
      }
    }

    return Drawer(
      width: math.min(MediaQuery.of(context).size.width * 0.82, 360),
      backgroundColor: back,
      elevation: 0,
      shape: const RoundedRectangleBorder(),
      child: SafeArea(
        child: Stack(
          children: [
            Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 10, 12, 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: _searching
                            ? TextField(
                                autofocus: true,
                                style: TextStyle(color: fg, fontSize: 17),
                                cursorColor: fg,
                                decoration: const InputDecoration(hintText: 'Search chats', border: InputBorder.none),
                                onChanged: (v) => setState(() => _chatQuery = v),
                              )
                            : Text('Zara', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: fg)),
                      ),
                      _drawerCircle(fg, _searching ? Icons.close_rounded : Icons.search_rounded, 'Search', () {
                        setState(() {
                          _searching = !_searching;
                          _chatQuery = '';
                        });
                      }),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.only(bottom: 96),
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: ListTile(
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                          horizontalTitleGap: 16,
                          leading: Icon(Icons.edit_square, color: fg, size: 22),
                          title: Text('New chat', style: TextStyle(fontSize: 16, color: fg)),
                          onTap: () {
                            if (_loading) {
                              _note('Stop the current response first.');
                              return;
                            }
                            Navigator.pop(context);
                            _newChat();
                          },
                        ),
                      ),
                      if (pinned.isNotEmpty) ...[_drawerHeading(fg, 'Pinned'), ...pinned],
                      _drawerHeading(fg, 'Chats'),
                      ..._chatRows(fg, query),
                    ],
                  ),
                ),
              ],
            ),
            // settings floats over the list, the list stays visible behind it
            Positioned(
              right: 16,
              bottom: 14,
              child: _drawerCircle(fg, Icons.settings_rounded, 'Settings', () {
                Navigator.pop(context);
                Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AgentSettingsScreen()));
              }, size: 56, fill: back.withAlpha(190)),
            ),
          ],
        ),
      ),
    );
  }

  // ---------- drag and drop from other apps (anywhere on the screen) ----------
  static const _dropCh = MethodChannel('zara/drop');
  bool _dragging = false;

  Future<void> _onDrop(MethodCall call) async {
    if (!mounted) return;
    if (call.method == 'over') {
      setState(() => _dragging = call.arguments == true);
      return;
    }
    if (call.method != 'drop') return;
    final data = call.arguments as Map;
    setState(() => _dragging = false);
    ZaraPlus.assist.value++; // show the chat tab
    if (_loading || _preparing) {
      _note('Wait until Zara finishes responding, then drop again.');
      return;
    }
    final files = [
      for (final f in (data['files'] as List).whereType<Map>())
        ZaraAttachment.create(name: f['name'].toString(), path: f['path'].toString(), size: (f['size'] as num).toInt())
    ];
    _addAttachments(files);
    final text = (data['text'] ?? '').toString();
    if (files.isEmpty && text.isNotEmpty) {
      _setText(_joinText(_ctrl.text, text));
    } else if (files.isEmpty) {
      _note('This item could not be added.');
    }
  }

  // ---------- main screen ----------

  @override
  Widget build(BuildContext context) {
    if (widget.panel) return _panel();
    final dark = isDark(context);
    final typing = _loading && _bot == null;
    final msgs = _chat.msgs;

    // keep the screen on while Zara works or a song plays
    try {
      WakelockPlus.toggle(enable: _loading || MusicController.instance.playing);
    } catch (_) {}

    return ListenableBuilder(
      listenable: MusicController.instance,
      builder: (context, _) => PopScope(
      canPop: !MusicController.instance.locked,
      child: Stack(
      children: [
    Scaffold(
      key: _scaffoldKey,
      backgroundColor: Colors.transparent,
      drawer: _drawer(),
      onDrawerChanged: (open) {
        ZaraPlus.drawerOpen.value = open;
        if (open) {
          _refreshChats();
        } else {
          _searching = false;
          _chatQuery = '';
        }
      },
      body: Column(
        children: [
          _header(dark),
          Expanded(
            child: msgs.isEmpty && !_loading
                ? _emptyState()
                : ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
                    itemCount: msgs.length + (typing ? 1 : 0),
                    itemBuilder: (_, i) {
                      if (i == msgs.length) {
                        return Align(
                          alignment: Alignment.centerLeft,
                          child: GlassBox(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 9,
                              ),
                              child: Column(
                                crossAxisAlignment:
                                    CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const TypingDots(),
                                  if (_genKind == 'image') ...[
                                    const SizedBox(height: 8),
                                    SizedBox(
                                      width: MediaQuery.of(context).size.width * 0.7,
                                      child: ImageGenPanel(
                                        status: _genStatus,
                                        detail: _genDetail,
                                        aspect: _genAspect,
                                      ),
                                    ),
                                  ],
                                  if (_genKind == 'file' && _fileJobs.isNotEmpty) ...[
                                    const SizedBox(height: 6),
                                    GenFileJobs(jobs: _fileJobs),
                                  ],
                                  if (_activity.isNotEmpty && (_genKind != 'image' || _activity == 'Stopping...')) ...[
                                    const SizedBox(height: 5),
                                    Text(
                                      _activity,
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: fgOf(context).withAlpha(210),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        );
                      }

                      return RepaintBoundary(child: _item(msgs[i]));
                    },
                  ),
          ),
          const MusicBar(),
          const LocalMusicBar(),
          _inputBar(),
        ],
      ),
    ),
    if (MusicController.instance.locked) const TouchLockOverlay(),
    if (_dragging)
      Positioned.fill(
        child: IgnorePointer(
          child: Container(
            margin: const EdgeInsets.all(10),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Zt.bg(dark).withAlpha(225),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: const Color(0xFF6C8CFF), width: 2),
            ),
            child: Text('Drop files here',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: fgOf(context), decoration: TextDecoration.none)),
          ),
        ),
      ),
      ],
      ),
      ),
    );
  }
}

// ======================================================
// SETTINGS
// ======================================================

class SettingsScreen extends StatefulWidget {
  // embedded = shown as the "Skills" tab (no back button)
  final bool embedded;
  const SettingsScreen({super.key, this.embedded = false});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> with WidgetsBindingObserver {
  String _status = '';
  bool _gmailBusy = false;
  bool _gmailReady = true; // false = the backend has no Google keys yet
  String _gmailNote = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadGmail();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back from the browser after connecting Gmail.
    if (state == AppLifecycleState.resumed) _loadGmail();
  }

  Future<void> _loadGmail() async {
    final j = await GmailService.refresh();
    await ExtraService.telegramStatus();
    if (!mounted) return;
    setState(() {
      if (j != null) _gmailReady = j['configured'] != false;
    });
  }

  Future<void> _connectGmail() async {
    setState(() {
      _gmailBusy = true;
      _gmailNote = '';
    });
    final (url, err) = await GmailService.authUrl();
    if (!mounted) return;
    if (url == null) {
      setState(() {
        _gmailBusy = false;
        _gmailNote = err;
      });
      return;
    }
    final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    if (!mounted) return;
    setState(() {
      _gmailBusy = false;
      _gmailNote = ok
          ? 'Finish signing in with Google in the browser, then come back to Zara.'
          : 'Could not open the browser.';
    });
  }

  Future<void> _disconnectGmail() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Disconnect Gmail?'),
        content: const Text('Zara will no longer be able to read or manage your email.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Disconnect')),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    setState(() => _gmailBusy = true);
    final ok = await GmailService.disconnect();
    if (!mounted) return;
    setState(() {
      _gmailBusy = false;
      _gmailNote = ok ? 'Gmail disconnected.' : 'Could not disconnect. Please try again.';
    });
  }

  bool _devBusy = false;
  String _devNote = '';

  Future<void> _toggleDevice(bool contacts) async {
    setState(() {
      _devBusy = true;
      _devNote = '';
    });

    final on = contacts ? DeviceService.contactsOn : DeviceService.galleryOn;
    String note;

    if (on) {
      if (contacts) {
        await DeviceService.disconnectContacts();
      } else {
        await DeviceService.disconnectGallery();
      }
      note = 'Disconnected. To remove the Android permission too, use phone Settings > Apps > Zara > Permissions.';
    } else {
      final ok = contacts ? await DeviceService.connectContacts() : await DeviceService.connectGallery();
      note = ok
          ? (contacts ? 'Contacts connected.' : 'Gallery connected.')
          : 'Permission was not given. Allow it in the popup (or in phone Settings > Apps > Zara > Permissions).';
    }

    if (!mounted) return;
    setState(() {
      _devBusy = false;
      _devNote = note;
    });
  }

  Widget _deviceRow(Color fg, IconData icon, String title, String hint, bool on, bool contacts) {
    return _connRow(
      fg,
      icon,
      title,
      on ? 'Connected' : hint,
      _devBusy
          ? _spinner()
          : on
              ? _offBtn(fg, 'Disconnect', () => _toggleDevice(contacts))
              : _onBtn('Connect', () => _toggleDevice(contacts)),
    );
  }

  // One plain row: icon, title, small text and a button / switch on the right.
  Widget _connRow(Color fg, IconData icon, String title, String sub, Widget trailing) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        children: [
          Icon(icon, color: fg.withAlpha(200), size: 22),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: TextStyle(fontSize: 15.5, color: fg)),
                if (sub.isNotEmpty)
                  Text(
                    sub,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: fg.withAlpha(200)),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          trailing,
        ],
      ),
    );
  }

  Widget _onBtn(String label, VoidCallback onTap) => TextButton(
        onPressed: onTap,
        style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
        child: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
      );

  Widget _offBtn(Color fg, String label, VoidCallback onTap) => OutlinedButton(
        onPressed: onTap,
        style: OutlinedButton.styleFrom(
          foregroundColor: fg,
          side: BorderSide(color: fg.withAlpha(90), width: 1.3),
          shape: const StadiumBorder(),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          visualDensity: VisualDensity.compact,
        ),
        child: Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
      );

  Widget _section(Color fg, String t) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 4),
        child: Text(t, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: fg.withAlpha(190))),
      );

  Widget _spinner() => const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2));

  // ----- the phone's own calendar
  Future<void> _pickPhoneCalendar() async {
    final list = await DeviceService.phoneCalendars();
    if (list.isEmpty || !mounted) return;
    if (list.length == 1) {
      await DeviceService.setPhoneCalendar(list.first['id']!, list.first['name']!);
      return;
    }
    final chosen = await showDialog<Map<String, String>>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Which calendar should Zara use?'),
        children: [
          for (final c in list)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, c),
              child: Text('${c['name']}${(c['account'] ?? '').isEmpty ? '' : '\n${c['account']}'}'),
            ),
        ],
      ),
    );
    final c = chosen ?? list.first;
    await DeviceService.setPhoneCalendar(c['id']!, c['name']!);
  }

  Future<void> _togglePcal() async {
    setState(() {
      _devBusy = true;
      _devNote = '';
    });
    String note;
    if (DeviceService.pcalOn) {
      await DeviceService.disconnectPhoneCalendar();
      note = 'Phone calendar disconnected.';
    } else {
      final ok = await DeviceService.connectPhoneCalendar();
      if (ok) {
        await _pickPhoneCalendar();
        note = 'Phone calendar connected${DeviceService.pcalName.isEmpty ? '' : ': ${DeviceService.pcalName}'}.';
      } else {
        note = 'Permission was not given. Allow Calendar in the popup (or in phone Settings > Apps > Zara > Permissions).';
      }
    }
    if (!mounted) return;
    setState(() {
      _devBusy = false;
      _devNote = note;
    });
  }

  Widget _pcalRow(Color fg) {
    final on = DeviceService.pcalOn;
    return _connRow(
      fg,
      Icons.event_available_outlined,
      'Phone calendar',
      on
          ? 'Connected${DeviceService.pcalName.isEmpty ? '' : ': ${DeviceService.pcalName}'}'
          : 'Add and read events in your phone\'s own calendar',
      _devBusy
          ? _spinner()
          : on
              ? _offBtn(fg, 'Disconnect', _togglePcal)
              : _onBtn('Connect', _togglePcal),
    );
  }

  // ----- Google Calendar / Tasks / Drive / YouTube (same login as Gmail)
  Widget _googleRow(Color fg, String f, IconData icon, String title, String hint) {
    final linked = GmailService.connected;
    final has = GmailService.google[f] == true;

    String sub;
    Widget trailing;
    if (!linked) {
      sub = 'Connect Gmail first (same Google login)';
      trailing = const SizedBox.shrink();
    } else if (!has) {
      sub = 'One-time reconnect needed to allow this';
      trailing = _gmailBusy
          ? _spinner()
          : _onBtn('Reconnect', _connectGmail);
    } else {
      final on = ExtraService.switchedOn(f);
      sub = on ? 'On' : hint;
      trailing = Switch(
        value: on,
        onChanged: (v) async {
          await ExtraService.setSwitch(f, v);
          if (mounted) setState(() {});
        },
      );
    }
    return _connRow(fg, icon, title, sub, trailing);
  }

  // ----- Telegram
  bool _tgBusy = false;

  Future<void> _toggleTelegram() async {
    setState(() {
      _tgBusy = true;
      _devNote = '';
    });
    String note;
    if (ExtraService.tgLinked) {
      final ok = await ExtraService.telegramDisconnect();
      await ExtraService.setSwitch('telegram', false);
      note = ok ? 'Telegram disconnected.' : 'Could not disconnect. Please try again.';
    } else {
      final (url, err) = await ExtraService.telegramLink();
      if (url == null) {
        note = err;
      } else {
        note = 'Telegram is opening. Press START in the chat with the Zara bot, then come back here.';
        try {
          await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
          await ExtraService.setSwitch('telegram', true);
        } catch (_) {
          note = 'Could not open Telegram. Is it installed?';
        }
      }
    }
    if (!mounted) return;
    setState(() {
      _tgBusy = false;
      _devNote = note;
    });
  }

  Widget _telegramRow(Color fg) {
    final linked = ExtraService.tgLinked;
    return _connRow(
      fg,
      Icons.send_rounded,
      'Telegram',
      !ExtraService.tgConfigured
          ? 'Not set up on the backend yet'
          : linked
              ? (ExtraService.tgName.isEmpty ? 'Connected' : 'Connected: ${ExtraService.tgName}')
              : 'Send yourself messages, read your bot\'s messages',
      !ExtraService.tgConfigured
          ? const SizedBox.shrink()
          : _tgBusy
              ? _spinner()
              : linked
                  ? _offBtn(fg, 'Disconnect', _toggleTelegram)
                  : _onBtn('Connect', _toggleTelegram),
    );
  }

  Widget _gmailRow(Color fg) {
    final on = GmailService.connected;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _connRow(
          fg,
          Icons.mail_outline_rounded,
          'Gmail',
          !_gmailReady
              ? 'Not set up on the backend yet'
              : on
                  ? (GmailService.email.isEmpty ? 'Connected' : 'Connected: ${GmailService.email}')
                  : 'Let Zara read and manage your email',
          _gmailBusy
              ? _spinner()
              : !_gmailReady
                  ? const SizedBox.shrink()
                  : on
                      ? _offBtn(fg, 'Disconnect', _disconnectGmail)
                      : _onBtn('Connect', _connectGmail),
        ),
        if (_gmailNote.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(left: 38, bottom: 6),
            child: Text(_gmailNote, style: TextStyle(fontSize: 12.5, color: fg.withAlpha(190))),
          ),
      ],
    );
  }

  Future<void> _test() async {
    if (backendUrl.startsWith('PASTE')) {
      setState(() {
        _status = 'The backend address is not set yet (lib/config.dart).';
      });
      return;
    }

    setState(() => _status = 'Testing connection and AI speed...');

    var result = '';

    try {
      final tok = await AttachmentPipeline.accessToken();
      final authH = <String, String>{if (tok.isNotEmpty) 'Authorization': 'Bearer $tok'};
      final r = await http
          .get(
            Uri.parse('$backendUrl/health'),
            headers: authH,
          )
          .timeout(const Duration(seconds: 12));

      if (r.statusCode == 401) {
        result = 'Connected, but your login could not be verified. Please sign in again.';
      } else if (r.statusCode == 200) {
        final j = jsonDecode(r.body);

        result = 'Connected\n'
            'Gemini key: ${j['gemini'] == true ? 'added' : 'missing'}\n'
            'Groq key: ${j['groq'] == true ? 'added' : 'not added'}\n'
            'Web search: ${j['search'] == 'tavily' ? 'ready' : 'basic only'}';

        try {
          final d = await http
              .get(
                Uri.parse('$backendUrl/diag'),
                headers: authH,
              )
              .timeout(const Duration(seconds: 20));

          if (d.statusCode == 200) {
            final k = jsonDecode(d.body);
            result += '\n\nAI speed test:\n'
                '${_speedLine('Gemini lite', k['gemini_lite'])}\n'
                '${_speedLine('Gemini flash', k['gemini_flash'])}\n'
                '${_speedLine('Groq 20B', k['groq_20b'])}\n'
                '${_speedLine('Groq 120B', k['groq_120b'])}\n'
                '${_speedLine('Cloudflare AI small', k['cf_fast'])}\n'
                '${_speedLine('Cloudflare AI big', k['cf_big'])}';
          } else {
            result += '\n\nSpeed test is not in your backend yet. Update worker.js.';
          }
        } catch (_) {
          result += '\n\nSpeed test timed out.';
        }
      } else {
        result = 'Error ${r.statusCode}';
      }
    } catch (_) {
      result = 'Could not reach the backend. Check the address in lib/config.dart.';
    }

    if (mounted) {
      setState(() => _status = result);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fg = fgOf(context);

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Column(
        children: [
          SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
              child: Row(
                children: [
                  if (!widget.embedded) ...[
                    GlassIconButton(
                      icon: Icons.arrow_back_rounded,
                      tip: 'Back',
                      onTap: () => Navigator.pop(context),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Text('Skills', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: fg)),
                ],
              ),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 0, 16, 24),
              children: [
                _section(fg, 'Connections'),
                _gmailRow(fg),
                _deviceRow(fg, Icons.contacts_outlined, 'Contacts', 'Call and save by name', DeviceService.contactsOn, true),
                _deviceRow(fg, Icons.photo_library_outlined, 'Gallery', 'Find and use your photos', DeviceService.galleryOn, false),
                _pcalRow(fg),
                _googleRow(fg, 'calendar', Icons.event_rounded, 'Google Calendar', 'Events in your Google Calendar'),
                _googleRow(fg, 'tasks', Icons.checklist_rounded, 'Google Tasks', 'Your to-do list'),
                _googleRow(fg, 'drive', Icons.folder_open_rounded, 'Google Drive', 'Find, read and save files'),
                _googleRow(fg, 'youtube', Icons.smart_display_outlined, 'YouTube', 'Search videos, playlists and likes'),
                _telegramRow(fg),
                if (_devNote.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(left: 38, bottom: 6),
                    child: Text(_devNote, style: TextStyle(fontSize: 12.5, color: fg.withAlpha(190))),
                  ),
                _connRow(fg, Icons.more_horiz_rounded, 'WhatsApp, Instagram, Facebook', 'Coming soon', const SizedBox.shrink()),
                _section(fg, 'App'),
                _connRow(fg, Icons.cloud_outlined, 'Zara backend', 'Your AI keys stay on the backend', _onBtn('Test', _test)),
                if (_status.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(left: 38, bottom: 6),
                    child: Text(_status, style: TextStyle(fontSize: 13, color: fg)),
                  ),
                _connRow(
                  fg,
                  Icons.info_outline_rounded,
                  kBuildNumber == 0 ? 'Zara (local build)' : 'Zara $kVersionLabel',
                  '',
                  _onBtn('Check for update', () => UpdateCheck.manual(context)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const kPrivacyUrl = 'https://zara-ai-official.github.io/zara.22/privacy.html';
const kTermsUrl = 'https://zara-ai-official.github.io/zara.22/terms.html';

// Remembers that the Privacy Policy and Terms of Use were accepted on this phone.
class Consent {
  // Change v1 to v2 only if everyone must accept again.
  static const _key = 'zara_consent_v1';
  static bool accepted = false;

  // Run once at start-up. A login made before acceptance (an updated old install)
  // is signed out, so the login page with the checkboxes is shown.
  static Future<void> enforce() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.reload();
      accepted = p.getBool(_key) ?? false;
      final auth = Supabase.instance.client.auth;
      if (!accepted && auth.currentSession != null) {
        await auth.signOut().timeout(const Duration(seconds: 6));
      }
    } catch (_) {
      // No internet: the login page is still shown, because nothing was accepted.
    }
  }

  static Future<void> accept() async {
    accepted = true;
    final p = await SharedPreferences.getInstance();
    await p.setBool(_key, true);
  }
}

// Shown by the assistant panel when nobody is signed in.
class PanelSignIn extends StatelessWidget {
  const PanelSignIn({super.key});

  static const _ch = MethodChannel('zara/plus');

  Future<void> _leave({bool open = false}) async {
    try {
      if (open) await _ch.invokeMethod('openMain');
      await _ch.invokeMethod('dropEngine'); // start fresh next time
      await _ch.invokeMethod('closePanel');
    } catch (_) {
      await SystemNavigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.transparent,
        body: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _leave,
          child: Align(
            alignment: Alignment.bottomCenter,
            child: SafeArea(
              child: Container(
                margin: const EdgeInsets.all(14),
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: const Color(0xF21F1F24),
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Open Zara and sign in to continue.',
                        textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontSize: 15)),
                    const SizedBox(height: 10),
                    FilledButton(onPressed: () => _leave(open: true), child: const Text('Open Zara')),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
}

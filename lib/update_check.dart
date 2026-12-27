import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

// ======================================================================
//  UPDATE CHECK
//  On start the app looks at the newest release on GitHub. If it is newer than this build, a
//  dialog offers "Update now": the browser downloads the APK and Android offers to install it
//  over the old app (this works because every build is signed with the same Zara key).
// ======================================================================

// Set by the build (--dart-define=BUILD_NUMBER=...). 0 means a local/unknown build.
const int kBuildNumber = int.fromEnvironment('BUILD_NUMBER', defaultValue: 0);

class UpdateCheck {
  // Used by the "Check for update" button in Skills. Always tells the user what happened.
  static Future<void> manual(BuildContext context) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    void say(String t) => messenger?.showSnackBar(SnackBar(content: Text(t)));
    try {
      final r = await http
          .get(Uri.parse(_api), headers: {'accept': 'application/vnd.github+json'})
          .timeout(const Duration(seconds: 12));
      if (r.statusCode != 200) {
        say('Could not check (GitHub answered ${r.statusCode}).');
        return;
      }
      final j = jsonDecode(r.body);
      final tag = (j is Map ? (j['tag_name'] ?? '') : '').toString();
      final latest = int.tryParse(tag.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
      if (kBuildNumber == 0) {
        say('This build has no version number, so it cannot compare. Newest on GitHub: $latest.');
        return;
      }
      if (latest <= kBuildNumber) {
        say('You have the newest version (build $kBuildNumber).');
        return;
      }
      _done = false;
      if (context.mounted) await run(context);
    } catch (_) {
      say('Could not check. Please check your internet connection.');
    }
  }

  static const _api = 'https://api.github.com/repos/shusanroy69-hash/Zara/releases/latest';
  static bool _done = false;

  static Future<void> run(BuildContext context) async {
    if (_done || kBuildNumber == 0) return;
    _done = true;
    try {
      final r = await http
          .get(Uri.parse(_api), headers: {'accept': 'application/vnd.github+json'})
          .timeout(const Duration(seconds: 10));
      if (r.statusCode != 200) return;
      final j = jsonDecode(r.body);
      if (j is! Map) return;
      final tag = (j['tag_name'] ?? '').toString();
      final latest = int.tryParse(tag.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
      if (latest <= kBuildNumber) return;

      String? url;
      final assets = j['assets'];
      if (assets is List) {
        for (final a in assets) {
          if (a is Map && (a['name'] ?? '').toString().toLowerCase().endsWith('.apk')) {
            url = (a['browser_download_url'] ?? '').toString();
            break;
          }
        }
      }
      if (url == null || url.isEmpty || !context.mounted) return;
      final link = url;

      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Update available'),
          content: const Text(
            'A newer version of Zara is ready. Tap "Update now", download the file in the browser, '
            'then tap Install.',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Later')),
            FilledButton(
              onPressed: () async {
                Navigator.pop(ctx);
                try {
                  await launchUrl(Uri.parse(link), mode: LaunchMode.externalApplication);
                } catch (_) {}
              },
              child: const Text('Update now'),
            ),
          ],
        ),
      );
    } catch (_) {}
  }
}

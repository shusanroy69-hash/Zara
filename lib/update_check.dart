import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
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
const String kAppVersion = String.fromEnvironment('APP_VERSION', defaultValue: '');

// e.g. "v1.0.217" (older builds without a version name show "build 217")
String get kVersionLabel => kAppVersion.isNotEmpty ? 'v$kAppVersion' : 'build $kBuildNumber';

class _Release {
  final int build;
  final String label;
  final String url;
  const _Release(this.build, this.label, this.url);
}

class UpdateCheck {
  static const _api = 'https://api.github.com/repos/shusanroy69-hash/Zara/releases?per_page=20';
  static bool _done = false;

  // The release with the highest build number that has an APK (so several quick uploads
  // can never offer an older build). Returns null if GitHub could not be asked.
  static Future<_Release?> _newest() async {
    final r = await http
        .get(Uri.parse(_api), headers: {'accept': 'application/vnd.github+json'})
        .timeout(const Duration(seconds: 12));
    if (r.statusCode != 200) return null;
    final list = jsonDecode(r.body);
    if (list is! List) return null;
    _Release? best;
    for (final j in list) {
      if (j is! Map || j['draft'] == true || j['prerelease'] == true) continue;
      final build = int.tryParse((j['tag_name'] ?? '').toString().replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
      if (build <= (best?.build ?? 0)) continue;
      String url = '';
      final assets = j['assets'];
      if (assets is List) {
        for (final a in assets) {
          if (a is Map && (a['name'] ?? '').toString().toLowerCase().endsWith('.apk')) {
            url = (a['browser_download_url'] ?? '').toString();
            break;
          }
        }
      }
      if (url.isEmpty) continue;
      final m = RegExp(r'v(\d+(?:\.\d+)+)').firstMatch((j['name'] ?? '').toString());
      best = _Release(build, m != null ? 'v${m.group(1)}' : 'build $build', url);
    }
    return best;
  }

  static OverlayEntry? _shown;

  // A small popup in the middle of the screen that goes away by itself after 3 seconds.
  static void _popup(OverlayState? overlay, String text, IconData icon) {
    if (overlay == null || !overlay.mounted) return;
    _shown?.remove();
    final entry = OverlayEntry(
      builder: (_) => IgnorePointer(
        child: Center(
          child: Material(
            color: const Color(0xF21F1F24),
            borderRadius: BorderRadius.circular(18),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 270),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, color: const Color(0xFF7DDC8A), size: 30),
                    const SizedBox(height: 8),
                    Text(text, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 14)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    _shown = entry;
    overlay.insert(entry);
    Future<void>.delayed(const Duration(seconds: 3), () {
      if (identical(_shown, entry)) {
        entry.remove();
        _shown = null;
      }
    });
  }

  // Used by the "Check for update" button in Skills. Always tells the user what happened.
  static Future<void> manual(BuildContext context) async {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    void say(String t, [IconData icon = Icons.info_outline_rounded]) => _popup(overlay, t, icon);
    try {
      final rel = await _newest();
      if (rel == null) {
        say('Could not check GitHub right now. Please try again later.');
        return;
      }
      if (kBuildNumber == 0) {
        say('This build has no version number, so it cannot compare. Newest: ${rel.label}.');
        return;
      }
      if (rel.build <= kBuildNumber) {
        say('You are on the latest version ($kVersionLabel)', Icons.check_circle_rounded);
        return;
      }
      _done = false;
      if (context.mounted) await run(context);
    } catch (_) {
      say('Could not check. Please check your internet connection.');
    }
  }

  static Future<void> run(BuildContext context) async {
    if (_done || kBuildNumber == 0) return;
    _done = true;
    try {
      final rel = await _newest();
      if (rel == null || rel.build <= kBuildNumber || !context.mounted) return;
      final latest = rel.build;
      final link = rel.url;

      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Update available'),
          content: Text(
            'Current version: $kVersionLabel\nNew version: ${rel.label}\n\n'
            'A newer version of Zara is ready. Tap "Update now": Zara downloads it here '
            'and opens Android\'s installer. Tap "Update" there once.',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Later')),
            FilledButton(
              onPressed: () {
                Navigator.pop(ctx);
                if (context.mounted) InAppUpdate.start(context, link, latest);
              },
              child: const Text('Update now'),
            ),
          ],
        ),
      );
    } catch (_) {}
  }
}


// ======================================================================
//  IN-APP UPDATE: download the APK inside Zara (with a progress bar) and open Android's installer.
//  No browser needed. The new app installs over the old one because both use the same Zara key.
// ======================================================================

class InAppUpdate {
  static const _ch = MethodChannel('zara/media');

  static Future<void> start(BuildContext context, String url, int build) async {
    final progress = ValueNotifier<double>(0);
    final label = ValueNotifier<String>('Starting download...');
    var cancelled = false;

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text('Updating Zara to build $build'),
        content: ValueListenableBuilder<String>(
          valueListenable: label,
          builder: (_, text, __) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ValueListenableBuilder<double>(
                valueListenable: progress,
                builder: (_, v, __) => LinearProgressIndicator(value: v <= 0 ? null : v),
              ),
              const SizedBox(height: 12),
              Text(text),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              cancelled = true;
              Navigator.pop(ctx);
            },
            child: const Text('Cancel'),
          ),
        ],
      ),
    );

    File? file;
    try {
      final dir = await getTemporaryDirectory();
      final done = File('${dir.path}/zara-update-$build.apk');
      if (await done.exists() && await done.length() > 10 * 1024 * 1024) {
        file = done;
      } else {
        final part = File('${dir.path}/zara-update-$build.part');
        if (await part.exists()) await part.delete();
        final client = http.Client();
        try {
          final resp = await client.send(http.Request('GET', Uri.parse(url)));
          if (resp.statusCode != 200) throw 'download ${resp.statusCode}';
          final total = resp.contentLength ?? 0;
          var got = 0;
          final sink = part.openWrite();
          await for (final chunk in resp.stream) {
            if (cancelled) break;
            sink.add(chunk);
            got += chunk.length;
            if (total > 0) {
              progress.value = got / total;
              label.value = 'Downloading ${(got / 1048576).toStringAsFixed(0)} of ${(total / 1048576).toStringAsFixed(0)} MB';
            } else {
              label.value = 'Downloading ${(got / 1048576).toStringAsFixed(0)} MB';
            }
          }
          await sink.flush();
          await sink.close();
          if (cancelled) {
            try {
              await part.delete();
            } catch (_) {}
            return;
          }
          if (total > 0 && got < total) throw 'The download was cut off.';
          await part.rename(done.path);
          file = done;
        } finally {
          client.close();
        }
      }
    } catch (e) {
      if (context.mounted && !cancelled) {
        Navigator.of(context, rootNavigator: true).maybePop();
        _fallback(context, url, 'The download did not finish. Check your internet and try again.');
      }
      return;
    }

    if (cancelled) return;
    if (!context.mounted) return;

    label.value = 'Opening the installer...';
    progress.value = 1;
    String res = 'error';
    try {
      res = (await _ch.invokeMethod('installApk', {'path': file!.path}))?.toString() ?? 'error';
    } catch (_) {}

    if (!context.mounted) return;
    Navigator.of(context, rootNavigator: true).maybePop();

    if (res == 'permission') {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('One-time permission'),
          content: const Text(
            'Android needs your OK to let Zara install its own update. I opened that setting: switch '
            '"Allow from this source" on, come back here and tap Update again. The file is already downloaded.',
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
        ),
      );
    } else if (res != 'started') {
      _fallback(context, url, 'The installer could not be opened.');
    }
  }

  static void _fallback(BuildContext context, String url, String why) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Update'),
        content: Text('$why You can also download it in the browser.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
          FilledButton(
            onPressed: () async {
              Navigator.pop(ctx);
              try {
                await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
              } catch (_) {}
            },
            child: const Text('Open browser'),
          ),
        ],
      ),
    );
  }
}

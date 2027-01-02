import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:http/http.dart' as http;

import 'attachment_pipeline.dart';
import 'config.dart';
import 'glass_ui.dart';
import 'tts_service.dart';

// ======================================================================
//  REPORTS TAB
//  Today's report: weather, special days, calendar, tasks, mail. It is rebuilt every day
//  (yesterday's report is replaced). The same report is also sent to Telegram each morning.
// ======================================================================

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  bool _loading = true;
  String _error = '';
  String _day = '';
  String _updated = '';
  List<Map<String, dynamic>> _sections = [];
  final _city = TextEditingController();
  final _tts = FlutterTts();
  bool _speaking = false;

  @override
  void initState() {
    super.initState();
    _load(false);
  }

  @override
  void dispose() {
    NaturalTts.instance.stop();
    _tts.stop();
    _city.dispose();
    super.dispose();
  }

  Future<Map<String, String>> _headers() async {
    var t = '';
    try {
      t = await AttachmentPipeline.accessToken();
    } catch (_) {}
    return {'content-type': 'application/json', if (t.isNotEmpty) 'authorization': 'Bearer $t'};
  }

  Future<void> _load(bool refresh) async {
    setState(() {
      _loading = true;
      _error = '';
    });
    try {
      final r = await http
          .post(
            Uri.parse('$backendUrl/reports/today'),
            headers: await _headers(),
            body: jsonEncode({'refresh': refresh}),
          )
          .timeout(const Duration(seconds: 60));
      final j = jsonDecode(r.body);
      if (r.statusCode != 200 || j is! Map) {
        throw (j is Map && j['error'] != null) ? j['error'].toString() : 'Could not load the report.';
      }
      final list = <Map<String, dynamic>>[];
      for (final s in (j['sections'] is List ? j['sections'] as List : const [])) {
        if (s is Map) list.add(Map<String, dynamic>.from(s));
      }
      if (!mounted) return;
      setState(() {
        _sections = list;
        _day = (j['day'] ?? '').toString();
        _updated = (j['updated'] ?? '').toString();
        if (_city.text.isEmpty) _city.text = (j['city'] ?? '').toString();
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is String ? e : 'Could not load the report. Check your connection and try again.';
        _loading = false;
      });
    }
  }

  Future<void> _saveCity() async {
    FocusScope.of(context).unfocus();
    setState(() => _loading = true);
    try {
      await http
          .post(
            Uri.parse('$backendUrl/reports/settings'),
            headers: await _headers(),
            body: jsonEncode({'city': _city.text.trim()}),
          )
          .timeout(const Duration(seconds: 20));
    } catch (_) {}
    await _load(true);
  }

  // Reads the whole report aloud (natural voice; the phone's own voice if that is not available).
  Future<void> _listen() async {
    if (_speaking) {
      await NaturalTts.instance.stop();
      await _tts.stop();
      if (mounted) setState(() => _speaking = false);
      return;
    }
    if (_sections.isEmpty) return;

    final b = StringBuffer();
    b.writeln(_day.isEmpty ? "Today's report." : "Report for $_day.");
    for (final s in _sections) {
      final t = (s['title'] ?? '').toString().trim();
      final x = (s['text'] ?? '').toString().trim();
      if (t.isNotEmpty) b.writeln('$t.');
      if (x.isNotEmpty) b.writeln('$x.');
    }
    final text = NaturalTts.clean(b.toString());
    final lang = NaturalTts.langOf(text);

    setState(() => _speaking = true);
    await NaturalTts.instance.speak(
      text,
      lang,
      fallback: (rest) async {
        if (!mounted || !_speaking) return;
        await _tts.setLanguage(lang);
        _tts.setCompletionHandler(() {
          if (mounted) setState(() => _speaking = false);
        });
        await _tts.speak(rest);
      },
      done: () {
        if (mounted) setState(() => _speaking = false);
      },
    );
  }

  IconData _icon(String k) {
    switch (k) {
      case 'cloud':
        return Icons.wb_sunny_outlined;
      case 'event':
        return Icons.event_rounded;
      case 'tasks':
        return Icons.checklist_rounded;
      case 'mail':
        return Icons.mail_outline_rounded;
      case 'star':
        return Icons.celebration_outlined;
      default:
        return Icons.info_outline_rounded;
    }
  }

  String _niceTime() {
    final t = DateTime.tryParse(_updated);
    if (t == null) return '';
    final l = t.toLocal();
    final h = l.hour.toString().padLeft(2, '0');
    final m = l.minute.toString().padLeft(2, '0');
    return 'Updated $h:$m';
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
              padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
              child: Glass(
                radius: 26,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Reports', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: fg)),
                          if (_day.isNotEmpty)
                            Text('$_day  ${_niceTime()}', style: TextStyle(fontSize: 11.5, color: fg.withAlpha(210))),
                        ],
                      ),
                    ),
                    GlassIconButton(
                      icon: _speaking ? Icons.stop_rounded : Icons.volume_up_rounded,
                      tip: _speaking ? 'Stop' : 'Listen to the report',
                      onTap: (_loading || _sections.isEmpty) && !_speaking ? null : _listen,
                    ),
                    const SizedBox(width: 6),
                    GlassIconButton(icon: Icons.refresh_rounded, tip: 'Refresh', onTap: _loading ? null : () => _load(true)),
                  ],
                ),
              ),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 20),
              children: [
                Glass(
                  radius: 20,
                  padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
                  child: Row(
                    children: [
                      Icon(Icons.location_city_rounded, size: 20, color: fg.withAlpha(220)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: _city,
                          textInputAction: TextInputAction.done,
                          onSubmitted: (_) => _saveCity(),
                          style: TextStyle(color: fg, fontSize: 15),
                          decoration: InputDecoration(
                            hintText: 'Your city (for weather)',
                            hintStyle: TextStyle(color: fg.withAlpha(180)),
                            border: InputBorder.none,
                            isDense: true,
                          ),
                        ),
                      ),
                      TextButton(onPressed: _loading ? null : _saveCity, child: const Text('Save')),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                if (_loading)
                  const Padding(
                    padding: EdgeInsets.all(30),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (_error.isNotEmpty)
                  Glass(
                    radius: 20,
                    padding: const EdgeInsets.all(16),
                    child: Text(_error, style: TextStyle(color: fg)),
                  )
                else if (_sections.isEmpty)
                  Glass(
                    radius: 20,
                    padding: const EdgeInsets.all(16),
                    child: Text('Nothing to show yet. Connect Google in Skills, then refresh.', style: TextStyle(color: fg)),
                  )
                else
                  for (final s in _sections)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Glass(
                        radius: 20,
                        padding: const EdgeInsets.all(14),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(_icon((s['icon'] ?? '').toString()), color: fg, size: 24),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text((s['title'] ?? '').toString(),
                                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: fg)),
                                  const SizedBox(height: 4),
                                  Text((s['text'] ?? '').toString(),
                                      style: TextStyle(fontSize: 14, height: 1.4, color: fg.withAlpha(215))),
                                  if (s['warn'] == true)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 6),
                                      child: Text('⚠ Might be inaccurate. Please verify.',
                                          style: TextStyle(fontSize: 11.5, color: const Color(0xFFE0A030))),
                                    ),
                                ],
                              ),
                            ),
                          ],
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

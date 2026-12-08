import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;

// News questions: today's headlines come from the free Google News feed
bool isNews(String t) =>
    RegExp(r'\b(news|headlines?|breaking)\b', caseSensitive: false)
        .hasMatch(t) ||
    RegExp('खबर|ख़बर|समाचार|न्यूज़|न्यूज|ब्रेकिंग|খবর|সংবাদ|নিউজ|khabar|samachar',
            caseSensitive: false)
        .hasMatch(t);

String _unxml(String s) => s
    .replaceAll('<![CDATA[', '')
    .replaceAll(']]>', '')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&#39;', "'")
    .replaceAll('&apos;', "'")
    .replaceAll('&amp;', '&')
    .trim();

String _ago(Duration d) {
  if (d.inMinutes < 1) return 'just now';
  if (d.inMinutes < 60) return '${d.inMinutes} min ago';
  return '${d.inHours} h ago';
}

// Returns text for the AI with only the headlines from the last 24 hours
Future<String> headlinesContext(http.Client client, String text) async {
  const failed =
      'Live news could not be loaded right now. Tell the user this briefly and suggest trying again in a minute. Do not invent news.';
  var hl = 'en-IN';
  var ceid = 'IN:en';
  if (RegExp(r'[\u0980-\u09FF]').hasMatch(text)) {
    hl = 'bn';
    ceid = 'IN:bn';
  } else if (RegExp(r'[\u0900-\u097F]').hasMatch(text) ||
      RegExp(r'hindi|khabar|samachar', caseSensitive: false).hasMatch(text)) {
    hl = 'hi';
    ceid = 'IN:hi';
  }
  try {
    final res = await client
        .get(Uri.parse('https://news.google.com/rss?hl=$hl&gl=IN&ceid=$ceid'))
        .timeout(const Duration(seconds: 5));
    if (res.statusCode != 200) return failed;
    final xml = utf8.decode(res.bodyBytes, allowMalformed: true);
    final now = DateTime.now().toUtc();
    final fresh = <String>[];

    for (final m in RegExp(r'<item>(.*?)</item>', dotAll: true).allMatches(xml)) {
      final item = m.group(1)!;
      final rawTitle =
          RegExp(r'<title>(.*?)</title>', dotAll: true).firstMatch(item)?.group(1);
      if (rawTitle == null) continue;
      var headline = _unxml(rawTitle);

      final rawSource = RegExp(r'<source[^>]*>(.*?)</source>', dotAll: true)
          .firstMatch(item)
          ?.group(1);
      final source = rawSource == null ? '' : _unxml(rawSource);
      // Google adds " - Source" at the end of the title: we show the source separately
      if (source.isNotEmpty && headline.endsWith(' - $source')) {
        headline = headline.substring(0, headline.length - source.length - 3);
      }

      // Keep only news published in the last 24 hours
      DateTime? when;
      final pub = RegExp(r'<pubDate>(.*?)</pubDate>').firstMatch(item)?.group(1);
      if (pub != null) {
        try {
          when = HttpDate.parse(pub.trim());
        } catch (_) {}
      }
      if (when == null) continue; // cannot prove it is recent: skip
      var age = now.difference(when);
      if (age < Duration.zero) age = Duration.zero;
      if (age > const Duration(hours: 24)) continue;

      fresh.add(
          '$headline (${source.isEmpty ? 'unknown source' : source}, ${_ago(age)})');
      if (fresh.length >= 12) break;
    }

    if (fresh.isEmpty) {
      return 'No headlines from the last 24 hours could be loaded. Tell the user this briefly and do not invent news.';
    }
    final list = [
      for (var i = 0; i < fresh.length; i++) '${i + 1}. ${fresh[i]}'
    ].join(' ');
    return 'Latest top news headlines from Google News, fetched just now. '
        'All of them are from the last 24 hours, each with its source and age: $list '
        'Use only these headlines to answer the news question, in the language the user asked for. '
        'Mention the source name briefly for each item. '
        'Do not invent details beyond the headlines. You may group or summarize them.';
  } catch (_) {
    return failed;
  }
}

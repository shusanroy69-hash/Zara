// Decides when the small "please verify" note is worth showing under an AI reply.
// It is NOT shown for greetings, thanks, casual chat or ordinary answers.

final RegExp _uncertainWords = RegExp(
  r"(not (completely |entirely |fully |really )?(sure|certain)|uncertain|unverified|"
  r"(cannot|can't|could not|couldn't|unable to) (be )?(verify|verified|confirm|confirmed|find|check)|"
  r"approximately|roughly|estimate|estimated|as of my|rumou?r|reportedly|"
  r"predict|forecast|double-check|verify|official source|"
  r"शायद|अनुमान|पक्का नहीं|पुष्टि|सत्यापित|लगभग|"
  r"সম্ভবত|আনুমানিক|নিশ্চিত নই|যাচাই)",
  caseSensitive: false,
);

// serverFlag: the backend says the answer rests on unverified news or on a web search
// that found nothing.
bool needsVerification(String reply, bool serverFlag) {
  if (serverFlag) return true;

  final t = reply.trim();
  if (t.length < 80) return false; // short replies are greetings and acknowledgements

  return _uncertainWords.hasMatch(t);
}

// Speech to text: the phone sends the recorded audio (WAV), this turns it into text.
// Groq Whisper first (free, very good with Hindi / Bengali / English mixed speech),
// then Cloudflare Workers AI Whisper as the automatic backup. Nothing paid.

const jerr = (msg, status = 400) =>
  new Response(JSON.stringify({ error: msg }), { status, headers: { 'content-type': 'application/json' } });

const MAX_BYTES = 12 * 1024 * 1024;

function b64(bytes) {
  let s = '';
  const CH = 0x8000;
  for (let i = 0; i < bytes.length; i += CH) s += String.fromCharCode.apply(null, bytes.subarray(i, i + CH));
  return btoa(s);
}

function buildPrompt(hint) {
  // A short "style sample" nudges Whisper: Hindi words in Devanagari, English words in English letters,
  // and the user's own contact names spelled the way the user has them.
  const names = hint ? ` Names: ${hint}.` : '';
  return (`नमस्ते Zara, आप कैसे हो? Developer, WhatsApp, Google, YouTube, Gmail, alarm, message भेजो।${names}`).slice(0, 400);
}

async function groq(bytes, lang, prompt, model, env) {
  if (!env.GROQ_API_KEY) throw new Error('no key');
  const fd = new FormData();
  fd.append('file', new Blob([bytes], { type: 'audio/wav' }), 'speech.wav');
  fd.append('model', model);
  fd.append('response_format', 'json');
  fd.append('temperature', '0');
  if (lang) fd.append('language', lang);
  if (prompt) fd.append('prompt', prompt);
  const ctl = new AbortController();
  const t = setTimeout(() => ctl.abort(), 25000);
  try {
    const r = await fetch('https://api.groq.com/openai/v1/audio/transcriptions', {
      method: 'POST',
      headers: { authorization: `Bearer ${env.GROQ_API_KEY}` },
      body: fd,
      signal: ctl.signal,
    });
    if (!r.ok) throw new Error('groq ' + r.status);
    const j = await r.json();
    return String(j.text || '').trim();
  } finally {
    clearTimeout(t);
  }
}

async function cfWhisper(bytes, lang, env) {
  if (!env.AI) throw new Error('no ai');
  const input = { audio: b64(bytes) };
  if (lang) input.language = lang;
  const out = await env.AI.run('@cf/openai/whisper-large-v3-turbo', input);
  return String((out && out.text) || '').trim();
}

const ARABIC = /[\u0600-\u06FF]/;

export async function handleStt(request, env, url) {
  let bytes;
  try {
    bytes = new Uint8Array(await request.arrayBuffer());
  } catch {
    return jerr('Bad audio.');
  }
  if (bytes.length < 2000) return jerr('The recording is too short.');
  if (bytes.length > MAX_BYTES) return jerr('The recording is too long.', 413);

  const l = (url.searchParams.get('lang') || 'auto').toLowerCase();
  let lang = ['hi', 'bn', 'en'].includes(l) ? l : '';
  const live = url.searchParams.get('live') === '1';
  let hint = '';
  try {
    hint = decodeURIComponent(request.headers.get('x-stt-hint') || '').replace(/[^\p{L}\p{N}, .'-]/gu, '').slice(0, 300);
  } catch {}
  const prompt = buildPrompt(hint);

  // live drafts use the faster model; the final text uses the most accurate one
  const models = live ? ['whisper-large-v3-turbo', 'whisper-large-v3'] : ['whisper-large-v3', 'whisper-large-v3-turbo'];
  const errs = [];

  for (const m of models) {
    try {
      let text = await groq(bytes, lang, prompt, m, env);
      // Hindi sometimes comes back in Urdu letters when the language was left on auto: ask again as Hindi
      if (!lang && ARABIC.test(text)) text = await groq(bytes, 'hi', prompt, m, env);
      return new Response(JSON.stringify({ text, engine: 'groq' }), { headers: { 'content-type': 'application/json' } });
    } catch (e) {
      errs.push(String((e && e.message) || e).slice(0, 40));
    }
  }

  try {
    let text = await cfWhisper(bytes, lang, env);
    if (!lang && ARABIC.test(text)) text = await cfWhisper(bytes, 'hi', env);
    return new Response(JSON.stringify({ text, engine: 'cloudflare' }), { headers: { 'content-type': 'application/json' } });
  } catch (e) {
    errs.push(String((e && e.message) || e).slice(0, 40));
  }

  return jerr('Speech recognition is busy right now. ' + errs.join(' | '), 502);
}

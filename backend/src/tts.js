// Natural text-to-speech with automatic failover: Sarvam -> Murf -> ElevenLabs.
// Only providers whose key exists are tried. Nothing paid is ever added automatically.
// Keys live in Cloudflare secrets: SARVAM_API_KEY, MURF_API_KEY, ELEVENLABS_API_KEY.

const MAX = 1500;

const jerr = (msg, status = 400) =>
  new Response(JSON.stringify({ error: msg }), {
    status,
    headers: { 'content-type': 'application/json' },
  });

function b64ToBytes(b64) {
  const bin = atob(b64);
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
}

async function withTimeout(ms, fn) {
  const ctl = new AbortController();
  const t = setTimeout(() => ctl.abort(), ms);
  try {
    return await fn(ctl.signal);
  } finally {
    clearTimeout(t);
  }
}

// Female, light and cheerful voices only (Zara is female).
// priya = "cheerful and engaging" (Sarvam's most reliable pronunciation tier).
const SARVAM_VOICE = { 'en-IN': 'priya', 'hi-IN': 'priya', 'bn-IN': 'suhani' };

async function sarvam(text, lang, env) {
  if (!env.SARVAM_API_KEY) throw new Error('no key');
  const speaker = SARVAM_VOICE[lang] || 'priya';

  const call = (extra) =>
    withTimeout(20000, async (signal) => {
      const r = await fetch('https://api.sarvam.ai/text-to-speech', {
        method: 'POST',
        signal,
        headers: { 'api-subscription-key': env.SARVAM_API_KEY, 'content-type': 'application/json' },
        body: JSON.stringify({
          text,
          target_language_code: lang,
          speaker,
          model: 'bulbul:v3',
          output_audio_codec: 'mp3',
          ...extra,
        }),
      });
      return r;
    });

  // a little faster and livelier than the default; if the API refuses these settings, retry plain
  let r = await call({ pace: 1.12, temperature: 0.85 });
  if (r.status === 400 || r.status === 422) r = await call({ pace: 1.1 });
  if (r.status === 400 || r.status === 422) r = await call({});
  if (!r.ok) throw new Error('sarvam ' + r.status);
  const j = await r.json();
  const a = j && j.audios && j.audios[0];
  if (!a) throw new Error('sarvam empty');
  return { bytes: b64ToBytes(a), type: 'audio/mpeg' };
}

const MURF_VOICE = {
  'en-IN': ['en-US-natalie', 'en-US'],
  'hi-IN': ['hi-IN-shweta', 'hi-IN'],
  'bn-IN': ['bn-IN-ishani', 'bn-IN'],
};

async function murf(text, lang, env) {
  if (!env.MURF_API_KEY) throw new Error('no key');
  const [voiceId, locale] = MURF_VOICE[lang] || MURF_VOICE['en-IN'];
  return withTimeout(20000, async (signal) => {
    const r = await fetch('https://api.murf.ai/v1/speech/generate', {
      method: 'POST',
      signal,
      headers: { 'api-key': env.MURF_API_KEY, 'content-type': 'application/json' },
      body: JSON.stringify({ text, voiceId, locale, format: 'MP3' }),
    });
    if (!r.ok) throw new Error('murf ' + r.status);
    const j = await r.json();
    if (!j.audioFile) throw new Error('murf empty');
    const a = await fetch(j.audioFile, { signal });
    if (!a.ok) throw new Error('murf download');
    return { bytes: new Uint8Array(await a.arrayBuffer()), type: 'audio/mpeg' };
  });
}

// Jessica: a premade "playful, bright, warm" female voice (works on the free plan through the API).
const EL_VOICE = 'cgSgspJ2msm6clMCkdW9';

async function eleven(text, lang, env) {
  if (!env.ELEVENLABS_API_KEY) throw new Error('no key');
  const v3 = lang === 'bn-IN';
  const body = { text, model_id: v3 ? 'eleven_v3' : 'eleven_multilingual_v2' };
  if (!v3) {
    // lower stability = more tone changes (excited / playful), speed a bit quicker
    body.voice_settings = { stability: 0.38, similarity_boost: 0.8, style: 0.5, use_speaker_boost: true, speed: 1.08 };
  }
  return withTimeout(25000, async (signal) => {
    const r = await fetch(
      `https://api.elevenlabs.io/v1/text-to-speech/${EL_VOICE}?output_format=mp3_44100_128`,
      {
        method: 'POST',
        signal,
        headers: { 'xi-api-key': env.ELEVENLABS_API_KEY, 'content-type': 'application/json' },
        body: JSON.stringify(body),
      },
    );
    if (!r.ok) throw new Error('elevenlabs ' + r.status);
    return { bytes: new Uint8Array(await r.arrayBuffer()), type: 'audio/mpeg' };
  });
}

export async function handleTts(request, env) {
  let data;
  try {
    data = await request.json();
  } catch {
    return jerr('Bad request.');
  }

  const text = typeof data.text === 'string' ? data.text.trim().slice(0, MAX) : '';
  if (!text) return jerr('No text.');

  const lang = ['en-IN', 'hi-IN', 'bn-IN'].includes(data.lang) ? data.lang : 'en-IN';

  // ElevenLabs sounds the most lively; when its free monthly limit is used up (or it fails),
  // Sarvam takes over automatically, then Murf.
  const order = [['elevenlabs', eleven], ['sarvam', sarvam], ['murf', murf]];

  const errs = [];

  for (const [name, fn] of order) {
    try {
      const out = await fn(text, lang, env);
      if (out.bytes && out.bytes.length > 200) {
        return new Response(out.bytes, {
          status: 200,
          headers: { 'content-type': out.type, 'x-tts-provider': name, 'cache-control': 'no-store' },
        });
      }
      errs.push(name + ': tiny');
    } catch (e) {
      errs.push(name + ': ' + String((e && e.message) || e).slice(0, 40));
    }
  }

  return jerr('No voice provider is available right now. ' + errs.join(' | '), 502);
}

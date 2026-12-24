// Zara: image generation + file planning (Cloudflare Worker module).
//
// Free-only design:
//  * Images: Workers AI FLUX.1 [schnell] (free daily neurons) -> Workers AI SDXL-Lightning -> AI Horde (free community GPUs).
//    If every free provider is exhausted the app gets a clear "quota" error. Nothing here can bill the owner.
//  * Files: an AI model only writes the CONTENT as JSON. The phone builds the real PDF/DOCX/XLSX/PPTX/ZIP/... itself.
// All routes need the normal x-app-token and a valid Supabase login (checked in index.js).

const FLUX = '@cf/black-forest-labs/flux-1-schnell';
const SDXL_LIGHTNING = '@cf/bytedance/stable-diffusion-xl-lightning';
const IMG2IMG = '@cf/runwayml/stable-diffusion-v1-5-img2img';
const HORDE = 'https://aihorde.net/api/v2';

const enc = new TextEncoder();

// ---------- NDJSON stream helper ----------
function ndjson(run) {
  const ts = new TransformStream();
  const writer = ts.writable.getWriter();
  let alive = true;

  const send = async (obj) => {
    if (!alive) return false;
    try {
      await writer.write(enc.encode(JSON.stringify(obj) + '\n'));
      return true;
    } catch (_) {
      alive = false; // the phone went away (cancelled)
      return false;
    }
  };

  (async () => {
    try {
      await run(send, () => alive);
    } catch (e) {
      await send({ e: 'error', code: 'failed', msg: 'Something went wrong on the server.' });
    }
    try {
      await writer.close();
    } catch (_) {}
  })();

  return new Response(ts.readable, {
    headers: {
      'Content-Type': 'application/x-ndjson; charset=utf-8',
      'Cache-Control': 'no-store',
      'x-accel-buffering': 'no',
    },
  });
}

function bad(msg, status = 400) {
  return new Response(JSON.stringify({ error: msg }), {
    status,
    headers: { 'Content-Type': 'application/json; charset=utf-8' },
  });
}

// ---------- small one-shot LLM helper (free providers already configured) ----------
function timeoutSignal(ms) {
  return AbortSignal.timeout(ms);
}

export async function llmText(env, system, user, opts = {}) {
  const { json = false, maxTokens = 600, timeout = 9000 } = opts;
  const errors = [];

  const attempts = [];

  if (env.GEMINI_API_KEY) {
    attempts.push(async () => {
      const model = opts.big ? 'gemini-flash-latest' : 'gemini-flash-lite-latest';
      const r = await fetch(
        `https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent`,
        {
          method: 'POST',
          headers: { 'Content-Type': 'application/json', 'x-goog-api-key': env.GEMINI_API_KEY },
          body: JSON.stringify({
            systemInstruction: { parts: [{ text: system }] },
            contents: [{ role: 'user', parts: [{ text: user }] }],
            generationConfig: {
              maxOutputTokens: maxTokens,
              temperature: opts.temperature ?? 0.5,
              ...(json ? { responseMimeType: 'application/json' } : {}),
            },
          }),
          signal: timeoutSignal(timeout),
        },
      );
      if (!r.ok) throw new Error('gemini ' + r.status);
      const j = await r.json();
      const parts = j.candidates?.[0]?.content?.parts;
      const t = Array.isArray(parts) ? parts.map((p) => p.text || '').join('') : '';
      if (!t.trim()) throw new Error('gemini empty');
      return t;
    });
  }

  if (env.GROQ_API_KEY) {
    attempts.push(async () => {
      const r = await fetch('https://api.groq.com/openai/v1/chat/completions', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', Authorization: 'Bearer ' + env.GROQ_API_KEY },
        body: JSON.stringify({
          model: opts.big ? 'openai/gpt-oss-120b' : 'openai/gpt-oss-20b',
          messages: [
            { role: 'system', content: system },
            { role: 'user', content: user },
          ],
          stream: false,
          reasoning_effort: 'low',
          max_completion_tokens: maxTokens,
          ...(json ? { response_format: { type: 'json_object' } } : {}),
        }),
        signal: timeoutSignal(timeout),
      });
      if (!r.ok) throw new Error('groq ' + r.status);
      const j = await r.json();
      const t = j.choices?.[0]?.message?.content;
      if (typeof t !== 'string' || !t.trim()) throw new Error('groq empty');
      return t;
    });
  }

  if (env.OPENROUTER_API_KEY) {
    attempts.push(async () => {
      const r = await fetch('https://openrouter.ai/api/v1/chat/completions', {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          Authorization: 'Bearer ' + env.OPENROUTER_API_KEY,
          'HTTP-Referer': 'https://zara-api.srehub.workers.dev',
          'X-Title': 'Zara AI',
        },
        body: JSON.stringify({
          model: 'openrouter/auto',
          messages: [
            { role: 'system', content: system },
            { role: 'user', content: user },
          ],
          stream: false,
          max_tokens: maxTokens,
        }),
        signal: timeoutSignal(timeout),
      });
      if (!r.ok) throw new Error('openrouter ' + r.status);
      const j = await r.json();
      const t = j.choices?.[0]?.message?.content;
      if (typeof t !== 'string' || !t.trim()) throw new Error('openrouter empty');
      return t;
    });
  }

  if (env.AI) {
    attempts.push(async () => {
      const out = await env.AI.run('@cf/meta/llama-4-scout-17b-16e-instruct', {
        messages: [
          { role: 'system', content: system },
          { role: 'user', content: user },
        ],
        max_tokens: maxTokens,
      });
      const t = typeof out === 'string' ? out : out?.response || out?.choices?.[0]?.message?.content || '';
      if (typeof t !== 'string' || !t.trim()) throw new Error('cf empty');
      return t;
    });
  }

  // Groq answers fastest, so it goes first; Gemini, OpenRouter and Workers AI are the backups.
  const order = [];
  let gi = 0;
  if (env.GEMINI_API_KEY) order.push(['gemini', attempts[gi++]]);
  if (env.GROQ_API_KEY) order.push(['groq', attempts[gi++]]);
  if (env.OPENROUTER_API_KEY) order.push(['openrouter', attempts[gi++]]);
  if (env.AI) order.push(['cf', attempts[gi++]]);
  order.sort((a, b) => (a[0] === 'groq' ? -1 : b[0] === 'groq' ? 1 : 0));

  for (const [, a] of order) {
    try {
      return await a();
    } catch (e) {
      errors.push(String(e?.message || e).slice(0, 60));
    }
  }

  throw new Error('no provider: ' + errors.join(' | '));
}

// =====================================================================
// IMAGES
// =====================================================================

// Requests that must never reach an image model.
const BLOCKED =
  /\b(nude|naked|nsfw|porn|porno|sex(?:ual|y)?|erotic|hentai|fetish|genitals?|boobs?|breasts?|nipples?|undress(?:ed)?|lingerie|topless|bloody gore|gore|beheading|child\s*(?:porn|abuse)|loli|shota)\b/i;

const NEG = 'blurry, low quality, deformed, extra fingers, watermark, text artifacts';

function aspectSize(aspect) {
  if (aspect === 'wide') return { w: 1024, h: 576 };
  if (aspect === 'tall') return { w: 576, h: 1024 };
  return { w: 1024, h: 1024 };
}

function b64FromBytes(bytes) {
  let s = '';
  const CH = 0x8000;
  for (let i = 0; i < bytes.length; i += CH) {
    s += String.fromCharCode.apply(null, bytes.subarray(i, i + CH));
  }
  return btoa(s);
}

function sniffMime(bytes) {
  if (bytes[0] === 0x89 && bytes[1] === 0x50) return 'image/png';
  if (bytes[0] === 0xff && bytes[1] === 0xd8) return 'image/jpeg';
  if (bytes[0] === 0x52 && bytes[1] === 0x49) return 'image/webp';
  return 'image/png';
}

function isQuotaError(e) {
  const m = String(e?.message || e || '').toLowerCase();
  return /neuron|daily free allocation|4006|quota|exceeded|rate limit|too many requests|429/.test(m);
}

async function toBytes(out) {
  if (!out) throw new Error('empty image');
  if (typeof out === 'object' && typeof out.image === 'string') {
    const bin = atob(out.image);
    const u = new Uint8Array(bin.length);
    for (let i = 0; i < bin.length; i++) u[i] = bin.charCodeAt(i);
    return u;
  }
  if (out instanceof Uint8Array) return out;
  if (out instanceof ArrayBuffer) return new Uint8Array(out);
  if (typeof out.getReader === 'function') {
    return new Uint8Array(await new Response(out).arrayBuffer());
  }
  throw new Error('unknown image output');
}

async function runFlux(env, prompt) {
  const out = await env.AI.run(FLUX, { prompt: prompt.slice(0, 2000), steps: 5 });
  const bytes = await toBytes(out);
  if (bytes.length < 1000) throw new Error('image too small');
  return bytes;
}

async function runSdxl(env, prompt, aspect) {
  const { w, h } = aspectSize(aspect);
  const out = await env.AI.run(SDXL_LIGHTNING, {
    prompt: prompt.slice(0, 1500),
    negative_prompt: NEG,
    width: w,
    height: h,
    num_steps: 4,
  });
  const bytes = await toBytes(out);
  if (bytes.length < 1000) throw new Error('image too small');
  return bytes;
}

// AI Horde: free, community GPUs, uses a queue. Safe-for-work only.
async function runHorde(env, prompt, aspect, send, isAlive, src) {
  const key = env.AI_HORDE_API_KEY || '0000000000'; // 0000000000 = anonymous (slowest queue)
  const w = aspect === 'wide' ? 768 : aspect === 'tall' ? 512 : 512;
  const h = aspect === 'wide' ? 512 : aspect === 'tall' ? 768 : 512;

  const base = {
    prompt: prompt.slice(0, 1000) + ' ### ' + NEG,
    params: { sampler_name: 'k_euler_a', cfg_scale: 6.5, width: w, height: h, steps: 28, n: 1 },
    nsfw: false,
    censor_nsfw: true,
    r2: true,
    shared: false,
    slow_workers: true,
  };

  if (src) {
    // photo edit on the free community GPUs
    base.source_image = src.b64;
    base.source_processing = 'img2img';
    base.params.denoising_strength = src.strength;
    base.params.steps = 25;
  }

  const headers = { 'Content-Type': 'application/json', apikey: key, 'Client-Agent': 'zara-app:1:srehub' };
  const preferred = ['Deliberate', 'DreamShaper', 'AlbedoBase XL (SDXL)', 'stable_diffusion'];

  let id = null;
  for (const body of [{ ...base, models: preferred }, base]) {
    const r = await fetch(HORDE + '/generate/async', {
      method: 'POST',
      headers,
      body: JSON.stringify(body),
      signal: timeoutSignal(15000),
    });
    if (r.status === 429) throw new Error('horde 429 rate limit');
    if (r.status === 402) throw new Error('horde kudos quota exceeded');
    if (r.ok || r.status === 202) {
      const j = await r.json();
      if (j && j.id) {
        id = j.id;
        break;
      }
    }
  }
  if (!id) throw new Error('horde rejected the request');

  const cancel = async () => {
    try {
      await fetch(HORDE + '/generate/status/' + id, { method: 'DELETE', headers, signal: timeoutSignal(5000) });
    } catch (_) {}
  };

  const t0 = Date.now();
  let polls = 0;

  while (polls < 30) {
    // 30 checks x 3s = 90s maximum wait (stays inside the free-plan subrequest limit)
    await new Promise((r) => setTimeout(r, 3000));
    polls++;

    if (!isAlive()) {
      await cancel();
      throw new Error('cancelled');
    }

    const r = await fetch(HORDE + '/generate/check/' + id, { headers, signal: timeoutSignal(10000) });
    if (!r.ok) continue;
    const c = await r.json();

    if (c.faulted) throw new Error('horde job faulted');

    if (c.done || c.finished >= 1) break;

    if (c.queue_position > 0) {
      await send({ e: 'status', s: 'queued', pos: c.queue_position });
    } else {
      await send({ e: 'status', s: 'generating', provider: 'horde' });
    }

    if (Date.now() - t0 > 95000) break;
  }

  const r = await fetch(HORDE + '/generate/status/' + id, { headers, signal: timeoutSignal(15000) });
  if (!r.ok) {
    await cancel();
    throw new Error('horde status ' + r.status);
  }
  const s = await r.json();
  const g = s.generations?.[0];

  if (!g || !g.img) {
    await cancel();
    throw new Error('horde timeout: the free queue is busy');
  }
  if (g.censored) throw new Error('horde censored');

  if (/^https?:\/\//.test(g.img)) {
    const ir = await fetch(g.img, { signal: timeoutSignal(20000) });
    if (!ir.ok) throw new Error('horde image fetch ' + ir.status);
    return new Uint8Array(await ir.arrayBuffer());
  }

  const bin = atob(g.img);
  const u = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) u[i] = bin.charCodeAt(i);
  return u;
}

// Photo editing (free): Stable Diffusion 1.5 image-to-image. It re-imagines the photo guided by the text.
// Low strength keeps the photo almost the same (style / realism changes); high strength changes more.
// Photo editing models, tried in order. If one is busy, not allowed on this account, or fails, the next is used.
const EDIT_MODELS = [
  ['SDXL-Lightning (photo edit)', SDXL_LIGHTNING, { num_steps: 4 }],
  ['Stable Diffusion XL (photo edit)', '@cf/stabilityai/stable-diffusion-xl-base-1.0', { num_steps: 20, guidance: 7.5 }],
  ['Stable Diffusion 1.5 (photo edit)', IMG2IMG, { num_steps: 20, guidance: 7.5 }],
  ['DreamShaper (photo edit)', '@cf/lykon/dreamshaper-8-lcm', { num_steps: 8 }],
];

async function runEditModel(env, model, extra, srcB64, prompt, strength) {
  const bin = atob(srcB64);
  const arr = new Array(bin.length);
  for (let i = 0; i < bin.length; i++) arr[i] = bin.charCodeAt(i);

  const p = prompt.slice(0, 1000);
  const variants = [
    { prompt: p, negative_prompt: NEG, image_b64: srcB64, strength, ...extra },
    { prompt: p, negative_prompt: NEG, image: arr, strength, ...extra },
  ];

  let lastErr = null;
  for (const input of variants) {
    try {
      const out = await env.AI.run(model, input);
      const bytes = await toBytes(out);
      if (bytes.length < 1000) throw new Error('image too small');
      return bytes;
    } catch (e) {
      if (isQuotaError(e)) throw e;
      lastErr = e;
    }
  }
  throw lastErr || new Error('edit failed');
}

const IMG_SYSTEM = [
  'You write prompts for a text-to-image model (FLUX).',
  'Turn the user\'s request into ONE detailed English prompt: subject, setting, style, lighting, colours, composition.',
  'If the user wants text inside the image, keep that text exactly as written. Keep it under 120 words.',
  'The image must be safe for all ages: never add nudity, sexual content, gore or real private people.',
  'Output ONLY the prompt, no quotes, no explanation.',
].join(' ');

export async function handleImage(request, env, user) {
  let data;
  try {
    data = await request.json();
  } catch (_) {
    return bad('Bad request.');
  }

  const raw = typeof data.prompt === 'string' ? data.prompt.trim().slice(0, 1500) : '';
  const aspect = ['wide', 'tall', 'square'].includes(data.aspect) ? data.aspect : 'square';

  if (!raw) return bad('Describe the image you want.');

  const srcB64 =
    typeof data.image_b64 === 'string' && data.image_b64.length > 500 && data.image_b64.length < 2500000
      ? data.image_b64.replace(/^data:[^,]*,/, '')
      : '';
  const strength = Math.min(0.9, Math.max(0.2, Number(data.strength) || 0.55));

  if (!env.AI && !env.AI_HORDE_API_KEY) {
    return bad('No free image provider is configured on the server.', 500);
  }

  return ndjson(async (send, isAlive) => {
    await send({ e: 'status', s: 'preparing' });

    if (BLOCKED.test(raw)) {
      await send({
        e: 'error',
        code: 'blocked',
        msg: 'Zara only creates images that are safe for everyone. Please describe a different image.',
      });
      return;
    }

    // 1) Prepare a good prompt (falls back to the user's own words).
    let prompt = raw;
    if (!srcB64) try {
      const p = (await llmText(env, IMG_SYSTEM, raw, { maxTokens: 300, timeout: 7000 })).trim().replace(/^["']|["']$/g, '');
      if (p.length > 10 && !BLOCKED.test(p)) prompt = p.slice(0, 1800);
    } catch (_) {}

    if (data.no_text === true && !srcB64) {
      prompt = (prompt + ', no text, no letters, no words, no writing, no watermark, empty clean space at top and bottom').slice(0, 1900);
    }

    if (!isAlive()) return;

    const tried = [];
    let bytes = null;
    let model = '';
    let quotaHits = 0;
    let lastErr = '';

    const steps = [];
    if (srcB64) {
      if (env.AI) {
        for (const [name, model, extra] of EDIT_MODELS) {
          steps.push([name, 'edit', () => runEditModel(env, model, extra, srcB64, prompt, strength)]);
        }
      }
      steps.push([
        'AI Horde (photo edit)',
        'horde',
        () => runHorde(env, prompt, aspect, send, isAlive, { b64: srcB64, strength }),
      ]);
    } else if (env.AI) {
      steps.push(['FLUX.1 schnell', 'flux', () => runFlux(env, prompt)]);
      steps.push(['SDXL Lightning', 'sdxl', () => runSdxl(env, prompt, aspect)]);
    }
    if (!srcB64) steps.push(['AI Horde', 'horde', () => runHorde(env, prompt, aspect, send, isAlive, null)]);

    for (const [name, tag, fn] of steps) {
      if (!isAlive()) return;

      await send({ e: 'status', s: 'generating', provider: tag, model: name });

      try {
        bytes = await fn();
        model = name;
        break;
      } catch (e) {
        if (String(e?.message) === 'cancelled') return;
        if (isQuotaError(e)) quotaHits++;
        lastErr = String(e?.message || e || '').slice(0, 200);
        tried.push(name);
      }
    }

    if (!bytes) {
      if (quotaHits >= Math.max(1, tried.length - 1)) {
        await send({
          e: 'error',
          code: 'quota',
          msg: 'The free image quota is used up for now. It resets daily (about 00:00 UTC). Please try again later.',
        });
      } else if (srcB64) {
        await send({
          e: 'error',
          code: 'failed',
          msg: 'The photo edit could not be completed' + (lastErr ? ' (' + lastErr + ')' : '') + '. Please try a different photo or wording.',
        });
      } else {
        await send({
          e: 'error',
          code: 'failed',
          msg: 'The free image services are busy right now. Please try again in a minute.',
        });
      }
      return;
    }

    await send({ e: 'status', s: 'finalizing' });

    await send({
      e: 'image',
      mime: sniffMime(bytes),
      b64: b64FromBytes(bytes),
      prompt,
      model,
    });
  });
}

// =====================================================================
// FILE PLAN (content only; the phone builds the real files)
// =====================================================================

const FILE_SYSTEM = `You are the content engine of the Zara app. The phone builds the real files from your JSON, so you only write content.
Return ONLY one JSON object, no markdown fences, no commentary:
{
 "title": "short title",
 "language": "en" | "hi" | "bn",
 "summary": "one short sentence telling the user what was created",
 "files": [ FILE, ... ]
}
FILE is one of:
 {"name":"report.pdf","type":"document","blocks":[BLOCK,...]}      // name ends with .pdf .docx .txt or .rtf
 {"name":"data.xlsx","type":"sheet","sheets":[{"name":"Sheet1","rows":[["Header","Header"],["a",1]]}]}   // .xlsx or .csv (csv uses the first sheet)
 {"name":"deck.pptx","type":"slides","slides":[{"title":"Slide title","bullets":["point","point"],"notes":"optional"}]}
 {"name":"main.py","type":"code","content":"full source code"}      // .py .js .html .css .json .xml .dart .java .c .cpp .php
 {"name":"website.zip","type":"zip","files":[{"path":"my-site/index.html","content":"..."},{"path":"my-site/style.css","content":"..."}]}
BLOCK is one of: {"t":"h1","text":""} {"t":"h2","text":""} {"t":"h3","text":""} {"t":"p","text":""} {"t":"ul","items":["",""]} {"t":"ol","items":["",""]} {"t":"table","rows":[["h1","h2"],["a","b"]]} {"t":"quote","text":""}
RULES:
- Language: write the file content in ENGLISH unless the user's request explicitly asks for Hindi or Bengali (then use that language, with its own script). Do not choose the language from the language the user chatted in.
- If the user asks for several formats of the same document (for example PDF and DOCX), return one FILE per format with the same content.
- A complete website/project means several code files plus ONE zip containing them in a clean folder (index.html, style.css, script.js, ...). Code must be complete and working, never a placeholder.
- Use sensible file names (letters, digits, dash, underscore). Use the extension the user asked for.
- Real, useful, well-structured content. No placeholder text like "lorem ipsum" or "TODO".
- Plain text in strings only (no markdown symbols like ** or #). Escape quotes and newlines correctly so the JSON is valid.
- Never include secrets, passwords or malware.`;

function extractJson(t) {
  let s = String(t || '').trim();
  s = s.replace(/^```(?:json)?\s*/i, '').replace(/\s*```$/i, '');
  try {
    return JSON.parse(s);
  } catch (_) {}
  const a = s.indexOf('{');
  const b = s.lastIndexOf('}');
  if (a >= 0 && b > a) {
    try {
      return JSON.parse(s.slice(a, b + 1));
    } catch (_) {}
  }
  return null;
}

export async function handleFilePlan(request, env, user) {
  let data;
  try {
    data = await request.json();
  } catch (_) {
    return bad('Bad request.');
  }

  const ask = typeof data.request === 'string' ? data.request.trim().slice(0, 4000) : '';
  const context = typeof data.context === 'string' ? data.context.trim().slice(0, 3000) : '';
  if (!ask) return bad('Tell Zara which file to create.');

  return ndjson(async (send, isAlive) => {
    await send({ e: 'status', s: 'preparing' });

    const userMsg = (context ? 'Earlier conversation (for context only):\n' + context + '\n\n' : '') + 'User request:\n' + ask;

    await send({ e: 'status', s: 'generating' });

    let plan = null;
    let lastErr = '';

    // Two tries: the big model first, then a retry (JSON can occasionally be malformed).
    for (let i = 0; i < 2 && !plan; i++) {
      if (!isAlive()) return;
      try {
        const t = await llmText(env, FILE_SYSTEM, userMsg, {
          json: true,
          big: true,
          maxTokens: 14000,
          timeout: 40000,
          temperature: 0.4,
        });
        const j = extractJson(t);
        if (j && Array.isArray(j.files) && j.files.length) plan = j;
        else lastErr = 'invalid plan';
      } catch (e) {
        lastErr = String(e?.message || e);
        if (isQuotaError(e)) break;
      }
    }

    if (!plan) {
      await send({
        e: 'error',
        code: isQuotaError(lastErr) ? 'quota' : 'failed',
        msg: isQuotaError(lastErr)
          ? 'The free AI quota is used up for now. Please try again later.'
          : 'Zara could not prepare the file content. Please try again.',
      });
      return;
    }

    await send({ e: 'plan', plan });
  });
}


// =====================================================================
// INTENT ROUTER: understands normal Hindi / Hinglish / Bengali / English requests
// =====================================================================

const ROUTE_SYSTEM = `You are the request router of a chat app. Decide what the user wants. The user may write Hindi, Hinglish, Bengali, English, with typos.
Return ONLY JSON: {"action":"chat"|"image"|"image_edit"|"file","prompt":"...","aspect":"square"|"wide"|"tall","strength":0.55}
- "image": the user wants a NEW picture made (photo, poster, logo, wallpaper, banner, illustration, drawing, thumbnail...). Even if they only say "make a poster on this topic" - use the conversation to find the topic.
- "image_edit": the user wants to CHANGE an existing picture (the attached photo, or the last image Zara generated): more realistic, change background, make cartoon, handwritten style, remove/replace something, improve, etc. Only choose it when has_attached_image or has_last_generated_image is true.
- "file": the user wants a downloadable file made (pdf, word, excel, csv, powerpoint, zip, txt, code file, website project).
- "chat": everything else, including questions, explanations, "how to make a poster", describing/reading an attached photo, normal conversation.
IMPORTANT - Bengali / Hindi / other Indian-script text: image models cannot spell these scripts. If the user wants the poster/image in Bengali, Hindi or another non-English language, do NOT put that text inside "prompt". Instead: "prompt" describes only the artwork (end it with "no text, no letters, no writing, empty space at the top and bottom for a title"), and set "overlay":{"headline":"...","subtitle":"...","footer":"..."} with the real text written correctly in that language's own script (short, natural, correctly spelled, e.g. Bengali: "শুভ দুর্গা পূজা"). English text stays inside "prompt" as before and "overlay" is omitted.
For image: "prompt" = one complete English image description. For a poster include the exact headline/subtitle text that must appear, the style and colours, and the topic from the conversation. Never say "the previous image".
For image_edit: "prompt" = English description of what the final picture should look like. "strength" = how much to change (0.3 keep almost same / style or realism, 0.55 normal, 0.8 big change).
"aspect": wide for 16:9 / landscape / banner / desktop wallpaper, tall for 9:16 / phone wallpaper / story, else square.
Never choose image or image_edit for sexual, nude, violent or hateful content - choose chat.
For "chat" and "file", prompt is "".`;

function cleanOverlay(o, action) {
  if (action !== 'image' || !o || typeof o !== 'object') return null;
  const f = (v, n) => (typeof v === 'string' ? v.trim().slice(0, n) : '');
  const out = { headline: f(o.headline, 80), subtitle: f(o.subtitle, 120), footer: f(o.footer, 120) };
  return out.headline || out.subtitle || out.footer ? out : null;
}

export async function handleRoute(request, env) {
  let d;
  try {
    d = await request.json();
  } catch (_) {
    return bad('Bad request.');
  }

  const text = typeof d.text === 'string' ? d.text.trim().slice(0, 1500) : '';
  const fallback = () =>
    new Response(JSON.stringify({ action: 'chat' }), {
      headers: { 'Content-Type': 'application/json; charset=utf-8' },
    });

  if (!text) return fallback();

  const hasImage = d.has_attached_image === true;
  const hasLast = d.has_last_generated_image === true;
  const context = typeof d.context === 'string' ? d.context.slice(0, 2500) : '';

  const user =
    `has_attached_image: ${hasImage}\nhas_last_generated_image: ${hasLast}\n` +
    (context ? `Recent conversation:\n${context}\n\n` : '') +
    `User message:\n${text}`;

  try {
    const out = await llmText(env, ROUTE_SYSTEM, user, { json: true, maxTokens: 500, timeout: 5000, temperature: 0.1 });
    const j = extractJson(out);
    let action = ['chat', 'image', 'image_edit', 'file'].includes(j?.action) ? j.action : 'chat';

    if (action === 'image_edit' && !hasImage && !hasLast) action = 'image';
    const prompt = typeof j?.prompt === 'string' ? j.prompt.trim().slice(0, 1500) : '';
    if ((action === 'image' || action === 'image_edit') && !prompt) action = 'chat';
    if ((action === 'image' || action === 'image_edit') && BLOCKED.test(prompt + ' ' + text)) action = 'chat';

    return new Response(
      JSON.stringify({
        action,
        prompt: action === 'image' || action === 'image_edit' ? prompt : '',
        aspect: ['wide', 'tall', 'square'].includes(j?.aspect) ? j.aspect : 'square',
        overlay: cleanOverlay(j?.overlay, action),
        strength: Math.min(0.9, Math.max(0.2, Number(j?.strength) || 0.55)),
      }),
      { headers: { 'Content-Type': 'application/json; charset=utf-8' } },
    );
  } catch (_) {
    return fallback();
  }
}

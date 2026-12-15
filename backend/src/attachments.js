// Zara attachment engine (Cloudflare Worker module).
//
// What this file does:
//  1. Verifies the Supabase login token (JWT) of the user.
//  2. Downloads the user's own file from the PRIVATE Supabase Storage bucket
//     (the user's token is forwarded, so Storage RLS also enforces ownership).
//  3. Checks the real file content (magic bytes), not only the file name.
//  4. Reads text / code / DOCX / XLSX / PPTX / ZIP safely (nothing is ever executed).
//  5. Sends images, PDF, audio and video to the Gemini Files API so Gemini can
//     really look at / listen to them.
//
// No new secret is needed. It reuses GEMINI_API_KEY that already exists.

const SUPABASE_URL_DEFAULT = 'https://cyzfzxatpddnwuczqbpc.supabase.co';
// This is the PUBLISHABLE key (already public inside the Flutter app). It is not a secret.
const SUPABASE_KEY_DEFAULT = 'sb_publishable_j7vRrPYDq47IMtOeWu1BVw_nBQFArzG';

const BUCKET = 'zara-memory-files';
const PREFIX = 'chat-attachments';

const GEMINI_UPLOAD = 'https://generativelanguage.googleapis.com/upload/v1beta/files';
const GEMINI_V1 = 'https://generativelanguage.googleapis.com/v1beta/';

const MB = 1024 * 1024;

export const LIMITS = {
  file: 50 * MB, // one file
  zipIn: 25 * MB, // a ZIP / DOCX / XLSX / PPTX that we open in memory
  textBytes: 2 * MB, // bytes read from one plain text file
  textChars: 200000, // characters of one document sent to the AI
  zipText: 250000, // characters of text taken from one ZIP in total
  zipFileChars: 40000, // characters taken from one file inside a ZIP
  zipExtract: 24 * MB, // total bytes decompressed from one ZIP
  zipEntries: 5000, // entries examined in one ZIP
  zipList: 400, // entries listed to the AI
  zipImages: 6,
  zipPdfs: 3,
  zipDocs: 5,
  totalChars: 450000, // attachment text sent to the AI in one chat request
  itemsPerCall: 6,
};

class AttErr extends Error {
  constructor(status, message) {
    super(message);
    this.status = status; // 'failed' (can retry) or 'unsupported' (permanent)
  }
}

const enc = new TextEncoder();

// ---------- login check ----------
const userCache = new Map();

export async function authUser(request, env) {
  const m = /^Bearer\s+(.+)$/i.exec(request.headers.get('authorization') || '');
  if (!m) return null;

  const token = m[1].trim();
  const hit = userCache.get(token);
  if (hit && hit.exp > Date.now()) return hit.user;

  const base = env.SUPABASE_URL || SUPABASE_URL_DEFAULT;
  const key = env.SUPABASE_PUBLISHABLE_KEY || SUPABASE_KEY_DEFAULT;

  try {
    const r = await fetch(base + '/auth/v1/user', {
      headers: { apikey: key, Authorization: 'Bearer ' + token },
      signal: AbortSignal.timeout(7000),
    });
    if (!r.ok) return null;

    const u = await r.json();
    if (!u || typeof u.id !== 'string' || !u.id) return null;

    const user = { id: u.id, token, base, key };
    if (userCache.size > 200) userCache.clear();
    userCache.set(token, { user, exp: Date.now() + 60000 });
    return user;
  } catch (_) {
    return null;
  }
}

function ownsPath(path, uid) {
  return (
    typeof path === 'string' &&
    path.length < 300 &&
    path.startsWith(`${PREFIX}/${uid}/`) &&
    !path.includes('..') &&
    /^[A-Za-z0-9_\-./]+$/.test(path)
  );
}

// ---------- small helpers ----------
function concat(chunks, total) {
  let n = total;
  if (n === undefined) {
    n = 0;
    for (const c of chunks) n += c.length;
  }
  const out = new Uint8Array(n);
  let o = 0;
  for (const c of chunks) {
    out.set(c, o);
    o += c.length;
  }
  return out;
}

function extOf(name) {
  const i = String(name).lastIndexOf('.');
  return i < 0 ? '' : String(name).slice(i + 1).toLowerCase();
}

function human(n) {
  if (n >= MB) return (n / MB).toFixed(1) + ' MB';
  if (n >= 1024) return Math.round(n / 1024) + ' KB';
  return n + ' B';
}

function entities(s) {
  return s.replace(/&(#x[0-9a-f]+|#\d+|amp|lt|gt|quot|apos);/gi, (m, g) => {
    const k = g.toLowerCase();
    if (k === 'amp') return '&';
    if (k === 'lt') return '<';
    if (k === 'gt') return '>';
    if (k === 'quot') return '"';
    if (k === 'apos') return "'";
    try {
      return String.fromCodePoint(k[1] === 'x' ? parseInt(k.slice(2), 16) : parseInt(k.slice(1), 10));
    } catch (_) {
      return '';
    }
  });
}

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

async function readAll(stream, cap, allowTruncate) {
  const reader = stream.getReader();
  const chunks = [];
  let n = 0;
  let truncated = false;

  while (true) {
    const { done, value } = await reader.read();
    if (done) break;

    if (n + value.length > cap) {
      if (!allowTruncate) {
        await reader.cancel().catch(() => {});
        throw new AttErr('unsupported', 'This file is larger than the safe reading limit (' + human(cap) + ').');
      }
      chunks.push(value.subarray(0, cap - n));
      n = cap;
      truncated = true;
      await reader.cancel().catch(() => {});
      break;
    }

    chunks.push(value);
    n += value.length;
  }

  return { bytes: concat(chunks, n), truncated };
}

// ---------- real content check (magic bytes) ----------
function ascii(h, a, b) {
  let s = '';
  for (let i = a; i < b && i < h.length; i++) s += String.fromCharCode(h[i]);
  return s;
}

function sniff(h) {
  if (h.length < 4) return null;

  if (h[0] === 0x89 && ascii(h, 1, 4) === 'PNG') return { kind: 'image', mime: 'image/png' };
  if (h[0] === 0xff && h[1] === 0xd8 && h[2] === 0xff) return { kind: 'image', mime: 'image/jpeg' };
  if (ascii(h, 0, 4) === 'RIFF' && ascii(h, 8, 12) === 'WEBP') return { kind: 'image', mime: 'image/webp' };
  if (ascii(h, 0, 4) === 'GIF8') {
    return { kind: 'unsupported', reason: 'GIF images are not supported by the image model. Please use PNG, JPG, WEBP or HEIC.' };
  }
  if (ascii(h, 0, 4) === '%PDF') return { kind: 'pdf', mime: 'application/pdf' };
  if (ascii(h, 0, 4) === 'RIFF' && ascii(h, 8, 12) === 'WAVE') return { kind: 'audio', mime: 'audio/wav' };
  if (ascii(h, 0, 4) === 'RIFF' && ascii(h, 8, 12) === 'AVI ') return { kind: 'video', mime: 'video/avi' };
  if (ascii(h, 0, 4) === 'fLaC') return { kind: 'audio', mime: 'audio/flac' };
  if (ascii(h, 0, 4) === 'OggS') return { kind: 'audio', mime: 'audio/ogg' };

  if (ascii(h, 4, 8) === 'ftyp') {
    const brand = ascii(h, 8, 12);
    if (['heic', 'heix', 'hevc', 'hevx', 'heim', 'heis', 'mif1', 'msf1'].includes(brand)) {
      return { kind: 'image', mime: 'image/heic' };
    }
    if (brand === 'qt  ') return { kind: 'video', mime: 'video/mov' };
    if (brand === 'M4A ' || brand === 'M4B ') return { kind: 'audio', mime: 'audio/mp4' };
    if (brand.startsWith('3gp')) return { kind: 'video', mime: 'video/3gpp' };
    return { kind: 'video', mime: 'video/mp4' };
  }

  if (h[0] === 0x1a && h[1] === 0x45 && h[2] === 0xdf && h[3] === 0xa3) {
    const s = ascii(h, 0, Math.min(h.length, 64));
    if (s.includes('webm')) return { kind: 'video', mime: 'video/webm' };
    return {
      kind: 'unsupported',
      reason: 'MKV (Matroska) video is not supported by the video model. Please convert it to MP4 or WEBM.',
    };
  }

  if (h[0] === 0x30 && h[1] === 0x26 && h[2] === 0xb2 && h[3] === 0x75) return { kind: 'video', mime: 'video/wmv' };
  if (ascii(h, 0, 3) === 'ID3') return { kind: 'audio', mime: 'audio/mp3' };
  if (h[0] === 0xff && (h[1] & 0xf6) === 0xf0) return { kind: 'audio', mime: 'audio/aac' };
  if (h[0] === 0xff && (h[1] & 0xe0) === 0xe0) return { kind: 'audio', mime: 'audio/mp3' };

  if (h[0] === 0x50 && h[1] === 0x4b && (h[2] === 3 || h[2] === 5 || h[2] === 7)) return { kind: 'zip' };

  if (h[0] === 0xd0 && h[1] === 0xcf && h[2] === 0x11 && h[3] === 0xe0) {
    return {
      kind: 'unsupported',
      reason: 'Old binary Office files (.doc, .xls, .ppt) cannot be read reliably. Please save the file as DOCX, XLSX, PPTX or PDF and attach it again.',
    };
  }
  if (ascii(h, 0, 4) === 'Rar!') return { kind: 'unsupported', reason: 'RAR archives are not supported. Please use ZIP.' };
  if (h[0] === 0x37 && h[1] === 0x7a && h[2] === 0xbc && h[3] === 0xaf) {
    return { kind: 'unsupported', reason: '7z archives are not supported. Please use ZIP.' };
  }
  if (h[0] === 0x1f && h[1] === 0x8b) return { kind: 'unsupported', reason: 'GZ/TAR archives are not supported. Please use ZIP.' };
  if (h[0] === 0x4d && h[1] === 0x5a) return { kind: 'unsupported', reason: 'Executable programs are never opened or run.' };
  if (h[0] === 0x7f && ascii(h, 1, 4) === 'ELF') return { kind: 'unsupported', reason: 'Executable programs are never opened or run.' };

  return null;
}

const TEXT_EXT = new Set([
  'txt', 'md', 'markdown', 'csv', 'tsv', 'json', 'jsonl', 'xml', 'yaml', 'yml', 'toml', 'ini', 'cfg', 'conf', 'env', 'log',
  'html', 'htm', 'css', 'scss', 'less', 'js', 'mjs', 'cjs', 'jsx', 'ts', 'tsx', 'vue', 'svelte', 'dart', 'py', 'java', 'kt', 'kts',
  'c', 'h', 'cpp', 'cc', 'hpp', 'cs', 'php', 'rb', 'go', 'rs', 'swift', 'm', 'scala', 'lua', 'r', 'pl', 'sql', 'sh', 'bash', 'zsh',
  'bat', 'ps1', 'gradle', 'properties', 'plist', 'svg', 'tex', 'srt', 'vtt', 'rst', 'proto', 'graphql', 'lock', 'gitignore',
  'dockerfile', 'makefile', 'cmake', 'tf', 'ipynb',
]);

const TEXT_NAMES = new Set(['dockerfile', 'makefile', 'readme', 'license', 'procfile', 'gemfile', 'rakefile']);

function textLike(name) {
  const base = String(name).split('/').pop().toLowerCase();
  return TEXT_EXT.has(extOf(base)) || TEXT_NAMES.has(base);
}

function decodeText(bytes) {
  let b = bytes;
  let label = 'utf-8';

  if (b.length >= 2 && b[0] === 0xff && b[1] === 0xfe) {
    label = 'utf-16le';
    b = b.subarray(2);
  } else if (b.length >= 2 && b[0] === 0xfe && b[1] === 0xff) {
    label = 'utf-16be';
    b = b.subarray(2);
  } else if (b.length >= 3 && b[0] === 0xef && b[1] === 0xbb && b[2] === 0xbf) {
    b = b.subarray(3);
  }

  if (label === 'utf-8') {
    const probe = b.subarray(0, 8000);
    if (probe.includes(0)) return null; // binary data
  }

  const s = new TextDecoder(label).decode(b);

  if (label === 'utf-8') {
    const lim = Math.min(s.length, 20000);
    let bad = 0;
    for (let i = 0; i < lim; i++) if (s.charCodeAt(i) === 0xfffd) bad++;
    if (lim && bad > lim * 0.02) return null;
  }

  return s;
}

// ---------- ZIP reader (no dependencies, never executes anything) ----------
function unsafeName(n) {
  return n.startsWith('/') || n.includes('\\') || n.includes('\0') || /^[A-Za-z]:/.test(n) || /(^|\/)\.\.(\/|$)/.test(n);
}

function zipOpen(buf) {
  const dv = new DataView(buf.buffer, buf.byteOffset, buf.byteLength);

  let eocd = -1;
  for (let i = buf.length - 22; i >= Math.max(0, buf.length - 22 - 65535); i--) {
    if (dv.getUint32(i, true) === 0x06054b50) {
      eocd = i;
      break;
    }
  }
  if (eocd < 0) throw new AttErr('unsupported', 'This is not a valid ZIP file (the file directory was not found).');

  const total = dv.getUint16(eocd + 10, true);
  const cdSize = dv.getUint32(eocd + 12, true);
  let off = dv.getUint32(eocd + 16, true);

  if (off === 0xffffffff || total === 0xffff) throw new AttErr('unsupported', 'ZIP64 (very large) archives are not supported.');
  if (off + cdSize > buf.length) throw new AttErr('unsupported', 'The ZIP file is damaged or incomplete.');

  const entries = [];
  const utf8 = new TextDecoder('utf-8');

  for (let i = 0; i < total && i < LIMITS.zipEntries; i++) {
    if (off + 46 > buf.length || dv.getUint32(off, true) !== 0x02014b50) break;

    const flags = dv.getUint16(off + 8, true);
    const method = dv.getUint16(off + 10, true);
    const csize = dv.getUint32(off + 20, true);
    const usize = dv.getUint32(off + 24, true);
    const nl = dv.getUint16(off + 28, true);
    const el = dv.getUint16(off + 30, true);
    const cl = dv.getUint16(off + 32, true);
    const lo = dv.getUint32(off + 42, true);
    const name = utf8.decode(buf.subarray(off + 46, off + 46 + nl));

    entries.push({ name, flags, method, csize, usize, lo, dir: name.endsWith('/') });
    off += 46 + nl + el + cl;
  }

  return { entries, total, truncated: total > entries.length };
}

async function inflateRaw(data, cap) {
  const ds = new DecompressionStream('deflate-raw');
  const w = ds.writable.getWriter();
  w.write(data).catch(() => {});
  w.close().catch(() => {});

  const reader = ds.readable.getReader();
  const chunks = [];
  let n = 0;

  while (true) {
    const { done, value } = await reader.read();
    if (done) break;

    n += value.length;
    if (n > cap) {
      await reader.cancel().catch(() => {});
      throw new AttErr('unsupported', 'A file inside the archive expands beyond the safe size limit.');
    }
    chunks.push(value);
  }

  return concat(chunks, n);
}

async function zipRead(buf, e, cap) {
  if (e.flags & 1) throw new AttErr('unsupported', 'Encrypted entries cannot be read.');
  if (e.usize > cap) throw new AttErr('unsupported', 'Entry is larger than the safe size limit.');

  const dv = new DataView(buf.buffer, buf.byteOffset, buf.byteLength);
  const lo = e.lo;

  if (lo + 30 > buf.length || dv.getUint32(lo, true) !== 0x04034b50) {
    throw new AttErr('unsupported', 'The ZIP file is damaged.');
  }

  const start = lo + 30 + dv.getUint16(lo + 26, true) + dv.getUint16(lo + 28, true);
  const end = start + e.csize;
  if (end > buf.length) throw new AttErr('unsupported', 'The ZIP file is damaged.');

  const data = buf.subarray(start, end);
  if (e.method === 0) return data;
  if (e.method === 8) return inflateRaw(data, cap);

  throw new AttErr('unsupported', 'Unsupported ZIP compression method.');
}

// ---------- Office files ----------
async function docxText(buf) {
  const z = zipOpen(buf);
  const e = z.entries.find((x) => x.name === 'word/document.xml');
  if (!e) throw new AttErr('unsupported', 'This does not look like a valid DOCX file.');

  const xml = new TextDecoder().decode(await zipRead(buf, e, 30 * MB));

  const t = xml
    .replace(/<w:instrText[^>]*>[\s\S]*?<\/w:instrText>/g, '')
    .replace(/<w:tab\s*\/>/g, '\t')
    .replace(/<w:(?:br|cr)\b[^>]*\/>/g, '\n')
    .replace(/<\/w:p>/g, '\n')
    .replace(/<\/w:tc>/g, '\t')
    .replace(/<[^>]+>/g, '');

  return entities(t).replace(/[ \t]+\n/g, '\n').replace(/\n{3,}/g, '\n\n').trim();
}

async function xlsxText(buf, maxChars) {
  const z = zipOpen(buf);
  const find = (n) => z.entries.find((x) => x.name === n);

  const shared = [];
  const ss = find('xl/sharedStrings.xml');
  if (ss) {
    const xml = new TextDecoder().decode(await zipRead(buf, ss, 30 * MB));
    for (const si of xml.split(/<si[ >]/).slice(1)) {
      let s = '';
      for (const m of si.matchAll(/<t[^>]*>([\s\S]*?)<\/t>/g)) s += m[1];
      shared.push(entities(s));
    }
  }

  const names = [];
  const wb = find('xl/workbook.xml');
  if (wb) {
    const xml = new TextDecoder().decode(await zipRead(buf, wb, 5 * MB));
    for (const m of xml.matchAll(/<sheet\b[^>]*\bname="([^"]*)"/g)) names.push(entities(m[1]));
  }

  const sheets = z.entries
    .map((x) => ({ x, m: /^xl\/worksheets\/sheet(\d+)\.xml$/.exec(x.name) }))
    .filter((o) => o.m)
    .sort((a, b) => Number(a.m[1]) - Number(b.m[1]));

  if (!sheets.length) throw new AttErr('unsupported', 'This does not look like a valid XLSX file.');

  let out = '';
  let truncated = false;

  for (let si = 0; si < sheets.length; si++) {
    const xml = new TextDecoder().decode(await zipRead(buf, sheets[si].x, 40 * MB));
    out += `--- Sheet ${si + 1}${names[si] ? ': ' + names[si] : ''} ---\n`;

    let rows = 0;
    for (const rm of xml.matchAll(/<row\b[^>]*>([\s\S]*?)<\/row>/g)) {
      const cells = [];
      for (const cm of rm[1].matchAll(/<c\b([^>]*?)(?:\/>|>([\s\S]*?)<\/c>)/g)) {
        const attrs = cm[1] || '';
        const inner = cm[2] || '';
        const type = (/\bt="([^"]*)"/.exec(attrs) || [])[1];
        let val = '';

        if (type === 'inlineStr') {
          for (const m of inner.matchAll(/<t[^>]*>([\s\S]*?)<\/t>/g)) val += entities(m[1]);
        } else {
          const v = /<v>([\s\S]*?)<\/v>/.exec(inner);
          if (v) val = type === 's' ? shared[Number(v[1])] ?? '' : entities(v[1]);
        }
        cells.push(val);
      }

      while (cells.length && cells[cells.length - 1] === '') cells.pop();
      if (!cells.length) continue;

      out += cells.join('\t') + '\n';
      rows++;

      if (rows >= 3000 || out.length > maxChars) {
        truncated = true;
        break;
      }
    }

    if (out.length > maxChars) {
      truncated = true;
      break;
    }
  }

  return { text: out.trim(), truncated };
}

async function pptxText(buf) {
  const z = zipOpen(buf);

  const slides = z.entries
    .map((x) => ({ x, m: /^ppt\/slides\/slide(\d+)\.xml$/.exec(x.name) }))
    .filter((o) => o.m)
    .sort((a, b) => Number(a.m[1]) - Number(b.m[1]));

  if (!slides.length) throw new AttErr('unsupported', 'This does not look like a valid PPTX file.');

  let out = '';
  for (const s of slides) {
    const xml = new TextDecoder().decode(await zipRead(buf, s.x, 10 * MB));
    const t = entities(xml.replace(/<\/a:p>/g, '\n').replace(/<[^>]+>/g, '')).replace(/\n{2,}/g, '\n').trim();
    out += `--- Slide ${s.m[1]} ---\n${t}\n`;
  }

  return out.trim();
}

// ---------- Storage download (private bucket, user's own token) ----------
async function openObject(user, path) {
  const r = await fetch(`${user.base}/storage/v1/object/authenticated/${BUCKET}/${path}`, {
    headers: { apikey: user.key, Authorization: 'Bearer ' + user.token },
    signal: AbortSignal.timeout(60000),
  });

  if (!r.ok) {
    try {
      await r.body?.cancel();
    } catch (_) {}

    if (r.status === 404 || r.status === 400) {
      throw new AttErr('failed', 'The uploaded file was not found in storage. Please attach it again.');
    }
    if (r.status === 401 || r.status === 403) {
      throw new AttErr('failed', 'Storage refused access to this file. Check the Storage policies (SQL) and sign in again.');
    }
    throw new AttErr('failed', 'Could not read the file from storage (' + r.status + ').');
  }

  let size = Number(r.headers.get('content-length')) || 0;
  const reader = r.body.getReader();
  const first = [];
  let n = 0;

  while (n < 64) {
    const { done, value } = await reader.read();
    if (done) break;
    first.push(value);
    n += value.length;
  }

  const head = concat(first, n);
  if (!size && n === 0) throw new AttErr('unsupported', 'The file is empty.');

  const stream = new ReadableStream({
    start(c) {
      for (const ch of first) c.enqueue(ch);
    },
    async pull(c) {
      const { done, value } = await reader.read();
      if (done) c.close();
      else c.enqueue(value);
    },
    cancel() {
      return reader.cancel();
    },
  });

  return { size, head, stream };
}

// ---------- Gemini Files API ----------
async function geminiUpload(env, source, size, mime, name) {
  const key = env.GEMINI_API_KEY;
  if (!key) throw new AttErr('failed', 'The AI file service is not configured on the server (Gemini key missing).');

  const display = String(name).replace(/[^\w.\- ]/g, '_').slice(0, 100) || 'file';

  const start = await fetch(GEMINI_UPLOAD, {
    method: 'POST',
    headers: {
      'x-goog-api-key': key,
      'X-Goog-Upload-Protocol': 'resumable',
      'X-Goog-Upload-Command': 'start',
      'X-Goog-Upload-Header-Content-Length': String(size),
      'X-Goog-Upload-Header-Content-Type': mime,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({ file: { display_name: display } }),
    signal: AbortSignal.timeout(20000),
  });

  const upUrl = start.headers.get('x-goog-upload-url');
  if (!start.ok || !upUrl) {
    throw new AttErr('failed', 'The AI file service rejected the upload (' + start.status + ').');
  }

  let body;
  if (source instanceof Uint8Array) {
    body = source;
  } else if (typeof FixedLengthStream !== 'undefined') {
    const fl = new FixedLengthStream(size);
    source.pipeTo(fl.writable).catch(() => {});
    body = fl.readable;
  } else {
    body = (await readAll(source, LIMITS.file, false)).bytes;
  }

  const up = await fetch(upUrl, {
    method: 'POST',
    headers: {
      'X-Goog-Upload-Offset': '0',
      'X-Goog-Upload-Command': 'upload, finalize',
    },
    body,
    signal: AbortSignal.timeout(280000),
  });

  if (!up.ok) {
    let msg = '';
    try {
      msg = (await up.text()).slice(0, 120);
    } catch (_) {}
    throw new AttErr('failed', 'The AI file service could not store the file (' + up.status + '). ' + msg);
  }

  let f = (await up.json()).file;
  if (!f || !f.uri) throw new AttErr('failed', 'The AI file service returned an unexpected answer.');

  // Video (and some audio) must finish processing before it can be used.
  for (let i = 0; i < 25 && f.state === 'PROCESSING'; i++) {
    await sleep(3000);
    const g = await fetch(GEMINI_V1 + f.name, {
      headers: { 'x-goog-api-key': key },
      signal: AbortSignal.timeout(15000),
    });
    if (g.ok) f = await g.json();
  }

  if (f.state === 'FAILED') {
    throw new AttErr('unsupported', 'The AI could not decode this file. It may be damaged or use an unsupported codec.');
  }
  if (f.state === 'PROCESSING') {
    throw new AttErr('failed', 'The AI is still processing this file. Please try again in a minute.');
  }

  return { uri: f.uri, mime: f.mimeType || mime, name };
}

// ---------- ZIP / archive analysis ----------
const NOISE = /(^|\/)(node_modules|\.git|\.dart_tool|build|dist|__pycache__|\.gradle|\.idea|Pods|\.next|venv|\.venv)\//;

async function archiveAnalysis(env, buf, name, listOnly) {
  const z = zipOpen(buf);
  const notes = [];
  const files = [];

  if (z.truncated) notes.push(`The archive has ${z.total} entries; only the first ${z.entries.length} were examined.`);

  const lines = [];
  const textCands = [];
  const imgCands = [];
  const pdfCands = [];
  const docCands = [];
  let declared = 0;
  let unsafe = 0;

  for (const e of z.entries) {
    if (e.dir) continue;
    declared += e.usize;

    if (unsafeName(e.name)) {
      unsafe++;
      lines.push({ n: e.name, size: e.usize, tag: 'BLOCKED (unsafe path, ignored)' });
      continue;
    }

    const ext = extOf(e.name);
    let tag = 'not read';

    if (listOnly) tag = 'listed only (program package, never opened)';
    else if (NOISE.test(e.name)) tag = 'skipped (dependency/build folder)';
    else if (e.flags & 1) tag = 'encrypted, not read';
    else if (textLike(e.name)) {
      if (e.usize > 1 * MB) tag = 'text file too large to read (' + human(e.usize) + ')';
      else textCands.push(e);
    } else if (['png', 'jpg', 'jpeg', 'webp'].includes(ext)) imgCands.push(e);
    else if (ext === 'pdf') pdfCands.push(e);
    else if (['docx', 'xlsx', 'pptx'].includes(ext)) docCands.push(e);
    else if (ext === 'zip') tag = 'nested archive, not opened';
    else tag = 'unsupported format, not read';

    lines.push({ n: e.name, size: e.usize, tag, e });
  }

  const fileCount = lines.length;
  let budget = LIMITS.zipExtract;
  let chars = LIMITS.zipText;
  const bodies = [];

  const setTag = (e, tag) => {
    const l = lines.find((x) => x.e === e);
    if (l) l.tag = tag;
  };

  // Text and source code first: shallow paths and small files first.
  textCands.sort((a, b) => a.name.split('/').length - b.name.split('/').length || a.usize - b.usize);

  for (const e of textCands) {
    if (chars <= 0 || budget <= 0) {
      setTag(e, 'not read (reading budget reached)');
      continue;
    }

    try {
      const data = await zipRead(buf, e, Math.min(budget, 1 * MB));
      budget -= data.length;
      const t = decodeText(data);

      if (t === null) {
        setTag(e, 'binary content, not read');
        continue;
      }

      const lim = Math.min(LIMITS.zipFileChars, chars);
      const cut = t.length > lim;
      chars -= Math.min(t.length, lim);
      bodies.push(`===== FILE: ${e.name}${cut ? ` (only the first ${lim} characters)` : ''} =====\n${t.slice(0, lim)}`);
      setTag(e, cut ? 'read (truncated)' : 'read');
    } catch (err) {
      setTag(e, 'not read (' + (err.message || 'error') + ')');
    }
  }

  for (const e of docCands) {
    const idx = docCands.indexOf(e);
    if (idx >= LIMITS.zipDocs || chars <= 0 || budget <= 0) {
      setTag(e, 'not read (limit reached)');
      continue;
    }

    try {
      if (e.usize > LIMITS.zipIn / 5) throw new AttErr('unsupported', 'too large');
      const data = await zipRead(buf, e, Math.min(budget, 5 * MB));
      budget -= data.length;
      const ext = extOf(e.name);

      let t;
      if (ext === 'docx') t = await docxText(data);
      else if (ext === 'pptx') t = await pptxText(data);
      else t = (await xlsxText(data, LIMITS.zipFileChars)).text;

      const lim = Math.min(LIMITS.zipFileChars, chars);
      chars -= Math.min(t.length, lim);
      bodies.push(`===== DOCUMENT: ${e.name}${t.length > lim ? ` (only the first ${lim} characters)` : ''} =====\n${t.slice(0, lim)}`);
      setTag(e, t.length > lim ? 'read (truncated)' : 'read');
    } catch (err) {
      setTag(e, 'not read (' + (err.message || 'error') + ')');
    }
  }

  async function media(list, max, mimeOf, maxBytes, label) {
    let used = 0;
    for (const e of list) {
      if (used >= max) {
        setTag(e, 'not analysed (limit of ' + max + ' ' + label + ' per archive)');
        continue;
      }
      if (e.usize > maxBytes || budget <= 0) {
        setTag(e, 'not analysed (too large)');
        continue;
      }

      try {
        const data = await zipRead(buf, e, Math.min(budget, maxBytes));
        const sn = sniff(data.subarray(0, 64));
        if (!sn || sn.kind === 'unsupported' || (label === 'images' && sn.kind !== 'image') || (label === 'PDFs' && sn.kind !== 'pdf')) {
          setTag(e, 'content does not match its file type, not read');
          continue;
        }

        budget -= data.length;
        const f = await geminiUpload(env, data, data.length, sn.mime, e.name.split('/').pop());
        files.push({ uri: f.uri, mime: f.mime, name: 'From archive: ' + e.name });
        setTag(e, label === 'images' ? 'image sent to AI' : 'PDF sent to AI');
        used++;
      } catch (err) {
        setTag(e, 'not analysed (' + (err.message || 'error') + ')');
      }
    }
  }

  if (!listOnly) {
    await media(imgCands, LIMITS.zipImages, null, 5 * MB, 'images');
    await media(pdfCands, LIMITS.zipPdfs, null, 10 * MB, 'PDFs');
  }

  const shown = lines.slice(0, LIMITS.zipList);
  let text =
    `ARCHIVE: ${name}\nFiles: ${fileCount}${z.truncated ? '+' : ''}, total uncompressed size: ${human(declared)}` +
    (unsafe ? `, blocked unsafe paths: ${unsafe}` : '') +
    `\nNothing in this archive was executed.\n\nFILE LIST:\n` +
    shown.map((l) => `- ${l.n} (${human(l.size)}) [${l.tag}]`).join('\n');

  if (lines.length > shown.length) text += `\n... and ${lines.length - shown.length} more files not listed.`;
  if (bodies.length) text += '\n\nFILE CONTENTS:\n' + bodies.join('\n\n');

  if (listOnly) notes.push('This is a program package (APK/JAR). Only the file names were listed. It was never opened or run.');
  else notes.push('Only supported text, code, documents, images and PDFs inside the archive were read. The [tags] in the file list show exactly what was and was not read.');

  return { text, files, notes };
}

// ---------- one attachment ----------
const GENERIC_NOTE = {
  video: 'Video was analysed by the AI video model: it looks at sampled frames (about one per second) together with the audio track. Very long videos may be only partly covered.',
  audio: 'Audio was analysed by the AI model, which can transcribe and summarise speech. Speaker names are not identified.',
  pdf: 'The PDF was read by the AI model, including scanned pages. PDFs with more than about 1000 pages are only partly read.',
  image: '',
};

const GROUP = {
  image: ['jpg', 'jpeg', 'png', 'webp', 'heic', 'heif'],
  audio: ['mp3', 'wav', 'm4a', 'aac', 'ogg', 'flac'],
  video: ['mp4', 'mov', 'webm', 'avi', 'mpeg', 'mpg', '3gp', 'wmv', 'flv', 'mkv'],
};

export async function processAttachment(env, user, item) {
  const name = String((item && item.name) || 'file').slice(0, 200);
  const path = item && item.path;

  const out = { path, name, kind: 'other', status: 'failed', message: '', text: '', files: [], notes: [] };

  try {
    if (!ownsPath(path, user.id)) throw new AttErr('failed', 'This file does not belong to your account.');

    const ext = extOf(name);
    if (['gif', 'bmp'].includes(ext)) {
      throw new AttErr('unsupported', ext.toUpperCase() + ' images are not supported by the image model. Please use PNG, JPG, WEBP or HEIC.');
    }
    if (['exe', 'dll', 'msi', 'bin', 'so', 'dex', 'class'].includes(ext)) {
      throw new AttErr('unsupported', 'Executable and binary program files are never opened or run.');
    }

    const obj = await openObject(user, path);
    if (obj.size > LIMITS.file) {
      await obj.stream.cancel().catch(() => {});
      throw new AttErr('unsupported', `This file is ${human(obj.size)}. The limit is ${human(LIMITS.file)}.`);
    }

    const sn = sniff(obj.head);

    if (sn && sn.kind === 'unsupported') {
      await obj.stream.cancel().catch(() => {});
      throw new AttErr('unsupported', sn.reason);
    }

    // Does the extension match the real content?
    if (sn && sn.kind !== 'zip') {
      const declared = Object.keys(GROUP).find((g) => GROUP[g].includes(ext)) || (ext === 'pdf' ? 'pdf' : '');
      if (declared && declared !== sn.kind) {
        out.notes.push(`The extension ".${ext}" did not match the real content, which is ${sn.mime}. The real content type was used.`);
      }
    }

    // ---- images, PDF, audio, video: Gemini looks at the real media ----
    if (sn && ['image', 'pdf', 'audio', 'video'].includes(sn.kind)) {
      if (!obj.size) {
        const all = await readAll(obj.stream, LIMITS.file, false);
        const f = await geminiUpload(env, all.bytes, all.bytes.length, sn.mime, name);
        out.files.push(f);
      } else {
        const f = await geminiUpload(env, obj.stream, obj.size, sn.mime, name);
        out.files.push(f);
      }

      out.kind = sn.kind;
      out.status = 'ready';
      if (GENERIC_NOTE[sn.kind]) out.notes.push(GENERIC_NOTE[sn.kind]);
      return finish(out);
    }

    // ---- ZIP family ----
    if (sn && sn.kind === 'zip') {
      if (obj.size > LIMITS.zipIn) {
        await obj.stream.cancel().catch(() => {});
        throw new AttErr('unsupported', `This archive is ${human(obj.size)}. Archives are limited to ${human(LIMITS.zipIn)}.`);
      }

      const buf = (await readAll(obj.stream, LIMITS.zipIn, false)).bytes;

      if (ext === 'docx') {
        let t = await docxText(buf);
        out.kind = 'document';
        if (t.length > LIMITS.textChars) {
          out.notes.push(`Only the first ${LIMITS.textChars} of ${t.length} characters of this document were read.`);
          t = t.slice(0, LIMITS.textChars);
        }
        out.text = t || '(The document contains no readable text.)';
      } else if (ext === 'xlsx') {
        const r = await xlsxText(buf, LIMITS.textChars);
        out.kind = 'document';
        out.text = r.text.slice(0, LIMITS.textChars) || '(The spreadsheet contains no readable cells.)';
        if (r.truncated) out.notes.push('The spreadsheet is large; only the first part of it was read.');
        out.notes.push('Spreadsheet cell values were read. Formulas show their last saved results.');
      } else if (ext === 'pptx') {
        let t = await pptxText(buf);
        out.kind = 'document';
        if (t.length > LIMITS.textChars) {
          out.notes.push(`Only the first ${LIMITS.textChars} characters of this presentation were read.`);
          t = t.slice(0, LIMITS.textChars);
        }
        out.text = t;
        out.notes.push('Only slide text was read; pictures and charts inside slides were not analysed.');
      } else {
        const a = await archiveAnalysis(env, buf, name, ['apk', 'jar', 'aab'].includes(ext));
        out.kind = 'archive';
        out.text = a.text;
        out.files = a.files;
        out.notes.push(...a.notes);
      }

      out.status = 'ready';
      return finish(out);
    }

    // ---- plain text / source code ----
    const { bytes, truncated } = await readAll(obj.stream, LIMITS.textBytes, true);
    let t = decodeText(bytes);

    if (t === null) {
      throw new AttErr('unsupported', ext ? `".${ext}" files with this content cannot be read (binary or unknown format).` : 'This file is binary or in an unknown format, so it cannot be read.');
    }

    out.kind = 'text';
    if (truncated) out.notes.push(`This file is larger than ${human(LIMITS.textBytes)}; only the first part was read.`);
    if (t.length > LIMITS.textChars) {
      out.notes.push(`Only the first ${LIMITS.textChars} characters were read.`);
      t = t.slice(0, LIMITS.textChars);
    }
    out.text = t || '(The file is empty.)';
    out.status = 'ready';
    return finish(out);
  } catch (e) {
    if (e instanceof AttErr) {
      out.status = e.status;
      out.message = e.message;
    } else {
      out.status = 'failed';
      out.message = 'Processing failed: ' + String((e && e.message) || e).slice(0, 160);
    }
    return finish(out);
  }
}

function finish(o) {
  if (o.files.length) o.exp = Date.now() + 47 * 3600 * 1000; // Gemini keeps files for 48 hours
  return o;
}

const jsonResp = (obj, status = 200) =>
  new Response(JSON.stringify(obj), {
    status,
    headers: { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store' },
  });

// POST /attachments/process  -> NDJSON progress stream
export async function handleProcess(request, env, user) {
  let data;
  try {
    data = await request.json();
  } catch (_) {
    return jsonResp({ error: 'Bad request.' }, 400);
  }

  const items = (Array.isArray(data.items) ? data.items : []).slice(0, LIMITS.itemsPerCall);
  if (!items.length) return jsonResp({ error: 'No attachments.' }, 400);

  const stream = new ReadableStream({
    async start(c) {
      const send = (o) => c.enqueue(enc.encode(JSON.stringify(o) + '\n'));

      for (let i = 0; i < items.length; i++) {
        send({ event: 'start', i });
        const result = await processAttachment(env, user, items[i]);
        send({ event: 'item', i, result });
      }

      send({ event: 'done' });
      c.close();
    },
  });

  return new Response(stream, {
    headers: { 'Content-Type': 'application/x-ndjson; charset=utf-8', 'Cache-Control': 'no-store' },
  });
}

// ---------- chat request with attachments ----------
export const ATTACH_SYSTEM =
  'ATTACHMENTS: The user attached files. Their real content (extracted text, or the actual image, PDF, audio or video) is included in the conversation under labels like "[Attachment 1: name]". ' +
  'Answer only from that real content. Read it carefully, quote or point to the relevant part, and do not invent anything that is not there. ' +
  'If a note says content was truncated, sampled, unsupported or failed, say that plainly and never pretend you read it. ' +
  'For video, only sampled frames and the audio track were analysed, so say that when you summarise a video. ' +
  'Never run or execute uploaded code, scripts or programs; only read, explain and review them. ' +
  'If the user sends no question with the files, give a clear, useful summary of each attachment.';

export function buildAttachContents(rawMsgs) {
  const out = [];
  let budget = LIMITS.totalChars;
  let n = 0;

  const add = (role, parts) => {
    if (!parts.length) return;
    const last = out[out.length - 1];
    if (last && last.role === role) last.parts.push(...parts);
    else out.push({ role, parts });
  };

  for (const m of rawMsgs.slice(-12)) {
    if (!m || typeof m.text !== 'string') continue;

    const role = m.role === 'user' ? 'user' : 'model';
    const parts = [];

    if (role === 'user' && Array.isArray(m.attachments)) {
      for (const a of m.attachments.slice(0, 8)) {
        if (!a || typeof a !== 'object') continue;
        n++;

        let head = `[Attachment ${n}: ${String(a.name || 'file').slice(0, 120)} | type: ${String(a.kind || 'file').slice(0, 20)} | status: ${String(a.status || '').slice(0, 20)}]`;
        if (a.message) head += `\nProblem: ${String(a.message).slice(0, 300)}`;
        if (Array.isArray(a.notes) && a.notes.length) head += '\nNotes: ' + a.notes.map((x) => String(x).slice(0, 300)).join(' ');

        let t = typeof a.text === 'string' ? a.text : '';
        if (t.length > budget) {
          head += '\nNote: text was cut because too many attachments were sent at once; the rest was not read.';
          t = t.slice(0, Math.max(0, budget));
        }
        budget -= t.length;

        parts.push({ text: head + (t ? '\n' + t : '') });

        for (const f of (Array.isArray(a.files) ? a.files : []).slice(0, 10)) {
          if (
            f &&
            typeof f.uri === 'string' &&
            f.uri.startsWith(GEMINI_V1 + 'files/') &&
            typeof f.mime === 'string' &&
            f.mime.length < 60
          ) {
            parts.push({ text: `[${String(f.name || 'media').slice(0, 150)}]` });
            parts.push({ fileData: { mimeType: f.mime, fileUri: f.uri } });
          }
        }
      }
    }

    const text = m.text.slice(0, 4000);
    if (text.trim()) parts.push({ text });
    add(role, parts);
  }

  while (out.length && out[0].role !== 'user') out.shift();
  return out;
}

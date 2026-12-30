// Scheduled messages. The app shows a confirmation first; only confirmed items are stored.
// Email is sent automatically at the chosen time. WhatsApp / SMS / Telegram only raise a
// reminder notification: the user taps it and presses Send.
import { llmText } from './generate.js';
import { grantedScopes, sendMail, checkRecipients, GErr } from './gmail.js';
import { tgNotify, gapi } from './extras.js';
import { pdb, sendToUser } from './push.js';

const jsonResp = (obj, status = 200) =>
  new Response(JSON.stringify(obj), { status, headers: { 'Content-Type': 'application/json' } });

const KINDS = ['email', 'whatsapp', 'sms', 'telegram'];
const cut = (s, n) => String(s ?? '').trim().slice(0, n);
const eq = (v) => encodeURIComponent(v);

const PARSE = `You read one message in which a user may be asking to send something LATER. Reply with JSON only:
{"schedule":true,"kind":"email|whatsapp|sms|telegram","to":"<name, email address or phone number as the user wrote it>","subject":"<short subject, email only>","body":"<the message to send, written as the user means it, same language>","at":"YYYY-MM-DDTHH:MM"}
Rules:
- schedule=true ONLY if the user wants the SENDING itself to happen at a later time. If the time is just part of the message text ("tell him the meeting is at 5") or they want it sent now, reply {"schedule":false}.
- "at" is India time, 24-hour, in the future. Resolve today/tomorrow/kal/parso/in 2 hours from Now. If no time of day is given use 09:00.
- Never invent an email address or phone number.`;

async function parse(env, text) {
  const now = new Date(Date.now() + 5.5 * 3600 * 1000).toISOString().slice(0, 16);
  const out = await llmText(env, PARSE, `Now: ${now} (India)\nMessage: ${text}`, { json: true, maxTokens: 500, timeout: 12000 });
  const m = String(out).match(/\{[\s\S]*\}/);
  const j = JSON.parse(m ? m[0] : '{}');
  if (j.schedule !== true || !KINDS.includes(j.kind)) return { schedule: false };
  return { schedule: true, kind: j.kind, to: cut(j.to, 200), subject: cut(j.subject, 200), body: cut(j.body, 3000), at: cut(j.at, 16) };
}

export async function handleSchedule(request, env, user, url) {
  const p = url.pathname;
  try {
    const d = await request.json().catch(() => ({}));

    if (p === '/schedule/parse') {
      const text = cut(d.text, 1500);
      if (!text) return jsonResp({ schedule: false });
      return jsonResp(await parse(env, text));
    }

    if (p === '/schedule/create') {
      const kind = String(d.kind || '');
      const to = cut(d.to, 200);
      const body = cut(d.body, 3000);
      const subject = cut(d.subject, 200);
      const number = cut(d.number, 30);
      const at = new Date(String(d.at || ''));
      if (!KINDS.includes(kind)) return jsonResp({ error: 'Unknown type.' }, 400);
      if (!body) return jsonResp({ error: 'The message is empty.' }, 400);
      if (isNaN(at.getTime()) || at.getTime() < Date.now() - 30000) return jsonResp({ error: 'Choose a time in the future.' }, 400);
      if (at.getTime() > Date.now() + 90 * 86400000) return jsonResp({ error: 'Choose a time within 90 days.' }, 400);
      if (kind === 'email') {
        checkRecipients(to);
        const scopes = await grantedScopes(env, user.id);
        if (!scopes.some((s) => s.includes('mail.google.com'))) return jsonResp({ error: 'Connect Gmail first (Skills tab).' }, 400);
      }
      const open = await pdb(env, 'GET', 'zara_schedule', `?user_id=eq.${eq(user.id)}&status=eq.pending&select=id&limit=30`);
      if (Array.isArray(open) && open.length >= 30) return jsonResp({ error: 'You already have 30 waiting messages. Delete some first.' }, 400);
      await pdb(env, 'POST', 'zara_schedule', '', { user_id: user.id, kind, send_at: at.toISOString(), payload: { to, number, subject, body } }, { Prefer: 'return=minimal' });
      return jsonResp({ ok: true });
    }

    if (p === '/schedule/watch') {
      const from = cut(d.from, 100).replace(/["(){}]/g, ' ').trim();
      if (from.length < 2) return jsonResp({ error: 'Whose mail should I watch?' }, 400);
      const scopes = await grantedScopes(env, user.id);
      if (!scopes.some((s) => s.includes('mail.google.com'))) return jsonResp({ error: 'Connect Gmail first (Skills tab).' }, 400);
      const have = await pdb(env, 'GET', 'zara_schedule', `?user_id=eq.${eq(user.id)}&status=eq.watch&select=id&limit=5`);
      if (Array.isArray(have) && have.length >= 5) return jsonResp({ error: 'You can have 5 mail alerts. Delete one first.' }, 400);
      await pdb(env, 'POST', 'zara_schedule', '', {
        user_id: user.id, kind: 'mailwatch', status: 'watch', send_at: new Date().toISOString(),
        payload: { from, since: Math.floor(Date.now() / 1000) },
      }, { Prefer: 'return=minimal' });
      return jsonResp({ ok: true });
    }

    if (p === '/schedule/watches') {
      const rows = await pdb(env, 'GET', 'zara_schedule', `?user_id=eq.${eq(user.id)}&status=eq.watch&select=id,payload&limit=5`);
      return jsonResp({ items: rows || [] });
    }

    if (p === '/schedule/list') {
      const rows = await pdb(env, 'GET', 'zara_schedule', `?user_id=eq.${eq(user.id)}&status=eq.pending&order=send_at.asc&select=id,kind,send_at,payload&limit=30`);
      return jsonResp({ items: rows || [] });
    }

    if (p === '/schedule/delete') {
      await pdb(env, 'DELETE', 'zara_schedule', `?id=eq.${eq(String(d.id || ''))}&user_id=eq.${eq(user.id)}`);
      return jsonResp({ ok: true });
    }
    return jsonResp({ error: 'Not found.' }, 404);
  } catch (e) {
    if (e instanceof GErr) return jsonResp({ error: e.message }, 400);
    return jsonResp({ error: 'Scheduling is not available. Check that the SQL file was run in Supabase.' }, 500);
  }
}

function openLink(kind, to, body) {
  const digits = to.replace(/[^0-9]/g, '');
  const num = digits.length === 10 ? '91' + digits : digits.length >= 11 ? digits : '';
  if (kind === 'whatsapp') return `https://wa.me/${num}?text=${eq(body.slice(0, 700))}`;
  if (kind === 'sms') return `sms:${num}?body=${eq(body.slice(0, 500))}`;
  return `https://t.me/share/url?url=${eq(body.slice(0, 700))}`;
}

async function tell(env, uid, title, body, data) {
  let sent = 0;
  try {
    sent = await sendToUser(env, uid, title, body, data);
  } catch (_) {}
  if (!sent) {
    try {
      await tgNotify(env, uid, `${title}\n${body}${data.url ? '\n' + data.url : ''}`);
    } catch (_) {}
  }
}

async function runOne(env, row) {
  // claim it first, so it can never be sent twice
  const got = await pdb(env, 'PATCH', 'zara_schedule', `?id=eq.${eq(row.id)}&status=eq.pending`, { status: 'sending' }, { Prefer: 'return=representation' });
  if (!Array.isArray(got) || !got.length) return;
  const { to = '', number = '', subject = '', body = '' } = row.payload || {};
  let status = 'done';
  let error = null;

  if (row.kind === 'email') {
    try {
      await sendMail(env, row.user_id, { to, subject, body });
      await tell(env, row.user_id, '✅ Scheduled email sent', `To ${to}: ${subject || body.slice(0, 60)}`, { type: 'info' });
    } catch (e) {
      status = 'failed';
      error = cut(e?.message, 200);
      await tell(env, row.user_id, '⚠️ Scheduled email was not sent', `To ${to}: ${error}`, { type: 'info' });
    }
  } else {
    const name = row.kind === 'whatsapp' ? 'WhatsApp' : row.kind === 'sms' ? 'SMS' : 'Telegram';
    await tell(env, row.user_id, `⏰ Time to send your ${name}${to ? ' to ' + to : ''}`, `Tap, then press Send: ${body.slice(0, 200)}`, {
      type: 'send',
      url: openLink(row.kind, number || to, body),
    });
  }
  await pdb(env, 'PATCH', 'zara_schedule', `?id=eq.${eq(row.id)}`, { status, error });
}

// Mail alerts: every 5 minutes, the watches that were checked longest ago.
async function runWatches(env) {
  if (new Date().getUTCMinutes() % 5 !== 0) return;
  const rows = await pdb(env, 'GET', 'zara_schedule', '?status=eq.watch&order=send_at.asc&select=id,user_id,payload&limit=3');
  for (const row of rows || []) {
    const { from = '', since = 0 } = row.payload || {};
    const started = Math.floor(Date.now() / 1000);
    let next = since;
    try {
      const base = 'https://gmail.googleapis.com/gmail/v1/users/me/messages';
      const found = await gapi(env, row.user_id, `${base}?maxResults=3&q=${eq(`from:(${from}) after:${since}`)}`);
      const first = found?.messages?.[0];
      if (first) {
        const msg = await gapi(env, row.user_id, `${base}/${first.id}?format=metadata&metadataHeaders=Subject`);
        const subject = msg?.payload?.headers?.find((h) => h.name.toLowerCase() === 'subject')?.value || '(no subject)';
        await tell(env, row.user_id, `📧 New mail from ${from}`, cut(subject, 200), { type: 'info' });
      }
      next = started;
    } catch (_) {
      // e.g. Google needs reconnecting: try again next time
    }
    await pdb(env, 'PATCH', 'zara_schedule', `?id=eq.${eq(row.id)}`, { send_at: new Date().toISOString(), payload: { from, since: next } });
  }
}

// cron, every minute
export async function runSchedule(env) {
  try {
    const now = new Date().toISOString();
    const rows = await pdb(env, 'GET', 'zara_schedule', `?status=eq.pending&send_at=lte.${eq(now)}&order=send_at.asc&select=id,user_id,kind,payload&limit=5`);
    for (const row of rows || []) {
      try {
        await runOne(env, row);
      } catch (_) {}
    }
    await runWatches(env);
  } catch (_) {}
}

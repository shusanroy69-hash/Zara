// Push notifications through Firebase Cloud Messaging (free).
// Secret FIREBASE_SERVICE_ACCOUNT = the whole service-account JSON. It stays in Cloudflare only.
import { svc } from './gmail.js';

const jsonResp = (obj, status = 200) =>
  new Response(JSON.stringify(obj), { status, headers: { 'Content-Type': 'application/json' } });

export async function pdb(env, method, table, query, body, extra = {}) {
  const { base, key } = svc(env);
  const r = await fetch(`${base}/rest/v1/${table}${query}`, {
    method,
    headers: { apikey: key, Authorization: 'Bearer ' + key, 'Content-Type': 'application/json', ...extra },
    body: body ? JSON.stringify(body) : undefined,
    signal: AbortSignal.timeout(8000),
  });
  if (!r.ok) throw new Error('db ' + r.status + ' ' + (await r.text().catch(() => '')).slice(0, 120));
  if (r.status === 204) return null;
  return r.json().catch(() => null);
}

const b64url = (bytes) => {
  let s = '';
  for (const b of bytes) s += String.fromCharCode(b);
  return btoa(s).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
};
const enc = new TextEncoder();

let cached = null; // { token, exp, project }

async function fcmAuth(env) {
  if (cached && cached.exp > Date.now()) return cached;
  const sa = JSON.parse(env.FIREBASE_SERVICE_ACCOUNT.replace(/[\u0000-\u001f]/g, ''));
  const now = Math.floor(Date.now() / 1000);
  const head = b64url(enc.encode(JSON.stringify({ alg: 'RS256', typ: 'JWT' })));
  const claim = b64url(
    enc.encode(
      JSON.stringify({
        iss: sa.client_email,
        scope: 'https://www.googleapis.com/auth/firebase.messaging',
        aud: 'https://oauth2.googleapis.com/token',
        iat: now,
        exp: now + 3600,
      }),
    ),
  );
  const pem = sa.private_key.replace(/-----[^-]+-----/g, '').replace(/\s+/g, '');
  const der = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey('pkcs8', der, { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' }, false, ['sign']);
  const sig = new Uint8Array(await crypto.subtle.sign('RSASSA-PKCS1-v1_5', key, enc.encode(head + '.' + claim)));
  const r = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion: `${head}.${claim}.${b64url(sig)}`,
    }),
    signal: AbortSignal.timeout(10000),
  });
  if (!r.ok) throw new Error('firebase auth ' + r.status);
  const j = await r.json();
  cached = { token: j.access_token, exp: Date.now() + 50 * 60 * 1000, project: sa.project_id };
  return cached;
}

// Sends one notification to every phone of this user. Returns how many phones accepted it.
export async function sendToUser(env, uid, title, body, data = {}) {
  if (!env.FIREBASE_SERVICE_ACCOUNT) return 0;
  const rows = await pdb(env, 'GET', 'zara_push', `?user_id=eq.${encodeURIComponent(uid)}&select=token&limit=5`);
  if (!Array.isArray(rows) || !rows.length) return 0;
  const auth = await fcmAuth(env);
  let ok = 0;
  for (const { token } of rows) {
    const r = await fetch(`https://fcm.googleapis.com/v1/projects/${auth.project}/messages:send`, {
      method: 'POST',
      headers: { Authorization: 'Bearer ' + auth.token, 'Content-Type': 'application/json' },
      body: JSON.stringify({
        message: {
          token,
          notification: { title: title.slice(0, 120), body: body.slice(0, 400) },
          data,
          android: { priority: 'HIGH' },
        },
      }),
      signal: AbortSignal.timeout(10000),
    });
    if (r.ok) ok++;
    else if (r.status === 404) await pdb(env, 'DELETE', 'zara_push', `?token=eq.${encodeURIComponent(token)}`);
  }
  return ok;
}

export async function handlePush(request, env, user, url) {
  try {
    const d = await request.json().catch(() => ({}));
    const token = typeof d.token === 'string' ? d.token.trim() : '';
    if (token.length < 20 || token.length > 500) return jsonResp({ error: 'Bad token.' }, 400);

    if (url.pathname === '/push/register') {
      await pdb(env, 'POST', 'zara_push', '?on_conflict=token', { token, user_id: user.id, updated_at: new Date().toISOString() }, {
        Prefer: 'resolution=merge-duplicates,return=minimal',
      });
      return jsonResp({ ok: true });
    }
    if (url.pathname === '/push/unregister') {
      await pdb(env, 'DELETE', 'zara_push', `?token=eq.${encodeURIComponent(token)}&user_id=eq.${encodeURIComponent(user.id)}`);
      return jsonResp({ ok: true });
    }
    return jsonResp({ error: 'Not found.' }, 404);
  } catch (_) {
    return jsonResp({ error: 'Notifications are not set up yet (run the SQL file in Supabase).' }, 500);
  }
}

// Account deletion requests, Clear All, and the admin panel API.
import { authUser } from './attachments.js';
import { svc } from './gmail.js';
import ADMIN_PAGE from './admin_page.js';

const CORS = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': 'authorization, content-type, x-admin-key', 'Access-Control-Allow-Methods': 'GET, POST, OPTIONS' };
const out = (d, status = 200) => new Response(JSON.stringify(d), { status, headers: { 'Content-Type': 'application/json', ...CORS } });
const TABLES = ['zara_gmail', 'zara_push', 'zara_schedule', 'zara_reports', 'zara_telegram'];
const BUCKET = 'zara-memory-files';

async function sb(env, path, method = 'GET', body, extra = {}) {
  const { base, key } = svc(env);
  const r = await fetch(base + path, {
    method,
    headers: { apikey: key, Authorization: 'Bearer ' + key, 'Content-Type': 'application/json', ...extra },
    body: body ? JSON.stringify(body) : undefined,
  });
  if (!r.ok) {
    const t = await r.text();
    // a table that was never created holds no data
    if (method === 'DELETE' && /PGRST205|42P01/.test(t)) return null;
    throw new Error(`${method} ${path.split('?')[0]} failed (${r.status})`);
  }
  const t = await r.text();
  return t ? JSON.parse(t) : null;
}

async function listFiles(env, prefix) {
  const found = [];
  for (let offset = 0; ; offset += 100) {
    const items = await sb(env, `/storage/v1/object/list/${BUCKET}`, 'POST', { prefix, limit: 100, offset });
    for (const i of items) {
      if (i.id) found.push(`${prefix}/${i.name}`);
      else found.push(...(await listFiles(env, `${prefix}/${i.name}`)));
    }
    if (items.length < 100) return found;
  }
}

async function wipeData(env, uid) {
  const files = await listFiles(env, `chat-attachments/${uid}`);
  for (let i = 0; i < files.length; i += 100) {
    await sb(env, `/storage/v1/object/${BUCKET}`, 'DELETE', { prefixes: files.slice(i, i + 100) });
  }
  // ask Google to revoke access before forgetting the token
  try {
    const rows = await sb(env, `/rest/v1/zara_gmail?user_id=eq.${uid}&select=refresh_token`);
    if (rows?.[0]) await fetch('https://oauth2.googleapis.com/revoke?token=' + encodeURIComponent(rows[0].refresh_token), { method: 'POST', headers: { 'Content-Type': 'application/x-www-form-urlencoded' } });
  } catch (_) {}
  for (const t of TABLES) await sb(env, `/rest/v1/${t}?user_id=eq.${uid}`, 'DELETE');
}

async function mailAdmin(env, email, uid, due) {
  if (!env.RESEND_API_KEY || !env.ADMIN_EMAIL) return false;
  const r = await fetch('https://api.resend.com/emails', {
    method: 'POST',
    headers: { Authorization: 'Bearer ' + env.RESEND_API_KEY, 'Content-Type': 'application/json' },
    body: JSON.stringify({ from: 'Zara <onboarding@resend.dev>', to: [env.ADMIN_EMAIL], subject: 'Zara: account deletion request', text: `User: ${email}\nID: ${uid}\nDelete by: ${due}\nOpen the admin panel to act.` }),
  });
  return r.ok;
}

const fullUser = async (u) => {
  const r = await fetch(u.base + '/auth/v1/user', { headers: { apikey: u.key, Authorization: 'Bearer ' + u.token } });
  return r.ok ? r.json() : null;
};
const isAdminEmail = (env, e) => !!env.ADMIN_EMAIL && String(e || '').toLowerCase() === env.ADMIN_EMAIL.toLowerCase();

export async function handleAccount(request, env, url) {
  if (request.method === 'OPTIONS') return new Response(null, { headers: CORS });
  const p = url.pathname;
  const notFound = () => new Response('404 Not Found', { status: 404 });
  // the panel exists only at the secret address
  if (env.ADMIN_PATH && p === '/' + env.ADMIN_PATH && request.method === 'GET') {
    return new Response(ADMIN_PAGE, { headers: { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store', 'Referrer-Policy': 'no-referrer', 'X-Frame-Options': 'DENY', 'X-Robots-Tag': 'noindex' } });
  }
  // every admin request needs the admin password as well as the admin login
  if (p.startsWith('/admin/') && (!env.ADMIN_PASSWORD || request.headers.get('x-admin-key') !== encodeURIComponent(env.ADMIN_PASSWORD))) return notFound();
  if (!p.startsWith('/admin/') && !p.startsWith('/account/')) return notFound();
  try {
    const body = request.method === 'POST' ? await request.json().catch(() => ({})) : {};

    // admin sign-in with an emailed code; only the admin address is accepted
    if (p === '/admin/otp' || p === '/admin/verify') {
      if (request.method !== 'POST' || !isAdminEmail(env, body.email)) return out({ error: 'Not allowed.' }, 403);
      const { base } = svc(env);
      const key = env.SUPABASE_PUBLISHABLE_KEY || svc(env).key;
      const r = await fetch(base + (p === '/admin/otp' ? '/auth/v1/otp' : '/auth/v1/verify'), {
        method: 'POST',
        headers: { apikey: key, 'Content-Type': 'application/json' },
        body: JSON.stringify(p === '/admin/otp' ? { email: body.email, create_user: false } : { type: 'email', email: body.email, token: body.code }),
      });
      const d = await r.json().catch(() => ({}));
      if (!r.ok) return out({ error: d.msg || d.error_description || 'Sign-in failed.' }, 400);
      return out({ token: d.access_token || null });
    }

    const user = await authUser(request, env);
    if (!user) return out({ error: 'Please sign in again.' }, 401);
    const me = await fullUser(user);
    if (!me) return out({ error: 'Please sign in again.' }, 401);

    if (p === '/account/clear' && request.method === 'POST') {
      await wipeData(env, user.id);
      return out({ ok: true });
    }

    if (p === '/account/delete-request' && request.method === 'POST') {
      const added = await sb(env, '/rest/v1/zara_deletion_requests?on_conflict=user_id', 'POST', { user_id: user.id, email: me.email }, { Prefer: 'resolution=ignore-duplicates,return=representation' });
      let mailed = false;
      if (added?.length) mailed = await mailAdmin(env, me.email, user.id, added[0].delete_by).catch(() => false);
      return out({ ok: true, mailed, message: 'Your account will be deleted within 30 days.' });
    }

    if (!p.startsWith('/admin/') || !isAdminEmail(env, me.email) || !me.email_confirmed_at) return out({ error: 'Not allowed.' }, 403);

    if (p === '/admin/users') {
      const users = [];
      for (let page = 1; page <= 20; page++) {
        const d = await sb(env, `/auth/v1/admin/users?page=${page}&per_page=100`);
        users.push(...d.users);
        if (d.users.length < 100) break;
      }
      const reqs = await sb(env, '/rest/v1/zara_deletion_requests?select=user_id,delete_by');
      const due = Object.fromEntries(reqs.map((r) => [r.user_id, r.delete_by]));
      return out({ users: users.map((u) => ({ id: u.id, email: u.email, created: u.created_at, last: u.last_sign_in_at, blocked: !!u.banned_until && new Date(u.banned_until) > new Date(), deleteBy: due[u.id] || null })) });
    }

    const id = String(body.id || '');
    if (request.method !== 'POST' || !/^[0-9a-f-]{36}$/i.test(id)) return out({ error: 'Bad request.' }, 400);
    if (id === me.id) return out({ error: 'You cannot block or delete yourself.' }, 400);

    if (p === '/admin/block') {
      await sb(env, `/auth/v1/admin/users/${id}`, 'PUT', { ban_duration: body.block ? '876000h' : 'none' });
    } else if (p === '/admin/delete') {
      await wipeData(env, id);
      await sb(env, `/auth/v1/admin/users/${id}`, 'DELETE');
      await sb(env, `/rest/v1/zara_deletion_requests?user_id=eq.${id}`, 'DELETE');
    } else return out({ error: 'Not found.' }, 404);
    await sb(env, '/rest/v1/zara_admin_log', 'POST', { action: p === '/admin/delete' ? 'delete' : body.block ? 'block' : 'unblock', target: id });
    return out({ ok: true });
  } catch (e) {
    return out({ error: String(e.message || e) }, 500);
  }
}

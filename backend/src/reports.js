// ======================================================================
//  DAILY REPORT
//  Weather, today's calendar, tasks, unread mail and today's special days. Built once a day
//  (Cloudflare cron, 06:00 IST), stored one row per user (so yesterday's report is replaced),
//  sent to Telegram, and shown in the app's Reports tab.
// ======================================================================
import { llmText } from './generate.js';
import { GErr, svc, grantedScopes } from './gmail.js';
import { gapi, tgNotify } from './extras.js';

const jsonResp = (obj, status = 200) =>
  new Response(JSON.stringify(obj), { status, headers: { 'Content-Type': 'application/json' } });

const clean = (s, max = 200) => String(s ?? '').replace(/[\r\n]+/g, ' ').trim().slice(0, max);

const istDay = () => new Date(Date.now() + 5.5 * 3600 * 1000).toISOString().slice(0, 10);

const MONTHS = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
function longDate(day) {
  const [y, m, d] = day.split('-').map(Number);
  return `${d} ${MONTHS[m - 1]} ${y}`;
}

// ---------------------------------------------------------------- storage
async function rdb(env, method, query, body, extra = {}) {
  const { base, key } = svc(env);
  const r = await fetch(`${base}/rest/v1/zara_reports${query}`, {
    method,
    headers: { apikey: key, Authorization: 'Bearer ' + key, 'Content-Type': 'application/json', ...extra },
    body: body ? JSON.stringify(body) : undefined,
    signal: AbortSignal.timeout(8000),
  });
  if (!r.ok) {
    const t = await r.text().catch(() => '');
    if (/zara_reports/.test(t) && /(does not exist|schema cache|relation)/i.test(t)) {
      throw new GErr('setup', 'The zara_reports table is not created yet. Run backend/supabase_reports.sql in Supabase first.');
    }
    throw new GErr('db', 'Database error ' + r.status);
  }
  return r.status === 204 ? null : r.json().catch(() => null);
}

async function getRow(env, uid) {
  const rows = await rdb(env, 'GET', `?user_id=eq.${encodeURIComponent(uid)}&select=day,data,city,updated_at`);
  return Array.isArray(rows) && rows[0] ? rows[0] : null;
}

async function saveRow(env, uid, fields) {
  await rdb(
    env,
    'POST',
    '?on_conflict=user_id',
    { user_id: uid, ...fields, updated_at: new Date().toISOString() },
    { Prefer: 'resolution=merge-duplicates,return=minimal' },
  );
}

// ---------------------------------------------------------------- weather (Open-Meteo, free, no key)
const WMO = (c) => {
  if (c === 0) return 'clear sky';
  if (c <= 3) return 'partly cloudy';
  if (c === 45 || c === 48) return 'foggy';
  if (c >= 51 && c <= 57) return 'drizzle';
  if (c >= 61 && c <= 67) return 'rain';
  if (c >= 71 && c <= 77) return 'snow';
  if (c >= 80 && c <= 82) return 'rain showers';
  if (c >= 95) return 'thunderstorm';
  return 'mixed weather';
};

async function weatherSection(city) {
  if (!city) return { id: 'weather', title: 'Weather', icon: 'cloud', text: 'Set your city above to see today\'s weather.' };
  const g = await fetch('https://geocoding-api.open-meteo.com/v1/search?count=1&language=en&name=' + encodeURIComponent(city), {
    signal: AbortSignal.timeout(8000),
  }).then((r) => r.json());
  const p = g?.results?.[0];
  if (!p) return { id: 'weather', title: 'Weather', icon: 'cloud', text: `Could not find the city "${clean(city, 40)}". Check the spelling.` };
  const u =
    'https://api.open-meteo.com/v1/forecast?latitude=' + p.latitude + '&longitude=' + p.longitude +
    '&current=temperature_2m,weather_code&daily=temperature_2m_max,temperature_2m_min,precipitation_probability_max,weather_code' +
    '&timezone=Asia%2FKolkata&forecast_days=1';
  const w = await fetch(u, { signal: AbortSignal.timeout(8000) }).then((r) => r.json());
  const d = w?.daily;
  if (!d) throw new Error('weather');
  const lines = [
    `${p.name}: ${WMO(d.weather_code?.[0])}, ${Math.round(d.temperature_2m_min?.[0])}° to ${Math.round(d.temperature_2m_max?.[0])}°C`,
    `Now ${Math.round(w.current?.temperature_2m)}°C`,
    `Chance of rain: ${d.precipitation_probability_max?.[0] ?? 0}%`,
  ];
  const rain = d.precipitation_probability_max?.[0] ?? 0;
  if (rain >= 50) lines.push('Take an umbrella.');
  return { id: 'weather', title: 'Weather', icon: 'cloud', text: lines.join('\n') };
}

// ---------------------------------------------------------------- Google parts
const hhmm = (iso) => {
  const t = new Date(iso);
  return new Date(t.getTime() + 5.5 * 3600 * 1000).toISOString().slice(11, 16);
};

async function calendarSection(env, uid, day) {
  const q = new URLSearchParams({
    timeMin: `${day}T00:00:00+05:30`,
    timeMax: `${day}T23:59:59+05:30`,
    singleEvents: 'true',
    orderBy: 'startTime',
    maxResults: '10',
    timeZone: 'Asia/Kolkata',
  });
  const j = await gapi(env, uid, 'https://www.googleapis.com/calendar/v3/calendars/primary/events?' + q);
  const items = j?.items || [];
  const text = items.length
    ? items.map((e) => (e.start?.dateTime ? hhmm(e.start.dateTime) : 'All day') + '  ' + clean(e.summary || '(no title)', 80)).join('\n')
    : 'No events today.';
  return { id: 'calendar', title: 'Calendar', icon: 'event', text };
}

async function tasksSection(env, uid) {
  const j = await gapi(env, uid, 'https://tasks.googleapis.com/tasks/v1/lists/@default/tasks?showCompleted=false&maxResults=10');
  const items = (j?.items || []).filter((t) => (t.title || '').trim());
  const text = items.length ? items.map((t) => '• ' + clean(t.title, 90)).join('\n') : 'No pending tasks.';
  return { id: 'tasks', title: 'Tasks', icon: 'tasks', text };
}

async function mailSection(env, uid) {
  const label = await gapi(env, uid, 'https://gmail.googleapis.com/gmail/v1/users/me/labels/INBOX');
  const unread = label?.messagesUnread ?? 0;
  const list = await gapi(
    env,
    uid,
    'https://gmail.googleapis.com/gmail/v1/users/me/messages?maxResults=4&q=' + encodeURIComponent('is:unread category:primary newer_than:2d'),
  );
  const lines = [`${unread} unread in your inbox`];
  for (const m of list?.messages || []) {
    try {
      const d = await gapi(
        env,
        uid,
        `https://gmail.googleapis.com/gmail/v1/users/me/messages/${m.id}?format=metadata&metadataHeaders=Subject&metadataHeaders=From`,
      );
      const h = Object.fromEntries((d?.payload?.headers || []).map((x) => [x.name.toLowerCase(), x.value]));
      const from = clean(String(h.from || '').replace(/<.*>/, ''), 30).replace(/"/g, '');
      lines.push('• ' + from + ': ' + clean(h.subject || '(no subject)', 70));
    } catch (_) {}
  }
  return { id: 'mail', title: 'Gmail', icon: 'mail', text: lines.join('\n') };
}

// ---------------------------------------------------------------- special days (web search + summary)
async function specialSection(env, day) {
  if (!env.TAVILY_API_KEY) return null;
  const dl = longDate(day);
  const r = await fetch('https://api.tavily.com/search', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', Authorization: 'Bearer ' + env.TAVILY_API_KEY },
    body: JSON.stringify({ query: `${dl} India festival holiday special day observance`, search_depth: 'basic', max_results: 5 }),
    signal: AbortSignal.timeout(8000),
  });
  if (!r.ok) return null;
  const j = await r.json();
  const ctx = (j.results || []).map((x) => clean(x.title, 100) + ': ' + clean(x.content, 280)).join('\n');
  if (!ctx) return null;
  const out = await llmText(
    env,
    'You write one very short note (at most 3 short lines) naming festivals, holidays or notable observances that fall exactly on the given date in India, using only the search results. If the results do not clearly show anything on that exact date, answer exactly: Nothing special today. Do not guess.',
    `Date: ${dl}\n\nSearch results:\n${ctx}`,
    { maxTokens: 150, timeout: 9000 },
  );
  return { id: 'special', title: 'Today', icon: 'star', text: clean(out, 300).replace(/ \* /g, '\n') };
}

// ---------------------------------------------------------------- building
export async function buildReport(env, uid, city) {
  const day = istDay();
  let scopes = [];
  try {
    scopes = await grantedScopes(env, uid);
  } catch (_) {}
  const has = (s) => scopes.some((x) => x.includes(s));

  const jobs = [
    weatherSection(city),
    specialSection(env, day),
    has('calendar') ? calendarSection(env, uid, day) : null,
    has('tasks') ? tasksSection(env, uid) : null,
    has('mail.google.com') || has('gmail') ? mailSection(env, uid) : null,
  ];
  const res = await Promise.allSettled(jobs.map((p) => p || Promise.resolve(null)));
  const sections = [];
  res.forEach((r, i) => {
    if (r.status === 'fulfilled' && r.value) sections.push(r.value);
    else if (r.status === 'rejected') {
      const name = ['Weather', 'Today', 'Calendar', 'Tasks', 'Gmail'][i];
      sections.push({ id: 'err' + i, title: name, icon: 'warn', text: 'Could not load this part right now.' });
    }
  });
  const order = ['special', 'weather', 'calendar', 'tasks', 'mail'];
  sections.sort((a, b) => {
    const ia = order.indexOf(a.id), ib = order.indexOf(b.id);
    return (ia < 0 ? 9 : ia) - (ib < 0 ? 9 : ib);
  });
  return { day, sections };
}

function telegramText(rep) {
  const parts = [`Good morning! Zara daily report, ${longDate(rep.day)}`];
  for (const s of rep.sections) parts.push(`\n${s.title}\n${s.text}`);
  return parts.join('\n');
}

async function refresh(env, uid, row) {
  const rep = await buildReport(env, uid, row?.city || '');
  await saveRow(env, uid, { day: rep.day, data: { sections: rep.sections }, city: row?.city || '' });
  return rep;
}

// ---------------------------------------------------------------- HTTP
export async function handleReports(request, env, user, url) {
  try {
    if (url.pathname === '/reports/settings' && request.method === 'POST') {
      const d = await request.json().catch(() => ({}));
      const city = clean(d.city, 60);
      await saveRow(env, user.id, { city, day: '', data: { sections: [] } });
      return jsonResp({ ok: true });
    }

    if (url.pathname === '/reports/today') {
      let force = url.searchParams.get('refresh') === '1';
      if (request.method === 'POST') {
        const d = await request.json().catch(() => ({}));
        force = force || d.refresh === true;
      }
      let row = await getRow(env, user.id);
      const today = istDay();
      let sections = row?.data?.sections;
      let updated = row?.updated_at || '';
      if (force || !row || row.day !== today || !Array.isArray(sections) || !sections.length) {
        const rep = await refresh(env, user.id, row);
        sections = rep.sections;
        updated = new Date().toISOString();
        row = { ...(row || {}), city: row?.city || '' };
      }
      return jsonResp({ day: today, updated, city: row?.city || '', sections });
    }
    return jsonResp({ error: 'Not found.' }, 404);
  } catch (e) {
    const status = e instanceof GErr ? 400 : 500;
    return jsonResp({ error: e instanceof GErr ? e.message : 'The report could not be made right now.' }, status);
  }
}

// ---------------------------------------------------------------- cron (06:00 IST)
export async function runDaily(env) {
  try {
    const { base, key } = svc(env);
    const r = await fetch(`${base}/rest/v1/zara_gmail?select=user_id&limit=3`, {
      headers: { apikey: key, Authorization: 'Bearer ' + key },
      signal: AbortSignal.timeout(8000),
    });
    const users = r.ok ? await r.json() : [];
    for (const u of users) {
      try {
        const row = await getRow(env, u.user_id);
        const rep = await refresh(env, u.user_id, row);
        await tgNotify(env, u.user_id, telegramText(rep));
      } catch (_) {}
    }
  } catch (_) {}
}

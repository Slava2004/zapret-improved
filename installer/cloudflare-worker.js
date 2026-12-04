// Сервер «Улучшенного запрета» на Cloudflare Workers (бесплатный тариф).
// Что делает:
//   POST /report — принимает отчёт из программы и пересылает его автору в Telegram.
//                  Ключ бота хранится здесь (секрет BOT_TOKEN), а не в программе.
//   POST /stat   — «у меня заработала стратегия X». Провайдера и регион сервер берёт из данных
//                  Cloudflare о запросе; сам адрес не хранится (только его хеш на сутки, чтобы
//                  один компьютер не голосовал много раз).
//   GET  /best   — что чаще всего работает у людей с тем же провайдером (и регионом).
//   GET  /stats  — вся статистика по провайдерам (обезличенная), для интереса.
// Настройки воркера (Settings → Variables and Secrets):
//   BOT_TOKEN (секрет) — ключ бота от @BotFather;  CHAT_ID — куда слать отчёты (ваш id в Telegram).
// Привязка хранилища (Settings → Bindings → KV namespace): имя переменной STATS.

const STRATEGY_RX = /^general[^\\/:*?"<>|]{0,60}\.bat$/;

function json(obj, status = 200) {
  return new Response(JSON.stringify(obj), {
    status,
    headers: { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store' },
  });
}

async function hashIp(req, env) {
  const ip = req.headers.get('cf-connecting-ip') || '';
  const data = new TextEncoder().encode(ip + '|' + (env.SALT || 'zapret-improved'));
  const d = await crypto.subtle.digest('SHA-256', data);
  return [...new Uint8Array(d)].slice(0, 12).map((b) => b.toString(16).padStart(2, '0')).join('');
}

function who(req) {
  const cf = req.cf || {};
  const asn = String(cf.asn || '0');
  const isp = String(cf.asOrganization || ('AS' + asn)).slice(0, 80);
  const region = String(cf.region || cf.country || '?').slice(0, 60);
  return { asn, isp, region };
}

function top(counts, n = 5) {
  return Object.entries(counts || {})
    .sort((a, b) => b[1] - a[1])
    .slice(0, n)
    .map(([s, c]) => ({ s, n: c }));
}

async function handleStat(req, env) {
  let body;
  try { body = await req.json(); } catch { return json({ error: 'плохой запрос' }, 400); }
  const s = String(body.s || '');
  if (!STRATEGY_RX.test(s)) return json({ error: 'непонятная стратегия' }, 400);
  const w = who(req);
  // один голос за стратегию с одного адреса в сутки
  const seenKey = 'seen:' + (await hashIp(req, env)) + ':' + s;
  if (await env.STATS.get(seenKey)) return json({ ok: true, dup: true });
  await env.STATS.put(seenKey, '1', { expirationTtl: 86400 });

  const key = 'isp:' + w.asn;
  const rec = (await env.STATS.get(key, 'json')) || { name: w.isp, total: {}, regions: {} };
  rec.name = w.isp;
  rec.total[s] = (rec.total[s] || 0) + 1;
  rec.regions[w.region] = rec.regions[w.region] || {};
  rec.regions[w.region][s] = (rec.regions[w.region][s] || 0) + 1;
  rec.updated = new Date().toISOString();
  await env.STATS.put(key, JSON.stringify(rec));
  return json({ ok: true });
}

async function handleBest(req, env) {
  const w = who(req);
  const rec = await env.STATS.get('isp:' + w.asn, 'json');
  if (!rec) return json({ isp: w.isp, region: w.region, list: [] });
  const reg = rec.regions[w.region] || {};
  const regVotes = Object.values(reg).reduce((a, b) => a + b, 0);
  // в своём регионе голосов мало — берём по провайдеру в целом
  const list = regVotes >= 3 ? top(reg) : top(rec.total);
  return json({ isp: rec.name || w.isp, region: w.region, byRegion: regVotes >= 3, list });
}

async function handleStats(env) {
  const out = [];
  let cursor;
  do {
    const page = await env.STATS.list({ prefix: 'isp:', cursor });
    for (const k of page.keys) {
      const rec = await env.STATS.get(k.name, 'json');
      if (rec) out.push({ isp: rec.name, best: top(rec.total, 3), regions: Object.keys(rec.regions).length });
    }
    cursor = page.list_complete ? undefined : page.cursor;
  } while (cursor && out.length < 200);
  out.sort((a, b) => (b.best[0]?.n || 0) - (a.best[0]?.n || 0));
  return json(out);
}

async function handleReport(req, env) {
  if (!env.BOT_TOKEN || !env.CHAT_ID) return json({ error: 'на сервере не настроен бот' }, 500);
  // не больше 5 отчётов в час с одного адреса
  const rl = 'rl:' + (await hashIp(req, env)) + ':' + new Date().toISOString().slice(0, 13);
  const n = parseInt((await env.STATS.get(rl)) || '0', 10);
  if (n >= 5) return json({ error: 'слишком много отчётов подряд, попробуйте через час' }, 429);
  await env.STATS.put(rl, String(n + 1), { expirationTtl: 3600 });

  let form;
  try { form = await req.formData(); } catch { return json({ error: 'плохой запрос' }, 400); }
  const file = form.get('file');
  if (!file || typeof file === 'string') return json({ error: 'нет файла отчёта' }, 400);
  if (file.size > 8 * 1024 * 1024) return json({ error: 'отчёт слишком большой' }, 413);
  const name = String(form.get('name') || 'без имени').slice(0, 60);
  const comment = String(form.get('comment') || '').slice(0, 700);
  const ver = String(form.get('v') || '?').slice(0, 20);
  const w = who(req);
  const caption = [
    'Отчёт от: ' + name,
    comment ? 'Пишет: ' + comment : 'Без комментария',
    'Провайдер: ' + w.isp + ', ' + w.region,
    'Версия программы: ' + ver,
  ].join('\n').slice(0, 1000);

  const tg = new FormData();
  tg.append('chat_id', String(env.CHAT_ID));
  tg.append('caption', caption);
  const stamp = new Date().toISOString().slice(0, 16).replace(/[:T]/g, '-');
  tg.append('document', file, 'report-' + stamp + '.zip');
  const r = await fetch('https://api.telegram.org/bot' + env.BOT_TOKEN + '/sendDocument', { method: 'POST', body: tg });
  if (!r.ok) {
    let why = '';
    try { why = (await r.json()).description || ''; } catch {}
    return json({ error: 'Telegram не принял отчёт' + (why ? ': ' + why : '') }, 502);
  }
  return json({ ok: true });
}

export default {
  async fetch(req, env) {
    const url = new URL(req.url);
    try {
      if (req.method === 'POST' && url.pathname === '/report') return await handleReport(req, env);
      if (req.method === 'POST' && url.pathname === '/stat') return await handleStat(req, env);
      if (req.method === 'GET' && url.pathname === '/best') return await handleBest(req, env);
      if (req.method === 'GET' && url.pathname === '/stats') return await handleStats(env);
      if (req.method === 'GET' && url.pathname === '/') {
        const w = who(req);
        return new Response('Сервер «Улучшенного запрета» работает. Ваш провайдер: ' + w.isp + ', ' + w.region + '.\n',
          { headers: { 'content-type': 'text/plain; charset=utf-8' } });
      }
      return json({ error: 'нет такой страницы' }, 404);
    } catch (e) {
      return json({ error: 'ошибка сервера: ' + (e && e.message ? e.message : e) }, 500);
    }
  },
};

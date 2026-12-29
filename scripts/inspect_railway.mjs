// Read-only inspection of public pages. No authentication, challenge solving,
// browser impersonation or guessed API endpoints. Network failure is inconclusive.
import { mkdir, writeFile, readFile } from 'node:fs/promises';
import { JSDOM } from 'jsdom';

const directory = new URL('../build/railway-inspection/', import.meta.url);
await mkdir(directory, { recursive: true });
const report = { checkedAt: new Date().toISOString(), verified: false };
async function get(url) {
  const response = await fetch(url, { signal: AbortSignal.timeout(12000) });
  if (!response.ok) throw new Error(`HTTP ${response.status}`);
  return response.text();
}
try {
  const home = await get('https://pass.rw.by/ru/');
  const dom = new JSDOM(home, { url: 'https://pass.rw.by/ru/' });
  const document = dom.window.document;
  report.homeTitle = document.title;
  if (/verification|checking your browser|проверка браузера/i.test(document.title + document.body.textContent.slice(0, 1000))) {
    throw new Error('Public page requires browser verification; inspection stopped.');
  }
  const forms = [...document.forms].filter(f => /\/route\//.test(f.action)).map(f => ({
    action: f.action,
    fields: [...f.elements].map(el => ({ name: el.name, type: el.type, placeholder: el.getAttribute('placeholder') }))
  }));
  const scripts = [...document.scripts].map(s => s.src).filter(s => {
    if (!s) return false;
    const url = new URL(s);
    return url.hostname === 'pass.rw.by' && !/security|captcha|challenge/i.test(url.pathname);
  });
  await writeFile(new URL('station-form-contract.json', directory), JSON.stringify({ forms, scripts }, null, 2));
  const appScript = scripts.find(src => new URL(src).pathname.endsWith('/app.min.js'));
  if (appScript) {
    await writeFile(new URL('public-app-script.js', directory), await get(appScript));
  }
  // Endpoint and GET term parameter observed in WS_RW_APP.requests.stationName.
  const stationURL = new URL('https://pass.rw.by/ru/ajax/autocomplete/search/');
  stationURL.searchParams.set('term', 'Минск');
  const stations = JSON.parse(await get(stationURL));
  await writeFile(new URL('station-search-response.json', directory), JSON.stringify(stations, null, 2));
  dom.window.close();

  const url = new URL('https://pass.rw.by/ru/route/');
  url.search = new URLSearchParams({ from: 'Светлогорск-на-Березине', from_exp: '2100217',
    to: 'Гомель', to_exp: '2100100', date: '2026-12-30' });
  const html = await get(url);
  const page = new JSDOM(html, { url: url.toString(), runScripts: 'outside-only' });
  const source = await readFile(new URL('../Punktir/Services/WebKitScheduleLoader.swift', import.meta.url), 'utf8');
  const script = source.match(/static let domParserScript = #"""\r?\n([\s\S]*?)\r?\n\s*"""#/)[1];
  const parsed = JSON.parse(page.window.eval(script));
  report.route = { url: url.toString(), title: page.window.document.title,
    detectedRows: page.window.document.querySelectorAll('.sch-table__row[data-train-number]').length,
    parsedRows: parsed.rows.length, notFound: parsed.notFound, challenge: parsed.looksLikeChallenge,
    sourceError: parsed.sourceError };
  if (parsed.rows.length && !parsed.looksLikeChallenge) {
    // Export only public train markup, stripping scripts, hidden inputs and links
    // that may contain one-time form parameters. Do not retain sessions or cookies.
    const rows = [...page.window.document.querySelectorAll('.sch-table__body-wrap')];
    for (const container of rows) {
      container.querySelectorAll('script,input,iframe').forEach(el => el.remove());
      container.querySelectorAll('[href]').forEach(el => el.removeAttribute('href'));
      container.querySelectorAll('form').forEach(el => el.removeAttribute('action'));
    }
    await writeFile(new URL('route-fixture.html', directory), rows.map(el => el.outerHTML).join('\n'));
    await writeFile(new URL('public-trains.json', directory), JSON.stringify(parsed.rows, null, 2));
    report.verified = true;
  }
  page.window.close();
} catch (error) {
  report.error = error.message;
}
await writeFile(new URL('report.json', directory), JSON.stringify(report, null, 2));
console.log(JSON.stringify(report, null, 2));

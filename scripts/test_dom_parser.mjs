import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';
import test from 'node:test';
import { JSDOM } from 'jsdom';

// Выполняем именно код, который встроен в приложение, а не его копию.
const swift = readFileSync(new URL('../Punktir/Services/WebKitScheduleLoader.swift', import.meta.url), 'utf8');
const match = swift.match(/static let domParserScript = #"""\r?\n([\s\S]*?)\r?\n\s*"""#/);
assert.ok(match, 'DOM script must be extracted from the Swift loader');
const parse = (html) => {
  const dom = new JSDOM(html, { url: 'https://pass.rw.by/ru/route/?from_exp=2100217&to_exp=2100100&date=2026-12-30', runScripts: 'outside-only' });
  try { return JSON.parse(dom.window.eval(match[1])); }
  finally { dom.window.close(); }
};

// Синтетические регрессионные примеры известных селекторов, не live-страницы БЖД.
const row = ({ type = '', seats = '12', price = '14,79', duration = '1 ч 5 мин' } = {}) => `
<div class="sch-table__body-wrap"><div class="sch-table__row-wrap regional_economy">
  <div class="sch-table__row" data-train-number="6421_1_9614068_g25_4" data-train-type="${type}" data-ticket_selling_allowed="true">
    <span class="train-number">6421</span>
    <span class="train-from-time">06:45</span><span class="train-to-time">07:50</span>
    <span class="train-duration-time">${duration}</span>
    <div class="sch-table__cell cell-4"><div class="sch-table__t-item">
      <span class="sch-table__t-name">Сидячий</span>
      <span class="sch-table__t-quant"><span>${seats}</span></span>
      <span class="ticket-cost" data-cost-byn="${price}">${price}</span>
    </div></div>
  </div>
</div></div>`;

test('type inferred from CSS does not crash the entire page', () => {
  const result = parse(row());
  assert.equal(result.rows.length, 1);
  assert.equal(result.rows[0].trainType, 'regional_economy');
  assert.equal(result.rows[0].durationMin, 65);
});

test('prices with a decimal comma and real seats stay separate', () => {
  const fare = parse(row()).rows[0].fares[0];
  assert.equal(fare.price, 14.79);
  assert.equal(fare.seats, 12);
  assert.equal(fare.seatsKnown, true);
});

test('data-cost-byn is BYN even when the visible currency label is localised', () => {
  const html = row().replace('data-cost-byn="14,79"', 'data-cost-byn="14,79" data-currency-byn="бел. руб."');
  assert.equal(parse(html).rows[0].fares[0].currency, 'BYN');
});

test('a class number or arbitrary text never becomes a seat count', () => {
  for (const seats of ['2С', 'Вагон 12', 'Нет данных', '—', '']) {
    const fare = parse(row({ seats })).rows[0].fares[0];
    assert.equal(fare.seats, null, seats);
    assert.equal(fare.seatsKnown, false, seats);
  }
});

test('explicit zero seats is different from unknown', () => {
  const fare = parse(row({ seats: '0' })).rows[0].fares[0];
  assert.equal(fare.seats, 0);
  assert.equal(fare.seatsKnown, true);
});

test('sold out text is confirmed zero, never unreported availability', () => {
  const fare = parse(row({ seats: 'Мест нет' })).rows[0].fares[0];
  assert.equal(fare.seats, 0);
  assert.equal(fare.seatsKnown, true);
});

test('a source outage must not clear the cached schedule as empty', () => {
  const result = parse('<div id="workarea"><div class="error_title">Информация о расписании недоступна</div></div>');
  assert.equal(result.notFound, false);
  assert.match(result.sourceError, /недоступна/);
});

test('unrecognised markup is not an empty schedule', () => {
  const result = parse('<title>Расписание поездов</title><p>Обновлённая таблица</p>');
  assert.equal(result.notFound, false);
  assert.equal(result.rows.length, 0);
});

test('an explicit empty message and a browser challenge are distinct', () => {
  assert.equal(parse('<div class="sch-table__empty">Поездов не найдено</div>').notFound, true);
  const result = parse('<title>Verification</title><form id="challenge-form">Checking your browser</form>');
  assert.equal(result.looksLikeChallenge, true);
  assert.equal(result.notFound, false);
});

test('real public page captured on 2026-12-29 retains both advertised trains', () => {
  const html = readFileSync(new URL('./fixtures/rw-svetlogorsk-gomel-2026-12-30.html', import.meta.url), 'utf8');
  const rows = parse(html).rows;
  assert.deepEqual(rows.map(row => row.number), ['605Б', '622Б']);
  assert.deepEqual(rows.map(row => [row.dep, row.arr, row.durationMin]),
    [['01:19', '06:00', 281], ['04:17', '07:29', 192]]);
  assert.equal(rows[0].fares[0].price, 14.79);
  assert.equal(rows[0].fares[0].seats, 15);
  assert.equal(rows[0].fares[1].seats, 11);
  assert.equal(rows[1].fares.length, 4);
});

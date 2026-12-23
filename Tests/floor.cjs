/* Optional headless office regression. No native bridge, account or local records. */
'use strict';
const assert = require('node:assert/strict');
const path = require('node:path');
const {pathToFileURL} = require('node:url');
const {chromium} = require('playwright-core');
const P = require('../Web/paths.js');

async function run(browser) {
  const page = await browser.newPage({viewport: {width: 1370, height: 940}});
  page.setDefaultTimeout(7500);
  const errors = [];
  page.on('pageerror', e => errors.push(e.message));
  await page.addInitScript(() => {
    window.officeLighting = {mode: 'day', night: false};
    window.officeMotion = false;
    window.calls = [];
    const states = ['working', 'working', 'working', 'working', 'blocked',
      'collaborating', 'collaborating', 'idle'];
    window.people = states.map((status, i) => ({
      name: 'Colleague ' + i, id: 'person' + i, project: 'demo', avatar: i, lead: i === 0,
      role: i === 3 ? 'Research' : 'Developer', status, turn: 'Sample', log: [],
      summary: 'Task ' + i, task: 'Office test', last: Date.now(), elapsed: 11,
    }));
    window.webkit = {messageHandlers: {office: {postMessage: async msg => {
      if (msg === 'snapshot') return {
        projects: [{id: 'demo', active: 6, name: 'Studio'}], now: Date.now(),
        agents: window.people, events: [],
      };
      window.calls.push(msg);
    }}}};
  });
  const click = selector => page.locator(selector).click();
  const chats = () => page.evaluate(() => calls.filter(c => c.startsWith('talk:')));
  const position = () => page.evaluate(() => {
    const {left, top} = document.querySelector('#boss').style;
    return [parseFloat(left) * .2, parseFloat(top) * .128];
  });
  await page.goto(pathToFileURL(path.resolve(__dirname, '../Web/index.html')).href);
  await page.locator('.agent').first().waitFor();
  assert.equal(await page.locator('.agent').count(), 8);
  assert.deepEqual(await page.locator('.agent').evaluateAll(nodes => nodes.map(n =>
    n.classList.contains('face-right'))), [true, false, false, true, false, true, false, false]);
  // With motion off each press moves exactly one step. Search and dialogs
  // keep their own keyboard behaviour and Enter cannot chat at a distance.
  const press = key => page.keyboard.press(key);
  const origin = await position();
  await page.focus('#search');
  await press('ArrowRight');
  await press('Enter');
  assert.deepEqual(await position(), origin);
  await press('Escape');
  await click('#appearance');
  await press('ArrowRight');
  assert.deepEqual(await position(), origin);
  await press('Escape');
  await page.focus('.pan');
  await press('Enter');
  await press('Shift+ArrowLeft');
  assert.deepEqual(await position(), origin);
  await press('ArrowRight');
  assert.ok(Math.abs((await position())[0] - origin[0] - .32) < .001);
  await press('ArrowLeft');
  assert.deepEqual(await position(), origin);
  await click('#live');
  await press('ArrowRight');
  assert.deepEqual(await position(), origin);
  await click('#live');
  assert.deepEqual(await chats(), []);
  for (let i=0; i<4; i++) await click('#in');
  for (let i=0; i<23; i++) await press('ArrowRight');
  assert.equal(await page.getAttribute('#nearby-chat', 'data-id'), 'person7');
  assert.ok(await page.locator('.pan').evaluate(pan => {
    const r = pan.getBoundingClientRect();
    return pan.scrollLeft > 0 && ['#boss-status', '.nearby .figure'].every(selector => {
      const box = pan.querySelector(selector).getBoundingClientRect();
      return box.left >= r.left && box.right <= r.right && box.top >= r.top && box.bottom <= r.bottom;
    });
  }), 'Zoomed view lost the manager or the nearby lounge occupant');
  await click('.filters button[data-status="working"]');
  await page.focus('.pan');
  await press('Enter');
  assert.equal(await page.isVisible('#nearby-chat'), false);
  assert.deepEqual(await chats(), [], 'A hidden colleague received a chat request');
  await click('.filters button[data-status="all"]');
  await click('#percent');
  await click('#paths');
  const box = await page.locator('.scene').boundingBox();
  const step = (x, y) => page.mouse.click(box.x + x * box.width / 20, box.y + y * box.height / 12.8);
  const start = await position();
  await step(5.77, 5.64);
  assert.deepEqual(await position(), start, 'The desk must reject a walk');
  await step(4.005, P.aisle);
  assert.ok(P.distance(await position(), [4.005, P.aisle]) < .02);
  await click('#paths');
  // Install before motion schedules a frame. A pending native frame from
  // a cancelled visit cannot be advanced by the simulated clock.
  await page.clock.install();
  await click('#motion');
  await click('#visit');
  await click('[data-id=person4].agent');
  await page.keyboard.press('Escape');
  assert.equal(await page.isVisible('#cancel-walk'), false);
  assert.deepEqual(await chats(), []);

  // Advance simulated frames while preserving the motion controller's actual
  // requestAnimationFrame callbacks, including corners and seat handoffs.
  const expected = [];
  const hold = async (key, ms) => {
    await page.keyboard.down(key);
    await page.clock.runFor(ms);
    await page.keyboard.up(key);
  };
  await hold('ArrowUp', 1100);
  assert.ok(P.distance(await position(), P.places[0].guest) < .001);
  assert.equal(await page.getAttribute('#nearby-chat', 'data-id'), 'person0');
  assert.equal(await page.locator('.agent.nearby').getAttribute('data-id'), 'person0');
  assert.deepEqual(await chats(), []);
  await page.keyboard.down('Enter');
  await page.keyboard.down('Enter');
  await page.keyboard.up('Enter');
  expected.push('talk:person0');
  assert.deepEqual(await chats(), expected);
  await click('#nearby-chat');
  expected.push('talk:person0');
  assert.deepEqual(await chats(), expected);
  await page.keyboard.down('ArrowDown');
  await page.clock.runFor(270);
  await page.evaluate(() => dispatchEvent(new Event('blur')));
  const stopped = await position();
  await page.clock.runFor(400);
  await page.keyboard.up('ArrowDown');
  assert.deepEqual(await position(), stopped);
  assert.equal(await page.isVisible('#nearby-chat'), false);
  // Steering interrupts an automatic visit and prevents the planned handoff.
  await page.evaluate(() => {
    document.querySelector('#visit').click();
    document.querySelector('.agent[data-id=person4]').click();
  });
  await hold('ArrowDown', 950);
  await page.clock.runFor(1000);
  assert.equal(await page.isVisible('#cancel-walk'), false);
  assert.deepEqual(await chats(), expected);
  for (const i of [5, 7, 2, 0, 1, 3, 4, 6]) {
    const id = 'person' + i;
    await page.evaluate(id => {
      document.querySelector('#visit').click();
      document.querySelector('.agent[data-id=' + id + ']').click();
    }, id);
    expected.push('talk:' + id);
    for (let j = 0; j < 30 && (await chats()).length < expected.length; j++)
      await page.clock.runFor(280);
    assert.deepEqual(await chats(), expected);
    const seat = P.places[i === 7 ? 8 : i];
    assert.ok(P.distance(await position(), seat.guest) < .001, 'Unexpected visit stop for ' + id);
  }
  const order = kind => page.evaluate(kind => {
    document.querySelector('#cafe').click();
    document.querySelector('[data-serve=' + kind + ']').click();
  }, kind);
  await order('coffee');
  const phases = new Set();
  for (let i = 0; i < 68; i++) {
    await page.clock.runFor(280);
    phases.add(await page.getAttribute('#cafe', 'data-phase'));
    if (await page.isHidden('#cancel-walk')) break;
  }
  assert.deepEqual([...phases], ['idle', 'grind', 'brew', 'steam', 'ready']);
  assert.ok(P.distance(await position(), P.manager) < .001);
  await order('granola');
  await page.clock.runFor(6500);
  assert.equal(await page.getAttribute('#boss', 'data-pose'), 'snack');
  await page.clock.runFor(6200);
  assert.equal(await page.getAttribute('#boss', 'data-pose'), 'stand');
  await page.evaluate(() => {
    document.querySelector('#visit').click();
    document.querySelector('.agent[data-id=person0]').click();
    window.people = people.slice(1);
    dispatchEvent(new Event('office-tick'));
  });
  await page.clock.runFor(6000);
  assert.deepEqual(await chats(), expected, 'An agent who left should never receive a visit');
  assert.deepEqual(errors, []);
  console.log('PASS. Keyboard, nearby chat, focus, pause, screen orientation, path clicks, cancellation, eight visits, café and departure.');
}

(async () => {
  const browser = await chromium.launch({executablePath: process.env.CHROMIUM,
    args: ['--allow-file-access-from-files']});
  try { await run(browser); }
  finally { await browser.close(); }
})().catch(error => { console.error(error); process.exitCode = 1; });

/* Run with playwright-core and CHROMIUM. All data and native handoffs stay in this test. */
'use strict';
const assert = require('node:assert/strict');
const path = require('node:path');
const {pathToFileURL} = require('node:url');
const {chromium} = require('playwright-core');

const uuid = n => '01900000-0000-7000-8000-' + String(n).padStart(12, '0');
const studio = 'Studio <North> & Co';
const studioTeam = [20, 21, 22, 23, 24, 25, 26, 27, 30, 31].map(uuid);
const archive = 'Archive and research for an exceptionally long project name';

function fixture() {
  const root = (index, label, available = true) => ({index, label, available});
  const floors = [
    {id: 'p1', name: studio, roots: [root(0, 'studio')]},
    {id: 'p2', name: archive, roots: [root(0, 'papers'), root(1, 'drafts')]},
    {id: 'p3', name: 'New project', roots: [root(0, 'new')]},
    {id: 'p4', name: 'Offline drive', roots: [root(0, 'unmounted', false)]},
  ];
  floors.forEach(f => f.revision = 'r' + f.id);
  const agents = [], projects = [], events = [];
  function thread(floor, number, name, states) {
    const id = uuid(number), last = Date.now();
    const active = states.filter(state => ['working', 'collaborating'].includes(state)).length;
    projects.push({id, floor, name, active, last});
    states.forEach((status, i) => {
      const n = number + i, agent = uuid(n);
      const event = {agent, time: last, message: 'checked sample ' + n};
      events.push(event);
      agents.push({id: agent, name: 'Worker ' + n, floor, project: id, lead: i === 0,
        role: i ? 'Developer' : 'Lead', avatar: n % 16, summary: name, task: name,
        turn: 'Sample', status, log: [event], last, elapsed: 40});
    });
  }
  thread('', 10, 'Standalone task', ['working']);
  thread('p1', 20, 'Design review', Array(8).fill('collaborating'));
  thread('p1', 30, 'Verify release', ['blocked', 'idle']);
  thread('p2', 40, 'Sort manuscripts', ['working']);
  thread('p4', 50, 'Waiting on drive', ['idle']);
  const saved = {id: uuid(60), project: uuid(60), lead: true, role: 'Lead', name: 'Old lead',
    title: 'A conversation from last week', last: Date.now() - 7 * 86400000};
  return {snapshot: {floors, agents, projects, events}, saved};
}

async function run(browser) {
  const page = await browser.newPage({viewport: {width: 1370, height: 940}});
  page.setDefaultTimeout(7500);
  const errors = [];
  page.on('pageerror', err => errors.push(err.message));
  await page.addInitScript(({snapshot, saved}) => {
    window.officeMotion = false;
    window.officeLighting ??= {mode: 'day', night: false};
    window.officeFloorPrefs ??= {selected: '', inactive: []};
    window.fixture = snapshot;
    window.calls = [];
    window.webkit = {messageHandlers: {office: {postMessage: async msg => {
      if (msg === 'snapshot') return {...structuredClone(snapshot), now: Date.now()};
      window.calls.push(msg);
      if (msg.startsWith('roster:')) return msg === 'roster:p1' ? [saved] : [];
      return true;
    }}}};
  }, fixture());
  const click = selector => page.locator(selector).click();
  const floor = id => '#floor-list [data-floor="' + id + '"]';
  const selected = id => page.locator(floor(id) + '[aria-current="true"]').waitFor();
  const agents = () => page.locator('.scene .agent').evaluateAll(nodes => nodes.map(n => n.dataset.id).sort());
  const calls = prefix => page.evaluate(p => window.calls.filter(c => c.startsWith(p)), prefix);
  const tick = () => page.evaluate(() => dispatchEvent(new Event('office-tick')));
  const close = () => page.keyboard.press('Escape');
  const checkbox = id => page.locator('#modal input[data-project-id="' + id + '"]');
  await page.goto(pathToFileURL(path.resolve(__dirname, '../Web/index.html')).href);
  await page.locator(floor('p1')).waitFor();
  assert.equal(await page.locator('#floor-list [data-floor]').first().getAttribute('data-floor'), '');
  await click(floor(''));
  await selected('');
  assert.deepEqual(await agents(), [uuid(10)]);
  await click('#start-work');
  assert.deepEqual(await calls('new-chat'), ['new-chat']);
  await click('#compose');
  assert.deepEqual(await calls('new-chat'), ['new-chat', 'new-chat']);

  // Two conversations share one project. Its overflow rooms must never acquire
  // another project's workers, even when Codex refreshes mid-navigation.
  await click(floor('p1'));
  await selected('p1');
  assert.equal(await page.textContent('#floor-name'), studio);
  assert.equal(await page.locator('#project-list [data-filter]').count(), 2);
  // Switching floors mid-visit must cancel the pending chat, even if a refresh follows.
  await page.evaluate(() => {
    const tap = selector => document.querySelector(selector).click();
    tap('#motion');
    tap('#visit');
    tap('.scene .agent');
    if (!document.querySelector('#boss.walking')) throw Error('Visit did not start');
    tap('#floor-list [data-floor="p2"]');
    tap('#motion');
  });
  await tick();
  await selected('p2');
  assert.equal(await page.isHidden('#cancel-walk'), true);
  assert.deepEqual(await calls('talk:'), []);
  await click(floor('p1'));
  for (const scene of ['nordic', 'garden', 'orbit', 'office']) {
    assert.equal(await page.locator('#scenery, .room-swatch').count(), 0);
    await click('#settings');
    assert.equal(await page.textContent('#dialog-title'), 'Settings');
    assert.equal(await page.textContent('#office-design'), 'Office design');
    await click('.scene-choice[data-scene="' + scene + '"]');
    await page.locator('html[data-scene="' + scene + '"]').waitFor();
    for (const night of [true, false]) {
      await page.evaluate(night => {
        window.officeLighting = {mode: 'auto', night};
        dispatchEvent(new Event('office-lighting'));
      }, night);
      await page.waitForFunction(night => {
        const room = document.querySelector(night ? '.room.night-room' : '.room.day-room');
        return room.naturalWidth && getComputedStyle(room).opacity === '1' &&
          document.documentElement.dataset.theme === (night ? 'night' : 'day');
      }, night);
      await selected('p1');
      assert.equal(await page.textContent('#floor-name'), studio);
    }
  }
  await click('#activity-tab');
  const events = await page.locator('#feed [data-inspect]').evaluateAll(nodes => nodes.map(n => n.dataset.inspect));
  assert.ok(events.length && events.every(id => studioTeam.includes(id)), 'Activity leaked from another floor');
  await click('#threads-tab');
  // The keyboard command works even when Threads is selected and View all is hidden.
  await page.evaluate(() => dispatchEvent(new CustomEvent('office-command', {detail: 'new'})));
  await click('#roster [data-inspect="' + uuid(21) + '"]');
  await page.locator('#drawer[open]').waitFor();
  await page.evaluate(() => dispatchEvent(new CustomEvent('office-command', {detail: 'history'})));
  await page.locator('#modal[open] #all-events').waitFor();
  assert.equal(await page.textContent('#dialog-title'), 'Activity · ' + studio);
  await close();
  assert.match(await page.textContent('#page'), /Room\s*1\s*\/\s*2/i);
  const first = await agents();
  await click('#next');
  await tick();
  assert.match(await page.textContent('#page'), /Room\s*2\s*\/\s*2/i);
  const second = await agents();
  assert.deepEqual([...first, ...second].sort(), studioTeam);
  await click('.filters [data-status="blocked"]');
  assert.deepEqual(await agents(), [uuid(30)]);
  await click('.filters [data-status="all"]');
  await click('#start-work');
  assert.deepEqual(await calls('start:'), ['start:p1:0:rp1']);
  assert.equal(await page.textContent(floor('p1') + ' .level-total'), '8/10');
  await click('#floor-roster');
  await page.locator('#saved-agents [data-resume]').waitFor();
  await page.fill('#floor-search', 'unknown agent');
  assert.equal(await page.locator('#saved-agents [data-resume]').count(), 0);
  await page.fill('#floor-search', 'LAST WEEK');
  await click('#modal [data-resume="' + uuid(60) + '"]');
  assert.deepEqual(await calls('roster:'), ['roster:p1']);
  assert.deepEqual(await calls('resume:'), ['resume:p1:' + uuid(60)]);

  await page.fill('#search', 'Sort manuscripts');
  await page.keyboard.press('Enter');
  await page.locator('#drawer[open]').waitFor();
  await selected('p2');
  assert.deepEqual(await agents(), [uuid(40)]);
  await close();
  await click('#start-work');
  await page.locator('#modal [data-root-index="1"]').waitFor();
  await close();
  assert.deepEqual(await calls('start:'), ['start:p1:0:rp1'], 'Cancelling a folder must not open a chat');
  await click('#start-work');
  await click('#modal [data-root-index="1"]');
  assert.deepEqual(await calls('start:'), ['start:p1:0:rp1', 'start:p2:1:rp2']);
  await click(floor('p4'));
  assert.equal(await page.isDisabled('#start-work'), true);
  await click(floor('p3'));
  assert.deepEqual(await agents(), []);
  await click('#start-work');
  assert.deepEqual(await calls('start:'), ['start:p1:0:rp1', 'start:p2:1:rp2', 'start:p3:0:rp3']);
  assert.deepEqual(await calls('talk:'), []);
  // Opening the composer should not invent a worker. The new chat joins the
  // selected project once a real turn would arrive in the next poll.
  assert.deepEqual(await agents(), []);
  await page.evaluate(id => {
    const now = Date.now(), floor = 'p3', name = 'Fresh brief';
    fixture.projects.push({id, floor, name, last: now, active: 1});
    fixture.agents.push({id, floor, project: id, name: 'New lead', lead: true, role: 'Lead',
      status: 'working', turn: 'Sample', last: now, elapsed: 0, summary: name, task: name, log: []});
    dispatchEvent(new Event('office-tick'));
  }, uuid(70));
  await page.locator('.scene .agent[data-id="' + uuid(70) + '"]').waitFor();
  await selected('p3');
  assert.deepEqual(await agents(), [uuid(70)]);

  // Hide a project, repeat a live poll, then reload with the exact native
  // preference payload. Hidden workers must not appear on Others or in search.
  await click('#manage-floors');
  assert.equal(await checkbox('p1').isChecked(), true);
  await checkbox('p1').uncheck();
  await close();
  assert.equal(await page.isVisible(floor('p1')), true, 'Escape must discard unsaved visibility changes');
  await click('#manage-floors');
  assert.equal(await checkbox('p1').isChecked(), true);
  await checkbox('p1').uncheck();
  await click('#save-floors');
  await tick();
  await selected('p3');
  assert.equal(await page.isVisible(floor('p1')), false);
  const prefs = JSON.parse((await calls('floors:')).at(-1).slice('floors:'.length));
  assert.deepEqual(prefs, {selected: 'p3', inactive: ['p1']});
  await page.addInitScript(value => {
    window.officeFloorPrefs = value;
    window.officeLighting = {mode: 'night', night: true};
  }, prefs);
  await page.setViewportSize({width: 740, height: 670});
  await page.reload();
  await selected('p3');
  assert.equal(await page.isVisible(floor('p1')), false);
  await click(floor(''));
  assert.deepEqual(await agents(), [uuid(10)]);
  await page.fill('#search', 'Design review');
  assert.equal(await page.locator('#matches .result').count(), 0);
  await close();
  await click('#manage-floors');
  assert.equal(await checkbox('p1').isChecked(), false);
  await click('#show-every');
  assert.equal(await checkbox('p1').isChecked(), true);
  await click('#save-floors');
  await click('#floor-switcher');
  await click('#modal [data-floor="p2"]');
  assert.equal(await page.textContent('#floor-name'), archive);
  assert.equal(await page.getAttribute('html', 'data-theme'), 'night');
  assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth + 1));
  await page.evaluate(id => dispatchEvent(new CustomEvent('office-inspect', {detail: id})), uuid(27));
  await page.locator('#drawer[open]').waitFor();
  await selected('p1');
  assert.ok((await agents()).includes(uuid(27)), 'The menu should navigate to the correct room');
  await close();
  await click('#floor-switcher');
  await click('#manage-here');
  await click('#hide-every');
  await click('#save-floors');
  await selected('');
  assert.equal(await page.locator('#floor-list [data-floor]').count(), 1);
  assert.deepEqual(await agents(), [uuid(10)], 'Deactivating the selected floor should show Others');
  assert.deepEqual(errors, []);
  console.log('PASS. Project floors, rooms, chat handoffs, saved agents, visibility, navigation, cancelled visits, day and night in all scenes, and narrow layout.');
}

(async () => {
  const browser = await chromium.launch({executablePath: process.env.CHROMIUM,
    args: ['--allow-file-access-from-files']});
  try { await run(browser); }
  finally { await browser.close(); }
})().catch(error => { console.error(error); process.exitCode = 1; });

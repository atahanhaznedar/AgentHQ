/* Synthetic questions only. Advance the clock through each leg of the trip. */
'use strict';
const assert = require('node:assert/strict');
const path = require('node:path');
const {pathToFileURL} = require('node:url');
const {chromium} = require('playwright-core');
const P = require('../Web/paths.js');

async function run(browser) {
  const page = await browser.newPage({viewport: {width: 1370, height: 900}});
  const errors = [];
  page.on('pageerror', e => errors.push(e.message));
  await page.clock.install();
  await page.addInitScript(() => {
    window.officeMotion = true;
    window.officeLighting = {mode: 'day', night: false};
    window.calls = [];
    window.team = ['Mila', 'Isaac', 'Zoe'].map((name,i) => ({name, id: 'a' + i,
      role: 'Lead', lead: true, floor: 'studio', project: 'p' + i, status: 'working',
      turn: 'In progress', log: [], elapsed: 10, task: 'Testing', summary: 'Testing', last: Date.now()}));
    window.webkit = {messageHandlers: {office: {postMessage: async msg => {
      if (msg === 'snapshot') return {now: Date.now(), floors: [{id:'studio', name:'Studio'}],
        projects: team.map(a => ({id:a.project, name:a.task, floor:a.floor, active:1})),
        agents: structuredClone(team), events:[]};
      calls.push(msg);
    }}}};
  });
  const button = i => '.agent[data-id="a' + i + '"]';
  const position = selector => page.locator(selector).evaluate(node =>
    [parseFloat(node.style.left) * .2, parseFloat(node.style.top) * .128]);
  const arrivals = () => page.locator('[data-visit=asking]').count();
  const advance = ms => page.clock.runFor(ms);
  const tick = () => page.evaluate(() => dispatchEvent(new Event('office-tick')));
  const request = async (i, key, kind = 'question') => {
    await page.evaluate(({i, key, kind}) => {
      team[i].attention = key ? {kind, key, text:'Review <draft> ' + key + '?'} : null;
      dispatchEvent(new Event('office-tick'));
    }, {i,key,kind});
  };
  const chats = () => page.evaluate(() => calls.filter(c => c.startsWith('talk:')));
  const wait = async (i, state) => {
    for(let k=0;k<52;k++) {
      if ((await page.getAttribute(button(i),'data-visit')) === state) return;
      await advance(275);
    }
    throw Error('Expected ' + state + ' for ' + i + ', got ' + await page.getAttribute(button(i),'data-visit'));
  };
  await page.goto(pathToFileURL(path.resolve(__dirname, '../Web/index.html')).href);
  await page.locator(button(0)).waitFor();
  await page.clock.pauseAt(new Date(await page.evaluate(() => Date.now()+100)));
  const seat = await position(button(0));
  await request(0,'first');
  await wait(0,'coming');
  await request(1,'second','failed');
  await page.keyboard.down('ArrowRight');
  await advance(800);
  await page.keyboard.up('ArrowRight');
  await wait(0,'asking');
  const stop = await position(button(0)), manager = await position('#boss');
  assert.ok(P.distance(stop,manager) > .9 && P.distance(stop,manager) < 1.6);
  assert.ok(P.distance(P.nearest(stop),stop) < .002);
  assert.equal(await arrivals(),1);
  assert.match(await page.textContent(button(0)+' .visit-question'),/Review <draft> first/);
  assert.equal(await page.getAttribute('#nearby-chat','data-id'),'a0');
  assert.equal(await page.textContent('#nearby-name'),'Answer Mila');
  assert.match(await page.textContent(button(0)+' .visit-question'),/Enter to answer/);
  await page.evaluate(() => document.querySelector('.agent[data-id="a0"]').click());
  assert.match(await page.textContent('[data-talk-open]'),/Answer question/);
  await page.keyboard.press('Escape');
  await tick();
  await advance(7500);
  assert.equal(await page.getAttribute(button(0),'data-visit'),'asking');
  assert.equal(await page.isVisible('#cancel-walk'), false);
  await page.focus('.pan');
  await page.keyboard.press('Enter');
  assert.deepEqual(await chats(),['talk:a0']);
  await page.keyboard.press('Escape');
  await page.evaluate(() => {
    team[0].status = 'stale';
    const visitor = team.shift();
    for (let i=3;i<9;i++) team.push({...team[1], id:'a'+i, project:'p'+i});
    team.push(visitor);
  });
  await tick();
  await page.clock.fastForward(1800000);
  assert.equal(await page.getAttribute(button(0),'data-visit'),'asking');
  assert.equal(await page.getAttribute(button(1),'data-visit'),null);
  await page.keyboard.down('ArrowLeft');
  await advance(800);
  await page.keyboard.up('ArrowLeft');
  await wait(0,'asking');
  assert.ok(P.distance(await position('#boss'),manager) > 1.6);
  assert.ok(P.distance(await position(button(0)),await position('#boss')) < 1.6);
  await page.evaluate(() => {
    team.unshift(team.pop());
    team.length = 3;
    team[0].status = 'working';
  });
  await request(0,null);
  await wait(0,'returning');
  await wait(0,null);
  assert.ok(P.distance(await position(button(0)),seat)<.001);
  assert.equal(await page.getAttribute(button(0),'data-pose'),'work');
  await wait(1,'asking');
  assert.deepEqual(await chats(),['talk:a0']);
  await page.focus('.pan');
  await page.keyboard.press('Enter');
  assert.deepEqual(await chats(),['talk:a0','talk:a1']);
  assert.equal(await page.getAttribute(button(1),'data-visit'),'asking');
  await page.evaluate(() => document.getElementById('cancel-walk').click());
  await wait(1,null);
  await tick();
  await advance(1600);
  assert.equal(await page.locator('.agent[data-visit]').count(),0);
  await request(1,null);
  await request(0,'third');
  await advance(250);
  await request(0,null);
  await wait(0,null);
  assert.equal(await arrivals(),0);
  const talk = state => page.evaluate(state => dispatchEvent(new CustomEvent('office-talk',
    {detail:{id:'a1',state,text:''}})),state);
  await talk('approval');
  await wait(1,'asking');
  await talk('chat');
  await talk('thinking');
  await talk('typing');
  await advance(8600);
  assert.equal(await page.getAttribute(button(1),'data-visit'),'asking');
  await talk('approvalResolved');
  await wait(1,null);
  await page.evaluate(() => document.getElementById('motion').click());
  await request(2,'fourth');
  assert.equal(await page.locator(button(2)+' .question-mark').isVisible(), true);
  assert.equal(await page.locator('.agent[data-visit]').count(),0);
  await page.evaluate(() => document.getElementById('motion').click());
  await wait(2,'asking');
  await page.evaluate(() => document.querySelector('#floor-list [data-floor=""]').click());
  await advance(9000);
  assert.equal(await page.locator('.agent').count(),0);
  await page.evaluate(() => document.querySelector('#floor-list [data-floor="studio"]').click());
  await wait(2,'asking');
  await request(2,null);
  await wait(2,null);
  assert.deepEqual(await chats(),['talk:a0','talk:a1']);
  assert.deepEqual(errors,[]);
  console.log('PASS. 30-minute wait, busy rooms, moving manager, queue, original desk, chat, approval, motion off and floor changes.');
}
(async () => {
  const browser = await chromium.launch({executablePath:process.env.CHROMIUM,
    args:['--allow-file-access-from-files']});
  try { await run(browser); } finally { await browser.close(); }
})().catch(error => { console.error(error); process.exitCode = 1; });

/* Spatial actions are local illustrations. Only an explicit visit opens chat.
   Status, time, assignment and the Codex transcript stay under native control. */
(() => {
  'use strict';
  const P = window.OfficePaths;
  const leg = (to, label) => ({to, label});
  const wait = (pose, seconds, phase, label) => ({pose, seconds, phase, label});
  const pathData = points => 'M' + points.map(p => p.join(',')).join(' L');
  const $ = sel => document.querySelector(sel);

  function create(scene, button, notify, chat) {
    const preference = matchMedia('(prefers-reduced-motion: reduce)');
    const crew = new Map();
    const boss = {el: $('#boss'), name: 'You', pos: P.manager, plan: [], personal: true};
    const note = $('#walk-note');
    const paths = $('#paths'), visit = $('#visit'), route = $('#route-line');
    const allPaths = $('#all-paths'), stop = $('#cancel-walk');
    allPaths.setAttribute('d', P.segments.map(pathData).join(' '));
    let requested = window.officeMotion !== false, enabled = requested && !preference.matches;
    let paused = true, timer, frame, lastFrame, next = 0, customer, target, choosing = false;
    let showPaths = false;
    const busy = () => document.hidden || !!document.querySelector('dialog[open]');
    const actors = () => [boss, ...crew.values()];
    const canWalk = () => enabled && !scene.matches('.split');
    const guest = e => e.seat.guest;

    function display(e) {
      const [x,y] = e.pos;
      const right = x > 11.57, split = scene.matches('.split');
      e.el.classList.toggle('east', right);
      e.el.classList.toggle('at-edge', x > 18.1);
      const left = split ? (right ? (x-11.57)/8.43 : x/11.57) : x/20;
      const top = split ? (right ? (1.106+y/8.43)/2.624 : y/11.57/2.624) : y/12.8;
      e.el.style.left = left * 100 + '%';
      e.el.style.top = top * 100 + '%';
    }
    function pose(e, kind) {
      e.el.dataset.pose = kind;
      e.el.classList.toggle('walking', ['left','right','up','down'].includes(kind));
      e.el.classList.toggle('roaming', !e.seated);
    }
    function rest(e) {
      e.plan = [];
      e.step = null;
      e.action = '';
      e.el.classList.remove('hold-step');
      e.seated = !e.personal;
      e.pos = e.personal ? e.pos : e.seat.home;
      pose(e, e.personal ? 'stand' : e.status === 'idle' ? 'snack' :
        (e.status === 'stale' || e.status === 'blocked') ? 'quiet' : 'work');
      display(e);
    }
    function releaseBar(e) {
      if (e !== customer) return;
      customer = null;
      window.CafeBar.setPhase('idle');
    }
    function showRoute(e) {
      const track = e?.step?.points;
      route.setAttribute('d', track?.length ? pathData([e.pos, ...track]) : '');
    }
    function controls() {
      const walking = actors().some(e => e.step?.points);
      const active = choosing || !!target || !!boss.step || !!customer;
      scene.classList.toggle('in-transit', walking);
      scene.classList.toggle('show-paths', showPaths || choosing);
      scene.classList.toggle('select-person', choosing);
      visit.setAttribute('aria-pressed', choosing);
      paths.setAttribute('aria-pressed', showPaths);
      stop.hidden = !active;
      const routeActor = boss.step ? boss : customer;
      showRoute(routeActor);
      const info = choosing ? 'Choose a colleague or click a path' :
        target ? 'Visiting ' + target.name :
        boss.step ? (boss.action || 'Walking') :
        customer ? customer.name + ' · ' + customer.action :
        showPaths ? 'Click a path to walk' : '';
      if (note.textContent !== info) note.textContent = info;
      note.title = info;
    }
    function start(e, plan, label) {
      if (e.seated) e.pos = e.seat.foot;
      e.seated = false;
      e.plan = plan;
      e.action = label;
      advance(e);
      sync();
    }
    function advance(e) {
      while ((e.step = e.plan.shift())) {
        const s = e.step;
        if (s.to) {
          if (s.label) {
            e.action = s.label;
            if (e === customer) window.CafeBar.setPhase('idle');
          }
          if (e.mealSeat) {
            e.pos = e.mealSeat.foot;
            e.mealSeat = null;
            e.seated = false;
          }
          s.points = P.route(e.pos, s.to);
          if (!s.points.length || !canWalk()) {
            e.pos = s.to;
            display(e);
            continue;
          }
          aim(e);
        } else {
          if (s.phase) window.CafeBar.setPhase(s.phase);
          e.action = s.label;
          if (s.seat || (s.pose === 'snack' && !e.personal)) {
            e.seated = true;
            e.mealSeat = s.seat;
            e.pos = (s.seat || e.seat).home;
          }
          display(e);
          pose(e, s.pose);
        }
        controls();
        return;
      }
      releaseBar(e);
      rest(e);
      controls();
    }
    function aim(e) {
      const [x,y] = e.step.points[0];
      pose(e, Math.abs(x-e.pos[0]) > Math.abs(y-e.pos[1]) ?
        x > e.pos[0] ? 'right' : 'left' : y > e.pos[1] ? 'down' : 'up');
    }
    function tick(now) {
      frame = 0;
      if (paused || busy()) return;
      // Only limit stride length. Brewing and eating keep their duration
      // even when a busy Mac presents fewer frames during the break.
      const elapsed = Math.max(0, (now-lastFrame)/1000);
      const dt = Math.min(.09, elapsed);
      lastFrame = now;
      for (const e of actors()) {
        const step = e.step;
        if (!step) continue;
        if (!step.points) {
          step.seconds -= elapsed;
          if (step.seconds <= 0) advance(e);
          continue;
        }
        const held = !e.personal && e !== target && e.hoverUntil > now;
        e.el.classList.toggle('hold-step', held);
        if (held) continue;
        const p = step.points[0], d = P.distance(e.pos,p);
        const speed = e.personal ? 3.65 : 2.85;
        if (!canWalk() || d <= speed * dt) {
          e.pos = step.points.shift();
          if (!step.points.length) advance(e);
          else aim(e);
        } else {
          const t = speed * dt / d;
          e.pos = e.pos.map((v,i) => v+(p[i]-v)*t);
        }
        display(e);
        if (e === boss || (e === customer && !boss.step)) showRoute(e);
      }
      finishVisit();
      if (actors().some(e => e.step)) frame = requestAnimationFrame(tick);
      else schedule(7000);
    }
    function finishVisit() {
      if (!target || boss.step || target.step || paused || busy()) return;
      const colleague = target;
      target = null;
      controls();
      if (!colleague.el.isConnected) return;
      colleague.el.classList.add('met');
      setTimeout(() => colleague.el.classList.remove('met'), 3200);
      chat(colleague.id);
    }
    function returnHome(e) {
      releaseBar(e);
      if (e.mealSeat) {
        e.pos = e.mealSeat.foot;
        e.mealSeat = null;
      }
      if (!e.personal && e.step && !e.seated && canWalk()) {
        start(e, [leg(e.seat.foot)], 'Returning');
      } else rest(e);
    }
    function cancel() {
      if (!choosing && !target && !boss.step && !customer) return false;
      choosing = false;
      target = null;
      if (customer) returnHome(customer);
      rest(boss);
      controls();
      return true;
    }
    function visitAgent(id) {
      const e = crew.get(id);
      if (!e) return notify('This colleague is no longer on this floor');
      if (paused) return notify('Resume the display to visit');
      cancel();
      target = e;
      if (e.step && (e.plan.length || e.step.to !== e.seat.foot)) returnHome(e);
      start(boss, [leg(guest(e))], 'Visiting');
      if (canWalk()) e.el.scrollIntoView({block:'nearest',inline:'nearest',behavior:'smooth'});
    }
    function serve(kind, id = '') {
      const e = id ? crew.get(id) : boss;
      if (!e) return notify('This colleague has left the floor');
      if (paused) return notify('Resume the display to take a break');
      cancel();
      customer = e;
      const coffee = kind === 'coffee';
      const plan = [leg(P.counter)];
      if (coffee) {
        plan.push(wait('reach',1.4,'grind','Grinding'), wait('reach',2.4,'brew','Brewing'),
          wait('reach',1.6,'steam','Steaming'), wait('sip',3.2,'ready','Coffee'));
      } else {
        plan.push(wait('reach',1.3,'granola','Granola'));
      }
      if (!e.personal) plan.push(leg(e.seat.foot, 'Returning'));
      if (!coffee) {
        const seat = e.personal && P.places.slice(7).find(s => ![...crew.values()].some(a => a.seat === s));
        if (seat) plan.push(leg(seat.foot, 'To the lounge'));
        plan.push({...wait('snack',4.4,'idle','Granola'), seat});
      }
      if (e.personal) plan.push(leg(P.manager, 'Returning'));
      start(e, plan, 'To the café');
    }
    function schedule(delay) {
      if (timer || frame || !canWalk() || paused || document.hidden || !crew.size) return;
      timer = setTimeout(() => {
        timer = null;
        if (paused || document.hidden || !enabled) return;
        if (busy() || choosing || target || customer || boss.step || document.activeElement?.id === 'search')
          return schedule(800);
        const available = [...crew.values()].filter(e => e.status !== 'blocked' && e.status !== 'stale'
          && !e.el.matches(':hover, :focus-visible, .chosen, .met, [data-talk]'));
        if (!available.length) return schedule(1500);
        const e = available[next % available.length];
        const kind = next++ % 4;
        if (kind === 0 || kind === 2) serve(kind === 0 ? 'coffee' : 'granola', e.id);
        else {
          const point = [e.seat.guest[0] > 10 ? 9.3 : 12.32, P.aisle];
          start(e, [leg(point), wait('stand',1.6,null,'Visiting'), leg(e.seat.foot)], 'Walking');
        }
      }, delay);
    }
    function stopLoop() {
      clearTimeout(timer);
      cancelAnimationFrame(frame);
      frame = timer = null;
    }
    function sync() {
      for (const [id,e] of crew) if (!e.el.isConnected) {
        releaseBar(e);
        crew.delete(id);
        if (target === e) {
          cancel();
          notify('Visit cancelled · agent left the floor');
        }
      }
      controls();
      if (paused || busy()) return;
      finishVisit();
      if (actors().some(e => e.step)) {
        clearTimeout(timer);
        timer = null;
        if (!frame) {
          lastFrame = performance.now();
          frame = requestAnimationFrame(tick);
        }
      } else schedule(1550);
    }
    function place(el, a, seat) {
      el.classList.toggle('front-desk', seat === P.places[3] || seat === P.places[4]);
      // The unmirrored typing pose looks to the left. At the team table
      // both colleagues look inwards, toward the shared notes.
      el.classList.toggle('face-right', [0, 3, 5].some(i => seat === P.places[i]));
      let e = crew.get(a.id);
      if (!e || e.el !== el) {
        e = {el, id:a.id, name:a.name, seat, status:a.status, hoverUntil:0};
        crew.set(a.id,e);
        el.addEventListener('pointermove', () => { e.hoverUntil = performance.now()+850; });
        el.addEventListener('pointerleave', () => { e.hoverUntil = 0; });
        rest(e);
      }
      e.name = a.name;
      const changed = e.status !== a.status;
      e.status = a.status;
      if (seat !== e.seat) {
        const old = e.seat;
        e.seat = seat;
        if (e === target) start(boss,[leg(guest(e))],'Visiting');
        if (canWalk() && !paused && (changed || e.step)) {
          if (e.seated) { e.seated = false; e.pos = old.foot; }
          releaseBar(e);
          start(e,[leg(seat.foot)],'Returning');
        } else { releaseBar(e); rest(e); }
      } else if (changed && !e.step) rest(e);
      else if (changed && (a.status === 'blocked' || a.status === 'stale')) returnHome(e);
      display(e);
      display(boss);
    }
    function setPaused(value) {
      if (paused === value) return;
      paused = value;
      if (value) stopLoop();
      else sync();
    }
    function toggle(on) {
      enabled = on;
      scene.classList.toggle('still', !on);
      button.setAttribute('aria-pressed', on);
      button.title = on ? 'Turn off office motion' : 'Turn on office motion';
      button.setAttribute('aria-label', button.title);
      stopLoop();
      cancel();
      for (const e of crew.values()) rest(e);
      controls();
      if (on) schedule(450);
    }
    button.onclick = () => {
      requested = !enabled;
      toggle(requested);
      notify(enabled ? 'Office motion on' : 'Office motion off');
      window.webkit.messageHandlers.office.postMessage(enabled ? 'animate' : 'still');
    };
    paths.onclick = () => {
      showPaths = !showPaths;
      paths.title = showPaths ? 'Hide walkable paths' : 'Show walkable paths';
      controls();
    };
    visit.onclick = boss.el.onclick = () => {
      if (paused) return notify('Resume the display to visit');
      if (!crew.size) return notify('No agents on this floor yet');
      const wasChoosing = choosing;
      cancel();
      choosing = !wasChoosing;
      controls();
    };
    stop.onclick = cancel;
    scene.addEventListener('click', event => {
      if (paused || (!showPaths && !choosing) || event.target.closest('button') || scene.matches('.split')) return;
      const r = scene.getBoundingClientRect();
      const p = [(event.clientX-r.left)*20/r.width,(event.clientY-r.top)*12.8/r.height];
      const q = P.nearest(p);
      if (P.distance(p,q) > .58) return notify('Choose a marked path or a colleague');
      cancel();
      start(boss,[leg(q)],'Walking');
    });
    preference.addEventListener('change', event => toggle(requested && !event.matches));
    document.addEventListener('close', sync, true);
    document.addEventListener('visibilitychange', () => document.hidden ? stopLoop() : sync());
    rest(boss);
    toggle(enabled);
    return {place, sync, setPaused, serve, visitAgent, cancel, choosing: () => choosing};
  }
  window.OfficeMotion = { create };
})();

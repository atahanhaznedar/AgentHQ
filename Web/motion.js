/* The paths are stage directions, never Codex events. A position is measured
   in the same 20 x 12.8 world units as the orthographic Blender scene. */
(() => {
  'use strict';
  const distance = (a, b) => Math.hypot(a[0] - b[0], a[1] - b[1]);
  const aisle = 6.05;

  // Exit next to the chair and clear the side of the table before turning.
  function exit([x, y]) {
    if (y < 5) {
      if (x > 12) {
        const side = x < 16 ? 12.46 : 18.99;
        return [[side, 4.12], [side, 5.84], [side + (x < 16 ? .34 : -.34), 6.45]];
      }
      const side = x < 4 ? 4 : x < 8 ? 7.5 : 10.97;
      return [[side - .19, 3.88], [side, 4.36], [side, aisle]];
    }
    if (x > 12) return [[x, 10.28], [18.42, 10.28], [18.84, 9.81], [18.84, 6.45]];
    if (x < 6) return [[4.92, 9.18], [5.41, 8.44], [5.41, aisle]];
    return [[7.37, 9.16], [6.69, 8.48], [6.69, aisle]];
  }

  // At most one ambient excursion at once. The stop is suggested by the latest
  // public step. The worker's real state, turn time and logs are untouched.
  function visit(entry) {
    const { home, el } = entry;
    const [x, y] = home;
    if (entry.status === 'idle') {
      return [[x, 10.27], [18.35, 10.27], [18.74, 9.61], [18.74, 8.6]];
    }
    const route = exit(home);
    const launch = route.at(-1)[0];
    const cue = el.dataset.action;
    let destination;
    if (cue === 'chat' || entry.status === 'collaborating') destination = x > 12 ? 15.55 : 13.41;
    else if (['read', 'search', 'image'].includes(cue)) destination = 2.67;
    else if (['plan', 'edit', 'terminal'].includes(cue)) destination = 9.09;
    else destination = x > 8 ? 5.82 : 10.22;
    if (Math.abs(destination - launch) < 1.8) destination = launch < 7 ? 8.79 : 5.82;
    if ((destination > 12) !== (launch > 12)) route.push([11.83, 6.26]);
    route.push([destination, destination > 12 ? 6.48 : aisle]);
    return route;
  }

  function create(scene, button, notify) {
    const preference = matchMedia('(prefers-reduced-motion: reduce)');
    let requested = window.officeMotion !== false;
    let enabled = requested && !preference.matches;
    let paused = true, timer, frame, lastFrame, next = 0;
    const entries = new Map();

    function move(entry, point) {
      entry.position = point;
      entry.el.classList.toggle('at-edge', point[0] > 18.1);
      entry.move(entry.el, ...point);
    }
    function settle(entry) {
      entry.trip = null;
      entry.el.classList.remove('walking', 'roaming', 'walk-left', 'at-stop', 'hold-step');
      move(entry, entry.home);
    }
    function start(entry, path, roundTrip) {
      const points = path.map(p => ({ p }));
      if (roundTrip) {
        points.at(-1).stop = true;
        for (const p of path.slice(0, -1).reverse()) points.push({ p });
        points.push({ p: entry.home });
      }
      entry.trip = { points, wait: 0 };
      entry.el.classList.add('roaming', 'walking');
      entry.el.classList.remove('at-stop');
      request();
    }
    function place(el, a, home, skin, project, split) {
      let e = entries.get(el);
      if (!e) {
        e = { el, home, status: a.status, position: home, hoverUntil: 0 };
        entries.set(el, e);
        el.addEventListener('pointermove', () => { e.hoverUntil = performance.now() + 1150; });
        el.addEventListener('pointerleave', () => { e.hoverUntil = 0; });
      }
      const was = e.home;
      const previousStatus = e.status;
      Object.assign(e, { home, status: a.status, move: project, split });
      if (e.skin !== skin) {
        e.skin = skin;
        const sheet = skin === 'quinn' ? 'quinn-ready' : skin;
        el.style.setProperty('--walk-cycle', 'url("assets/bots/' + sheet + '-walk.webp")');
      }
      if (!enabled || split || a.status === 'blocked' || a.status === 'stale') {
        settle(e);
      } else if (distance(was, home) > .01) {
        if (previousStatus !== a.status && !paused) {
          // A real handoff takes precedence over an illustrative walk.
          const departure = e.trip ? [[e.position[0], e.position[0] > 12 ? 6.45 : aisle]] : exit(was);
          start(e, [...departure, ...exit(home).reverse(), home], false);
        } else settle(e);
      } else if (!e.trip) move(e, home);
    }

    function advance(e, seconds, now) {
      const { trip, el } = e;
      const frozen = e.hoverUntil > now || el.matches(':focus-visible, .chosen');
      el.classList.toggle('hold-step', frozen);
      if (frozen) return;
      if (trip.wait > 0) {
        trip.wait -= seconds;
        if (trip.wait > 0) return;
        el.classList.add('walking');
        el.classList.remove('at-stop');
      }
      const target = trip.points[0];
      const p = e.position;
      const len = distance(p, target.p);
      const step = 2.48 * seconds;
      const dx = target.p[0] - p[0];
      if (Math.abs(dx) > .02) el.classList.toggle('walk-left', dx < 0);
      if (len <= step) {
        move(e, target.p);
        trip.points.shift();
        if (!trip.points.length) {
          settle(e);
        } else if (target.stop) {
          trip.wait = 1.65;
          el.classList.remove('walking');
          el.classList.add('at-stop');
        }
      } else {
        const amount = step / len;
        move(e, [p[0] + dx * amount, p[1] + (target.p[1] - p[1]) * amount]);
      }
    }

    function busy() {
      return !!document.querySelector('dialog[open]') || document.hidden;
    }
    function request() {
      if (!frame && !paused && enabled && !busy()) {
        lastFrame = performance.now();
        frame = requestAnimationFrame(tick);
      }
    }
    function tick(now) {
      frame = 0;
      if (paused || !enabled || busy()) return;
      const dt = Math.max(0, Math.min(.055, (now - lastFrame) / 1000));
      lastFrame = now;
      for (const e of entries.values()) if (e.trip) advance(e, dt, now);
      if (Array.from(entries.values()).some(e => e.trip)) {
        frame = requestAnimationFrame(tick);
      } else {
        scene.classList.remove('in-transit');
        schedule(2150);
      }
    }
    function schedule(delay) {
      if (timer || frame || !enabled || paused || document.hidden || !entries.size) return;
      timer = setTimeout(() => {
        timer = null;
        if (paused || !enabled || document.hidden) return;
        if (busy() || scene.matches('.split') || document.activeElement?.id === 'search') return schedule(600);
        const candidates = Array.from(entries.values()).filter(e =>
          ['working', 'collaborating', 'idle'].includes(e.status) &&
          !e.el.matches('.compact, :hover, :focus-visible, .chosen'));
        if (!candidates.length) return schedule(1300);
        const e = candidates[next++ % candidates.length];
        start(e, visit(e), true);
        scene.classList.add('in-transit');
      }, delay);
    }
    function stopLoop() {
      clearTimeout(timer);
      cancelAnimationFrame(frame);
      frame = timer = null;
    }
    function sync() {
      for (const el of entries.keys()) if (!el.isConnected) entries.delete(el);
      if (Array.from(entries.values()).some(e => e.trip)) {
        clearTimeout(timer);
        timer = null;
        request();
      } else {
        scene.classList.remove('in-transit');
        schedule(1000);
      }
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
      button.setAttribute('aria-pressed', String(on));
      button.title = on ? 'Turn off office motion' : 'Turn on office motion';
      button.setAttribute('aria-label', button.title);
      stopLoop();
      for (const e of entries.values()) settle(e);
      scene.classList.remove('in-transit');
      if (on) schedule(450);
    }
    button.onclick = () => {
      requested = !enabled;
      toggle(requested);
      notify(enabled ? 'Office motion on' : 'Office motion off');
      window.webkit.messageHandlers.office.postMessage(enabled ? 'animate' : 'still');
    };
    preference.addEventListener('change', event => toggle(requested && !event.matches));
    document.addEventListener('close', sync, true);
    document.addEventListener('visibilitychange', () => document.hidden ? stopLoop() : sync());
    toggle(enabled);
    return { place, sync, setPaused };
  }
  window.OfficeMotion = { create };
})();

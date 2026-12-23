/* Floor coordinates are the projection used by BuildTools/miniature.py.
   The same edges drive routing, destinations and the visible path overlay.
   Points on the graph describe feet, not the centre of a person's sprite. */
(() => {
  'use strict';
  const distance = (a, b) => Math.hypot(a[0] - b[0], a[1] - b[1]);
  const aisle = 6.96;
  const manager = [7.28, aisle];
  // The barista faces right towards the grinder. The area directly below
  // the machine is behind the right arm of the sofa.
  const counter = [17.12, 7.72];
  const seats = [
    // Displayed seat, standing position clear of its chair, visitor stop.
    // The screens sit on the front edge, leaving room beside each chair.
    [[2.24, 3.98], [3.17, 3.78], [4.005, 3.78]],
    [[5.77, 3.98], [6.70, 3.66], [7.535, 3.66]],
    [[9.3, 3.98],  [10.23,3.78], [10.95, 3.78]],
    [[3.28, 9.49], [4.21, 9.23], [4.72, 9.23]],
    [[9.02, 9.49], [8.09, 9.23], [7.535, 9.23]],
    [[14.03,4.12], [13.35,3.91], [12.32,3.91]],
    [[17.42,4.12], [16.74,3.91], [16.05,3.91]],
  ];
  // Reach the lounge from the back. The seats face a low table, so neither
  // the cushions nor the space between table and sofa are walkable.
  const lounge = [14.16, 15.56, 16.96].map(x =>
    [[x, 9.15], [x - .8, 7.72], [x - .8, 7.46]]);
  const places = [...seats, ...lounge].map(([home, foot, guest]) => ({home, foot, guest}));
  const segments = [];
  const spine = new Map();
  function junction(x) {
    if (!spine.has(x)) spine.set(x, [x, aisle]);
    return spine.get(x);
  }
  function line(...points) {
    for (let i = 1; i < points.length; i++) segments.push([points[i-1], points[i]]);
  }
  const westMeeting = places[5], eastMeeting = places[6];
  for (const {foot, guest} of places) {
    line(foot, guest);
    if (guest !== eastMeeting.guest) line(guest, junction(guest[0]));
  }
  // Both meeting seats share the west entrance. Going straight down the
  // east side would walk behind the espresso machine.
  const back = 3.68;
  line(eastMeeting.guest, [eastMeeting.guest[0], back],
       [westMeeting.guest[0], back], westMeeting.guest);
  line(junction(counter[0]), counter);
  for (const x of [3.6, manager[0], 9.3]) junction(x);
  line(...[...spine.values()].sort((a,b) => a[0] - b[0]));

  // All edges are horizontal or vertical. Clamp exactly so that interrupting
  // a walk just short of a corner cannot merge the stop into the turn.
  const clamp = (v, a, b) => Math.min(Math.max(a,b), Math.max(Math.min(a,b), v));
  const same = (p, q) => p[0] === q[0] && p[1] === q[1];
  function project([x,y], [a,b]) {
    return [clamp(x, a[0], b[0]), clamp(y, a[1], b[1])];
  }
  function nearest(p) {
    return segments.map(edge => project(p, edge)).reduce((best,q) => distance(p,q)<distance(p,best) ? q : best);
  }

  // For keyboard movement, join touching collinear edges once. A long key
  // press can pass several junctions, while gaps in a corridor remain walls.
  const corridors = [0, 1].map(axis => {
    const parts = segments.filter(([a,b]) => a[axis] !== b[axis])
      .map(([a,b]) => ({fixed: a[1-axis], min: Math.min(a[axis], b[axis]), max: Math.max(a[axis], b[axis])}))
      .sort((a,b) => a.fixed - b.fixed || a.min - b.min);
    const runs = [];
    for (const part of parts) {
      const last = runs[runs.length-1];
      if (last && last.fixed === part.fixed && last.max === part.min) last.max = part.max;
      else runs.push(part);
    }
    return runs;
  });
  const headings = {left: [0,-1], right: [0,1], up: [1,-1], down: [1,1]};
  const contains = (run, v) => run.min <= v && v <= run.max;
  function steer(position, direction, step) {
    if (!(step > 0) || !Array.isArray(headings[direction])) return position;
    const [axis, sign] = headings[direction], cross = 1 - axis;
    const next = position.slice();
    const across = corridors[cross].find(run =>
      run.fixed === position[axis] && contains(run, position[cross]));
    let turn, gap = .45;
    for (const run of corridors[axis]) {
      if (!contains(run, position[axis])) continue;
      if (position[axis] === (sign > 0 ? run.max : run.min)) continue;
      const offset = run.fixed - position[cross];
      if (offset === 0) {
        next[axis] = clamp(position[axis] + sign * step, run.min, run.max);
        return next;
      }
      if (Math.abs(offset) <= gap && across && contains(across, run.fixed)) {
        turn = run.fixed;
        gap = Math.abs(offset);
      }
    }
    // Align along the connected cross aisle only. Stop at the corner so
    // even a large reduced-motion step cannot take a diagonal shortcut.
    if (turn !== undefined) {
      // Avoid spending a full frame closing a floating-point rounding gap.
      next[cross] = gap <= step + 1e-12 ? turn : position[cross] + Math.sign(turn - position[cross]) * step;
    }
    return next;
  }
  // Split any occupied edge at the current foot position. A retargeted walk
  // therefore always starts where the previous walk stopped, even mid-stride.
  function route(from, to) {
    const start = nearest(from), goal = nearest(to);
    const nodes = [], links = new Map();
    function node(p) {
      const match = nodes.find(q => same(p,q));
      if (match) return match;
      nodes.push(p);
      links.set(p, []);
      return p;
    }
    const a = node(start), b = node(goal);
    for (const edge of segments) {
      const points = [edge[0],edge[1],...[a,b].filter(p => same(p, project(p,edge)))]
        .map(node).sort((p,q) => distance(p,edge[0])-distance(q,edge[0]));
      for (let i=1; i<points.length; i++) {
        const p = points[i-1], q = points[i];
        if (p === q) continue;
        links.get(p).push(q);
        links.get(q).push(p);
      }
    }
    const prev = new Map([[a,null]]), queue = [a];
    // This floor is a tree, so each pair of points has one path.
    for (const p of queue) {
      if (p === b) break;
      for (const q of links.get(p)) if (!prev.has(q)) { prev.set(q,p); queue.push(q); }
    }
    if (!prev.has(b)) throw new Error('Unreachable floor destination');
    const steps = [];
    for (let p=b; p!==a; p=prev.get(p)) steps.unshift(p);
    return steps;
  }
  // Stop beside the manager on the incoming path, including around corners.
  function approach(from, managerPosition) {
    let remaining = 1.45, p = managerPosition;
    for (const q of route(managerPosition, from)) {
      const length = distance(p, q);
      if (length >= remaining) return p.map((v, i) => v + (q[i] - v) * remaining / length);
      remaining -= length;
      p = q;
    }
    if (distance(p, managerPosition) > .95) return p;
    return Object.keys(headings).map(dir => steer(managerPosition, dir, 1.4))
      .sort((a,b) => distance(b, managerPosition) - distance(a, managerPosition))[0];
  }
  const api = Object.freeze({segments, places, seats, lounge, nearest, distance, route, steer, approach, manager, counter, aisle});
  if (typeof module !== 'undefined') module.exports = api;
  else window.OfficePaths = api;
})();

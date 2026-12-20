// Run with node Tests/paths.cjs. No browser, artwork or packages required.
'use strict';
const assert = require('node:assert/strict');
const P = require('../Web/paths.js');
const equal = (a, b) => Math.abs(a - b) < 1e-8;
const same = (p, q) => equal(p[0], q[0]) && equal(p[1], q[1]);
const along = ([a, b], t) => a.map((v, i) => v + t * (b[i] - v));
const bounds = ([a, b]) => [
  Math.min(a[0], b[0]), Math.min(a[1], b[1]),
  Math.max(a[0], b[0]), Math.max(a[1], b[1])
];
const boxes = P.segments.map(bounds);
function within([x, y], [left, top, right, bottom]) {
  return x >= left - 1e-8 && x <= right + 1e-8 && y >= top - 1e-8 && y <= bottom + 1e-8;
}

// Independently project the shared Blender geometry from miniature.py and
// its four sets. Cover the largest variants, e.g. Nordic's oval table.
// The tabletop and the feet of a desk project to different positions.
const angle = 40 * Math.PI / 180;
const s = Math.sin(angle), c = Math.cos(angle);
const obstacles = [];
function block(name, x, floor, width, depth, height = 0) {
  const half = width / 2 + .15, extent = depth / 2 * s + .1; // shoe clearance
  obstacles.push([name, x - half, floor - extent - c * height, x + half, floor + extent]);
}
const deskHeight = 1.16;
// In workstation() the screens turn towards the chairs. Enclose the panel
// and rear shell, allowing for the higher desktop on the Nordic set.
const offset = .72, forward = .565;
const yaw = Math.atan2(offset, 1.57 + forward);
const screenWidth = 1.15 * Math.cos(yaw) + .18 * Math.sin(yaw);
const screenDepth = 1.15 * Math.sin(yaw) + .18 * Math.cos(yaw);
const screenTop = 1.196 + .731 + .81 / 2;
for (const [x, v, w, side] of [[2.24, 4.77, 2.5, 1], [5.77, 4.77, 2.5, -1], [9.3, 4.77, 2.5, -1],
                               [3.28, 10.28, 4.49, 1], [9.02, 10.28, 4.49, -1]]) {
  const floor = v + c * deskHeight;
  block('desk ' + x, x, floor, w, 1.87, deskHeight);
  block('chair ' + x, x, floor - s * 1.57, 1.48, 1.26, 1.98);
  block('monitor ' + x, x + side * offset, floor + s * forward, screenWidth, screenDepth, screenTop);
}
block('conference table', 15.725, 4.985 + c * deskHeight, 5.34, 2.34, deskHeight);
for (const x of [14.03, 17.42]) block('meeting chair', x, 4.29 + c * deskHeight, 1.4, 1.26);
const sofa = 9.54 + c * .86;
block('sofa', 15.555, sofa, 4.92, 2.08, 2.12);
block('low table', 15.555, sofa + s * 2.27, 3.35, 1.87, .84);
block('espresso counter', 18.755, 8.18, 2.45, 1.6, 2.83);
block('partition', 11.52, 4.36, .3, 5.9);
block('shelves', 1.63, 8.62, 3.2, 1.2, 3);
block('cabinet', 10.3, 8.51, 3.15, 1.16);
block('lamp', 12.59, 9.23, .79, 1.15);
block('planter', 5.95, 9.39, 1.06, 1.28);
block('flowers', 9.33, 8.35, 2.68, .47);
for (const x of [3.84, 9.74, 13.31, 17.54]) block('rear lantern', x, 2.52 + s * 1.03, .7, .7);
block('aisle lantern', 11.46, 6.21, .62, .62);
block('garden lantern', 11.65, 8.65, 1.04, 1.04);

// Every step must be contained in one rendered segment. Checking the entire
// segment for intersection therefore covers every point of the animation.
for (const [left, top, right, bottom] of boxes) {
  assert((left === right) !== (top === bottom), 'Expected a nonzero, axis-aligned edge');
  assert(left > 0 && right < 20 && top > 0 && bottom < 12.8);
  for (const [name, x1, y1, x2, y2] of obstacles) {
    assert(right < x1 || left > x2 || bottom < y1 || top > y2,
      'Walkway intersects ' + name + ' at ' + [left, top, right, bottom]);
  }
}

const vertices = [...new Map(P.segments.flat().map(p => [p.join(','), p])).values()];
assert.equal(vertices.length, P.segments.length + 1, 'Expected one tree');
assert.equal(P.places.length, 10);
for (const {home, foot} of P.places.slice(0, 5)) {
  assert(P.distance(home, foot) < 1, 'Desk walk should start beside the chair at ' + home);
}
assert.equal(P.places[1].guest[0], P.places[4].guest[0], 'Review exit must use the engineering aisle');
for (const p of [P.manager, P.counter, [9.3, P.aisle], [12.32, P.aisle],
                 ...P.places.flatMap(({foot, guest}) => [foot, guest])]) {
  assert(vertices.some(v => same(v, p)), 'Missing destination ' + p);
}
assert(same(P.nearest([18.8, 8.18]), P.counter), 'Machine must be reachable from the side');
assert(same(P.nearest([4.3, 5]), [4.005, 5]), 'A floor click should snap to the closest aisle');
const nearTurn = [4.005 - 1e-6, P.aisle];
assert.deepEqual(P.route(nearTurn, P.places[0].guest)[0], [4.005, P.aisle],
  'Even a last-instant interruption must visit the corner before turning');

// Interrupt a walk inside each edge, then redirect to every vertex and
// every other mid-stride position. Include turning around on the same edge.
const stops = [...vertices, ...P.segments.map(edge => along(edge, .37))];
for (const from of stops) {
  assert(same(P.nearest(from), from));
  for (const to of stops) {
    const steps = P.route(from, to);
    assert.equal(steps.length === 0, same(from, to));
    const visited = [from];
    for (const next of steps) {
      const p = visited.at(-1);
      assert(boxes.some(box => within(p, box) && within(next, box)), 'Off path ' + p + ' to ' + next);
      assert(!visited.some(v => same(next, v)), 'Walk doubled back at ' + next);
      visited.push(next);
    }
    assert(same(visited.at(-1), to), 'Incorrect endpoint ' + to);
  }
}
for (const edge of P.segments) {
  const from = along(edge, .8), to = along(edge, .2);
  const steps = P.route(from, to);
  assert(steps.length === 1 && same(steps[0], to), 'Should reverse directly inside ' + edge);
}
console.log('Verified', stops.length ** 2, 'routes and', P.segments.length, 'walkways clear of furniture.');

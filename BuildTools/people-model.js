/* Original miniature people. Geometry is in character-local coordinates.
   +Y points up, +Z faces the viewer, +X points to the viewer's right.
   Build-time only, called by people.cjs. */
const studio = (() => {
  const T = THREE;
  const { sin, cos, PI: pi, sqrt } = Math;
  const v = (x, y, z) => new T.Vector3(x, y, z);
  const UP = v(0, 1, 0);
  const blend = (a, b, f) => new T.Color('#' + a).lerp(new T.Color('#' + b), f).getHexString();
  const cream = 'fff6e8',
    ink = '202237',
    gold = 'efb456';
  // Skin, hair, coiffure, garment, fabric, trousers, accents, accessories.
  const team = [
    ['f3ac7f', '6a3726', 'bob', 'knit', '168877', '253448', 'ffbe44', 'stud'],
    ['c7784b', '302332', 'quiff', 'hood', 'ed7544', '354663', 'fff1cd', 'specs'],
    ['955439', '211929', 'curls', 'jacket', '7865cc', '3a2f50', 'ffbb43', 'hoops'],
    ['ffd0ac', 'bc5226', 'waves', 'shirt', '3c87c9', '24364c', 'eeb961', 'stubble'],
    ['f2bb93', '242030', 'bun', 'blouse', 'e94e65', '382c45', 'ffcd82', 'specs'],
    ['7e4028', '231824', 'fade', 'knit', 'e5ab21', '203548', '68c6bc', 'beard'],
    ['fbd1aa', 'd18a37', 'pony', 'jacket', '1d669b', '334463', 'f4aa21', 'hoops'],
    ['e9a47e', '322634', 'part', 'shirt', '4da587', '222a46', 'f0ae3f', ''],
    ['a96244', '21192b', 'puffs', 'hood', 'c14a7d', '25293b', 'ffe9ae', 'stud'],
    ['e4a178', '87828b', 'silver', 'blazer', '494979', '262642', '68d5c9', 'beardspecs'],
    ['ffc698', '932f24', 'wavesLong', 'knit', 'e78a26', '372842', '68dbc5', 'freckles'],
    ['c3845d', '362635', 'crop', 'jacket', '187f81', '263c56', 'ffb565', 'stubble'],
    ['f6bb91', '292337', 'fringe', 'blouse', '7753b3', '302747', 'f5b668', 'stud'],
    ['ffceb0', 'd69951', 'quiff', 'hood', '365da5', '283955', 'fa8857', ''],
    ['985136', '2f2032', 'twist', 'blazer', 'a63853', '462b41', 'f6b55b', 'hoops'],
    ['f0b68a', '594033', 'waves', 'shirt', 'a05139', '352d48', 'eec670', 'specs'],
    ['de9569', '392735', 'part', 'blazer', '1b3457', '1c2a43', 'f2af36', 'stubble'],
  ];
  const renderer = new T.WebGLRenderer({ antialias: true, alpha: true, preserveDrawingBuffer: true });
  renderer.setClearColor(0, 0);
  renderer.shadowMap.enabled = true;
  renderer.shadowMap.type = T.PCFSoftShadowMap;
  const scene = new T.Scene();
  function light(x, y, z, color, intensity) {
    const l = new T.DirectionalLight('#' + color, intensity);
    l.position.set(x, y, z);
    scene.add(l);
    return l;
  }
  scene.add(new T.HemisphereLight(0xfff9fa, 0xffd2c3, 1.52));
  const key = light(-3.2, 6.6, 4.35, 'fff4de', 2.24);
  key.target.position.y = 1.96;
  scene.add(key.target);
  key.castShadow = true;
  key.shadow.mapSize.set(1024, 1024);
  Object.assign(key.shadow.camera, { left: -2.3, right: 2.3, top: 2.5, bottom: -2.5, near: 1, far: 16 });
  key.shadow.normalBias = 0.012;
  key.shadow.bias = -0.00015;
  key.shadow.radius = 3;
  light(3.2, 2, 2.1, 'd2e6ff', 0.85);
  light(1, 3, -4, 'ffe4cc', 2.78);
  const cache = new Map(),
    sphere = new T.SphereGeometry(1, 28, 20);
  const mat = (color, finish = 'satin') => {
    const id = color + finish;
    if (!cache.has(id)) {
      const style = { satin: [0.63, 0], gloss: [0.28, 0.08], metal: [0.31, 0.48], cloth: [0.88, 0] }[finish];
      cache.set(id, new T.MeshStandardMaterial({ color: '#' + color, roughness: style[0], metalness: style[1] }));
    }
    return cache.get(id);
  };
  function add(parent, node, xyz) {
    node.position.set(...xyz);
    parent.add(node);
    return node;
  }
  const group = (parent, x = 0, y = 0, z = 0) => add(parent, new T.Group(), [x, y, z]);
  function mesh(parent, g, color, x, y, z, finish) {
    const o = new T.Mesh(g, mat(color, finish));
    o.castShadow = true;
    o.receiveShadow = true;
    return add(parent, o, [x, y, z]);
  }
  function oval(parent, col, x, y, z, w, h, d, tilt = 0, finish) {
    const o = mesh(parent, sphere, col, x, y, z, finish);
    o.scale.set(w, h, d);
    o.rotation.z = tilt;
    return o;
  }
  function ring(parent, col, x, y, z, r, wire, tilt = 0, finish = 'metal') {
    const o = mesh(parent, new T.TorusGeometry(r, wire, 10, 40), col, x, y, z, finish);
    o.rotation.x = tilt;
    return o;
  }
  function tube(parent, col, pts, radius, finish) {
    return mesh(
      parent,
      new T.TubeGeometry(new T.CatmullRomCurve3(pts.map(p => v(...p))), 18, radius, 9),
      col,
      0,
      0,
      0,
      finish
    );
  }
  function spun(parent, col, profile, depth = 1, finish) {
    const geometry = new T.LatheGeometry(
      profile.map(([r, y]) => new T.Vector2(r, y)),
      40
    );
    const o = mesh(parent, geometry, col, 0, 0, 0, finish);
    o.scale.z = depth;
    return o;
  }
  function headFor(root, person) {
    const [skin, hair, cut, , , , accent, detail] = person;
    const head = group(root);
    const warm = blend(skin, 'e84b48', 0.41);
    const features = blend(hair, '18151e', 0.42);
    const face = oval(head, skin, 0, 0, 0, 0.643, 0.668, 0.592);
    // Warm rounded cheeks with a slightly narrower jawline.
    const shaped = sphere.clone(),
      pos = shaped.attributes.position;
    for (let i = 0; i < pos.count; i++) {
      const h = pos.getY(i);
      pos.setX(i, pos.getX(i) * (1 + 0.065 * Math.exp(-((h + 0.4) ** 2) / 0.063) - 0.06 * Math.max(0, -h)));
      pos.setZ(i, pos.getZ(i) + 0.08 * Math.max(0, -h));
    }
    shaped.computeVertexNormals();
    face.geometry = shaped;
    const eyes = [];
    for (const s of [-1, 1]) {
      oval(head, skin, 0.623 * s, -0.119, -0.007, 0.115, 0.155, 0.091);
      oval(head, warm, 0.661 * s, -0.123, 0.053, 0.058, 0.096, 0.043);
      if (detail === 'hoops') ring(head, gold, 0.677 * s, -0.316, 0.063, 0.071, 0.02);
      if (detail === 'stud') oval(head, accent, 0.674 * s, -0.218, 0.06, 0.048, 0.048, 0.048, 0, 'gloss');
      const eye = group(head, s * 0.247, -0.113, 0.555);
      eye.rotation.y = 0.35 * s;
      eyes.push(eye);
      oval(eye, features, 0, 0.009, 0, 0.1, 0.132, 0.047);
      oval(eye, '392635', 0, -0.013, 0.009, 0.094, 0.116, 0.047, 0, 'gloss');
      oval(eye, '1a1826', -0.003, 0.009, 0.025, 0.084, 0.103, 0.043, 0, 'gloss');
      oval(eye, 'ffffff', -0.029, 0.052, 0.065, 0.028, 0.03, 0.012).castShadow = false;
      oval(eye, 'ffc59a', 0.038, -0.049, 0.057, 0.013, 0.012, 0.008).castShadow = false;
      const brow = group(head, 0.255 * s, 0.092, 0.539);
      brow.rotation.y = 0.39 * s;
      tube(
        brow,
        features,
        [
          [-0.093 * s, -0.01, 0],
          [0, 0.016, 0.009],
          [0.092 * s, -0.003, 0.002],
        ],
        0.028
      );
      const cheek = group(head, 0.366 * s, -0.239, 0.468);
      cheek.rotation.set(0.31, 0.6 * s, 0, 'YXZ');
      oval(cheek, warm, 0, 0, 0.001, 0.099, 0.05, 0.024).castShadow = false;
      if (detail === 'freckles')
        for (let i = 0; i < 3; i++) oval(cheek, 'ae5637', -0.06 + i * 0.059, 0.042 * (i % 2), 0.012, 0.013, 0.012, 0.013);
    }
    if (detail.endsWith('pecs')) {
      for (const s of [-1, 1]) {
        const spec = group(head, s * 0.266, -0.12, 0.644);
        spec.rotation.y = 0.245 * s;
        ring(spec, '392739', 0, 0, 0, 0.213, 0.023).scale.y = 0.91;
        tube(
          spec,
          '413242',
          [
            [0.205 * s, 0.016, 0.002],
            [0.301 * s, 0.015, -0.17],
            [0.53 * s, 0.022, -0.516],
          ],
          0.016
        );
      }
      tube(
        head,
        '3c2a34',
        [
          [-0.061, -0.092, 0.69],
          [0, -0.073, 0.697],
          [0.061, -0.092, 0.69],
        ],
        0.02
      );
    }
    const bearded = detail.startsWith('beard');
    if (bearded || detail === 'stubble') {
      const shade = bearded ? hair : blend(skin, hair, 0.42);
      const g = new T.SphereGeometry(1, 44, 28),
        a = g.attributes.position;
      for (let i = 0; i < a.count; i++) {
        const x = a.getX(i),
          y = a.getY(i),
          z = a.getZ(i),
          width = Math.abs(x);
        const h = 0.391 + 0.4 * width ** 3;
        a.setXYZ(i, x * 0.59, -0.68 + (y + 1) * h * 0.5, z * 0.538 + 0.043);
      }
      g.computeVertexNormals();
      mesh(head, g, shade, 0, bearded ? -0.03 : 0, 0);
      if (bearded) {
        oval(head, skin, 0, -0.414, 0.526, 0.185, 0.097, 0.058);
        for (const s of [-1, 1]) oval(head, hair, s * 0.105, -0.345, 0.56, 0.127, 0.036, 0.034, -s * 0.25);
      }
    }
    oval(head, blend(skin, 'dc744b', 0.16), 0, -0.242, 0.584, 0.074, 0.067, 0.067);
    const lips = bearded ? 0.583 : detail === 'stubble' ? 0.589 : 0.519;
    tube(
      head,
      '5c2228',
      [
        [-0.107, -0.38, lips],
        [0, -0.418, lips - 0.004],
        [0.107, -0.38, lips],
      ],
      0.021
    );
    hairstyle(head, hair, cut, accent);
    if (cut === 'bob' || cut === 'bun' || cut === 'fringe') {
      const pin = group(head, cut === 'fringe' ? -0.563 : 0.539, 0.33, 0.495);
      pin.rotation.set(-0.35, cut === 'fringe' ? -0.53 : 0.53, 0.436);
      for (let j = 0; j < 2; j++) oval(pin, accent, 0, j * 0.06, 0, 0.103, 0.023, 0.024, 0, 'metal');
    }
    return { head, eyes };
  }
  function hairstyle(head, hair, cut, accent) {
    const light = blend(hair, 'cda282', 0.057);
    const long = ['bob', 'wavesLong', 'fringe', 'bun', 'twist', 'puffs', 'pony'].includes(cut);
    // Sculpt the edge of a cap around ears, temples, forehead and nape.
    const cap = new T.SphereGeometry(1, 112, 42),
      a = cap.attributes.position;
    for (let i = 0; i < a.count; i++) {
      const x = a.getX(i),
        z = a.getZ(i),
        theta = Math.atan2(x, z);
      const boundary = 0.265 - 0.46 * (1 - cos(theta)) - 0.066 * Math.sin(2 * theta);
      const bend = (Math.acos(a.getY(i)) / pi) * Math.acos(boundary);
      const r = a.getY(i) < -0.9999 ? 0.86 : 1;
      a.setXYZ(i, r * 0.688 * sin(bend) * sin(theta), r * 0.73 * cos(bend), r * 0.638 * sin(bend) * cos(theta) - 0.014);
    }
    cap.computeVertexNormals();
    mesh(head, cap, hair, 0, 0, 0);
    // A clump follows a Catmull–Rom spine with individually tapered ends.
    function lock(color, pts, radius, flatten = 0.85) {
      const path = new T.CatmullRomCurve3(pts.map(p => v(...p)));
      const geo = new T.TubeGeometry(path, 24, 1, 16),
        att = geo.attributes.position;
      for (let j = 0; j <= 24; j++) {
        const f = j / 24,
          p = path.getPointAt(f),
          r = radius * (0.07 + 0.93 * Math.pow(sin(pi * f), 0.62));
        for (let k = 0; k <= 16; k++) {
          const i = j * 17 + k;
          att.setXYZ(
            i,
            p.x + (att.getX(i) - p.x) * r,
            p.y + (att.getY(i) - p.y) * r,
            p.z + (att.getZ(i) - p.z) * r * flatten
          );
        }
      }
      geo.computeVertexNormals();
      mesh(head, geo, color, 0, 0, 0);
    }
    if (['bob', 'fringe', 'wavesLong', 'curls'].includes(cut)) {
      oval(head, hair, 0, -0.093, -0.31, 0.73, 0.754, 0.432);
      for (const s of [-1, 1]) {
        const l = cut === 'wavesLong' ? 0.942 : 0.616;
        oval(head, hair, s * 0.555, 0.267 - l * 0.54, -0.105, 0.202, l * 0.52 + 0.31, 0.403, s * 0.1);
        lock(
          light,
          [
            [s * 0.258, 0.61, 0.296],
            [s * 0.52, 0.378, 0.359],
            [s * 0.633, 0.035, 0.28],
            [s * 0.655, -0.341, 0.14],
            [s * 0.55, -l, 0.155],
          ],
          0.113
        );
        if (cut === 'wavesLong') {
          lock(
            hair,
            [
              [0.5 * s, 0.4, 0.2],
              [0.651 * s, -0.09, 0.152],
              [0.564 * s, -0.466, 0.196],
              [0.674 * s, -0.783, 0.207],
              [0.462 * s, -1, 0.3],
            ],
            0.163
          );
        }
      }
    }
    if (['puffs', 'bun', 'twist', 'pony'].includes(cut)) {
      const sides = cut === 'puffs' ? [-1, 1] : [cut === 'pony' ? -0.3 : 0.248];
      for (const s of sides) {
        const x = 0.53 * s,
          y = cut === 'pony' ? 0.377 : cut === 'puffs' ? 0.491 : 0.613;
        oval(head, accent, x, y - 0.085, -0.322, 0.303, 0.12, 0.286);
        if (cut === 'pony') {
          lock(
            hair,
            [
              [x, y, -0.235],
              [x, 0.551, -0.543],
              [x, 0.34, -0.857],
              [x, -0.356, -0.94],
              [x, -0.857, -0.632],
            ],
            0.268,
            1
          );
          lock(
            light,
            [
              [x + 0.12, 0.51, -0.526],
              [x + 0.123, 0.29, -0.82],
              [x + 0.15, -0.351, -0.826],
              [x + 0.238, -0.764, -0.523],
            ],
            0.174
          );
        } else {
          const center = group(head, x, y + 0.094, -0.334);
          oval(center, hair, 0, 0, 0, 0.341, 0.293, 0.311);
          for (let k = 0; k < 11; k++) {
            const angle = (k * 2 * pi) / 11;
            if (cut === 'bun' || cut === 'twist')
              oval(
                center,
                k % 4 === 0 ? light : hair,
                0.187 * cos(angle),
                0,
                0.19 * sin(angle),
                0.161,
                0.28,
                0.151,
                0.22 * sin(angle)
              );
            else
              oval(
                center,
                k % 4 === 0 ? light : hair,
                0.285 * cos(angle),
                0.228 * sin(angle),
                0.11 * sin(3 * angle),
                0.138,
                0.118,
                0.145
              );
          }
        }
      }
    }
    if (cut === 'curls' || cut === 'fade' || cut === 'crop') {
      const full = cut === 'curls';
      const count = full ? 66 : 138;
      for (let i = 0; i < count; i++) {
        const f = (i + 0.45) / count,
          theta = i * 2.39996,
          scale = full ? 0.177 + 0.028 * sin(3 * i) : cut === 'crop' ? 0.103 : 0.077;
        const y = 0.987 - 0.828 * f,
          r = Math.sqrt(1 - y * y) * 0.627;
        const h = 0.729 * y + 0.232 * sin(theta) * (1 - y) + 0.045;
        oval(head, i % 13 === 0 ? light : hair, r * cos(theta), h, r * sin(theta), scale, scale, scale);
      }
      if (full)
        for (let s of [-1, 1])
          for (let i = 0; i < 7; i++)
            oval(
              head,
              i % 3 ? hair : light,
              s * (0.63 + 0.055 * sin(i * 1.6)),
              0.44 - 0.144 * i,
              -0.133 + 0.086 * cos(i * 2),
              0.213,
              0.236,
              0.25
            );
    } else if (cut === 'fringe') {
      for (let k = -3; k <= 3; k++) {
        const dx = 0.154 * k;
        lock(
          k % 3 ? hair : light,
          [
            [dx * 0.7, 0.676, 0.148],
            [dx, 0.47, 0.437],
            [dx - 0.023, 0.237, 0.557 - 0.015 * k * k],
            [dx + 0.027, 0.138, 0.603 - 0.019 * k * k],
          ],
          0.132,
          0.75
        );
      }
    } else if (cut === 'waves' || cut === 'wavesLong') {
      for (const s of [-1, 1]) {
        lock(
          hair,
          [
            [0, 0.621, 0.293],
            [0.186 * s, 0.611, 0.403],
            [0.438 * s, 0.471, 0.417],
            [0.56 * s, 0.232, 0.428],
            [0.686 * s, 0.13, 0.286],
          ],
          0.167
        );
        lock(
          light,
          [
            [0, 0.625, 0.384],
            [0.188 * s, 0.537, 0.481],
            [0.433 * s, 0.319, 0.469],
            [0.637 * s, 0.223, 0.326],
          ],
          0.087
        );
        lock(
          hair,
          [
            [0.183 * s, 0.646, -0.172],
            [0.4 * s, 0.526, 0.063],
            [0.65 * s, 0.392, 0.03],
            [0.626 * s, -0.077, 0.211],
          ],
          0.172
        );
      }
    } else {
      const lush = cut === 'quiff' || cut === 'part' || cut === 'silver' || cut === 'bob';
      const p = long ? 0.306 : 0.372;
      lock(
        hair,
        [
          [p, 0.53, 0.288],
          [0.198, 0.61, 0.445],
          [-0.13, 0.53, 0.48],
          [-0.44, 0.362, 0.424],
          [-0.63, 0.036, 0.242],
        ],
        lush ? 0.195 : 0.127
      );
      lock(
        light,
        [
          [p, 0.525, 0.314],
          [0.143, 0.515, 0.568],
          [-0.089, 0.383, 0.583],
          [-0.333, 0.292, 0.534],
          [-0.589, 0.222, 0.354],
        ],
        lush ? 0.093 : 0.061
      );
      lock(
        hair,
        [
          [p - 0.045, 0.529, 0.298],
          [0.47, 0.407, 0.407],
          [0.536, 0.271, 0.414],
          [0.621, 0.037, 0.199],
        ],
        0.12
      );
      if (lush) {
        const lift = cut === 'quiff' ? 0.151 : 0;
        lock(
          hair,
          [
            [0.374, 0.478, 0.264],
            [0.192, 0.651 + lift, 0.221],
            [-0.13, 0.641 + lift, 0.252],
            [-0.456, 0.534, 0.207],
            [-0.692, 0.137, 0.116],
          ],
          0.182
        );
        lock(
          light,
          [
            [0.292, 0.628, 0.036],
            [-0.141, 0.713 + lift, 0.119],
            [-0.512, 0.546, 0.116],
            [-0.69, 0.404, 0.146],
          ],
          0.093
        );
      }
      if (cut === 'silver')
        for (const s of [-1, 1]) oval(head, '9b999d', s * 0.612, 0.136, 0.14, 0.081, 0.224, 0.165, s * 0.423);
    }
  }

  function outfit(root, person, id) {
    const [skin, , , garment, cloth, , accent] = person;
    const seam = blend(cloth, '181827', 0.23);
    const body = group(root);
    const coat = ['jacket', 'blazer'].includes(garment);
    const trim = accent;
    const waist = garment === 'blouse' ? 0.33 : 0.387;
    spun(
      body,
      cloth,
      [
        [0, 0],
        [0.29, 0],
        [0.374, 0.044],
        [0.384, 0.088],
        [waist, 0.346],
        [0.416, 0.715],
        [0.421, 0.822],
        [0.373, 0.91],
        [0.28, 0.985],
        [0.171, 1.02],
        [0, 1.02],
      ],
      0.718,
      'cloth'
    );
    oval(body, skin, 0, 1.031, 0, 0.176, 0.234, 0.169);
    spun(
      body,
      garment === 'knit' ? seam : cloth,
      [
        [0.13, 0.949],
        [0.245, 0.97],
        [0.241, 1.046],
        [0.2, 1.077],
        [0.112, 1.08],
      ],
      0.93,
      'cloth'
    );
    if (garment === 'knit') {
      for (let s of [0.138, 0.161, 0.184]) ring(body, seam, 0, s, 0, 0.383, 0.012, pi / 2, 'cloth').scale.y = 0.722;
      for (let s of [0.484, 0.578]) ring(body, cream, 0, s, 0, 0.398, 0.034, pi / 2, 'cloth').scale.y = 0.72;
    }
    if (garment === 'hood') {
      ring(body, cloth, 0, 0.97, -0.06, 0.314, 0.122, pi / 2, 'cloth');
      for (const s of [-1, 1])
        tube(
          body,
          trim,
          [
            [0.1 * s, 1.017, 0.328],
            [0.12 * s, 0.825, 0.313],
            [0.124 * s, 0.642, 0.304],
          ],
          0.021
        );
      oval(body, seam, 0, 0.308, 0.189, 0.298, 0.14, 0.102);
    }
    if (garment === 'blouse') {
      oval(body, cream, 0, 0.949, 0.136, 0.255, 0.111, 0.106);
      for (const s of [-1, 1]) oval(body, accent, s * 0.108, 0.884, 0.271, 0.152, 0.093, 0.074, s * 0.244);
      oval(body, cream, 0, 0.879, 0.314, 0.064, 0.068, 0.071);
      for (let i = 0; i < 3; i++) oval(body, gold, 0, 0.367 + i * 0.14, 0.283, 0.026, 0.027, 0.02);
    }
    if (garment === 'shirt') {
      tube(
        body,
        seam,
        [
          [0, 0.094, 0.27],
          [0, 0.57, 0.292],
          [0, 0.94, 0.266],
        ],
        0.021
      );
      for (const s of [-1, 1]) oval(body, cream, s * 0.144, 0.91, 0.217, 0.092, 0.146, 0.046, s * 0.48);
      for (let i = 0; i < 4; i++) oval(body, cream, 0, 0.268 + i * 0.161, 0.298, 0.022, 0.023, 0.02);
      oval(body, seam, 0.215, 0.605, 0.24, 0.093, 0.114, 0.022);
    }
    if (coat) {
      // Inset shirt with an actual V opening for the lapels.
      const panel = new T.Shape();
      panel.moveTo(-0.176, 0.987);
      panel.lineTo(0.176, 0.987);
      panel.lineTo(0.128, garment === 'blazer' ? 0.687 : 0.05);
      panel.lineTo(0, garment === 'blazer' ? 0.434 : 0.05);
      panel.lineTo(-0.128, garment === 'blazer' ? 0.687 : 0.05);
      panel.closePath();
      mesh(
        body,
        new T.ExtrudeGeometry(panel, { depth: 0.012, bevelSize: 0.012, bevelThickness: 0.013, bevelSegments: 3 }),
        cream,
        0,
        0,
        0.287
      );
      if (id === 16) {
        oval(body, accent, 0, 0.917, 0.331, 0.077, 0.068, 0.04);
        oval(body, accent, 0, 0.712, 0.338, 0.064, 0.17, 0.025);
      }
      if (garment === 'blazer') {
        for (const s of [-1, 1]) {
          oval(body, blend(cloth, 'e0edff', 0.074), s * 0.132, 0.699, 0.315, 0.075, 0.321, 0.028, -s * 0.441);
          oval(body, cloth, s * 0.215, 0.884, 0.284, 0.086, 0.13, 0.048, s * 0.53);
        }
        for (const y of [0.177, 0.335]) oval(body, gold, 0, y, 0.307, 0.029, 0.03, 0.021, 0, 'metal');
        oval(body, accent, 0.275, 0.722, 0.253, 0.057, 0.058, 0.02, 0, 'metal');
      } else {
        oval(body, accent, 0, 0.611, 0.314, 0.087, 0.013, 0.012);
        for (const s of [-1, 1])
          tube(
            body,
            accent,
            [
              [0.138 * s, 0.061, 0.266],
              [0.143 * s, 0.61, 0.281],
              [0.174 * s, 0.967, 0.216],
            ],
            0.022,
            'metal'
          );
        oval(body, accent, 0.26, 0.736, 0.245, 0.068, 0.071, 0.029);
      }
    }
    return body;
  }
  // Parent-space poles determine where elbows and knees bend.
  function limb(parent, color, r0, r1) {
    const pipe = spun(
      parent,
      color,
      [
        [0, -0.041],
        [r0 * 0.67, -0.027],
        [r0, 0.009],
        [r0, 0.173],
        [r1, 0.846],
        [r1, 1],
        [r1 * 0.74, 1.04],
        [0, 1.08],
      ],
      1,
      'cloth'
    );
    return (p, q) => {
      pipe.position.copy(p);
      const delta = q.clone().sub(p);
      pipe.scale.y = delta.length();
      pipe.quaternion.setFromUnitVectors(UP, delta.normalize());
    };
  }
  function joint(p, q, len, pole) {
    const diff = q.clone().sub(p),
      d = diff.length();
    diff.normalize();
    const bend = pole.addScaledVector(diff, -pole.dot(diff)).normalize();
    return p
      .clone()
      .lerp(q, 0.5)
      .addScaledVector(bend, sqrt(Math.max(0, len * len - 0.25 * d * d)));
  }
  function arm(actor, person, s) {
    const [skin, , , garment, sleeve, , accent] = person;
    const seam = blend(sleeve, '1b132e', 0.23);
    const top = limb(actor, sleeve, 0.157, 0.126);
    const low = limb(actor, sleeve, 0.125, 0.103);
    const shoulder = oval(actor, sleeve, 0, 0, 0, 0.165, 0.167, 0.162);
    const elbow = oval(actor, sleeve, 0, 0, 0, 0.129, 0.124, 0.129);
    const wrist = group(actor);
    const hand = group(actor);
    if (s === 1 && ['shirt', 'blazer'].includes(garment)) {
      ring(wrist, ink, 0, 0, 0, 0.111, 0.023, pi / 2);
      oval(wrist, gold, 0.107, 0, 0.032, 0.016, 0.051, 0.056, 0, 'metal');
    }
    oval(wrist, garment === 'jacket' ? accent : seam, 0, 0, 0, 0.113, 0.083, 0.113);
    oval(hand, skin, 0, 0, 0, 0.11, 0.136, 0.127);
    oval(hand, skin, -s * 0.071, 0.019, 0.073, 0.064, 0.071, 0.072);
    return function (p, q, pole) {
      const e = joint(p, q, 0.472, pole);
      shoulder.position.copy(p);
      elbow.position.copy(e);
      const cuff = e.clone().lerp(q, 0.768);
      top(p, e);
      low(e, cuff);
      wrist.position.copy(cuff);
      wrist.quaternion.setFromUnitVectors(UP, q.clone().sub(e).normalize());
      hand.position.copy(q);
    };
  }
  function leg(actor, person, s) {
    const [, , , , , pant, accent] = person;
    const thigh = limb(actor, pant, 0.201, 0.163);
    const shin = limb(actor, pant, 0.161, 0.132);
    const knee = oval(actor, pant, 0, 0, 0, 0.16, 0.17, 0.16);
    const shoe = group(actor);
    oval(shoe, 'e4d7ce', 0, -0.127, 0.074, 0.161, 0.076, 0.287);
    oval(shoe, cream, 0, -0.065, 0.077, 0.16, 0.11, 0.273);
    oval(shoe, cream, 0, -0.008, -0.012, 0.154, 0.127, 0.158);
    oval(shoe, accent, 0.146 * s, -0.038, 0.029, 0.017, 0.041, 0.086, -0.11);
    for (let i = 0; i < 2; i++) oval(shoe, 'cfbcb5', 0, 0.055 - i * 0.018, 0.082 + i * 0.054, 0.084, 0.013, 0.027);
    return function (hip, foot, roll) {
      const k = joint(hip, foot, 0.558, v(0.132 * s, 0.144, 1));
      thigh(hip, k);
      shin(k, foot);
      knee.position.copy(k);
      shoe.position.copy(foot);
      shoe.rotation.x = roll;
      shoe.rotation.y = 0.052 * s;
    };
  }
  function breakfast(actor) {
    const mug = group(actor);
    spun(
      mug,
      cream,
      [
        [0, -0.174],
        [0.125, -0.174],
        [0.167, -0.134],
        [0.182, 0.135],
        [0.179, 0.166],
        [0.158, 0.163],
        [0.152, 0.113],
        [0, 0.112],
      ],
      1,
      'gloss'
    );
    ring(mug, cream, 0.19, 0, 0, 0.099, 0.034, 0, 'gloss');
    ring(mug, '209785', 0, 0.094, 0, 0.179, 0.01, pi / 2);
    oval(mug, '824023', 0, 0.135, 0, 0.157, 0.008, 0.157);
    for (let i = 0; i < 4; i++)
      for (const s of [-1, 1])
        oval(mug, 'ffdcac', s * 0.038, 0.143, (i - 1.6) * 0.037, 0.04, 0.004, 0.016).rotation.y = s * 0.52;
    const bowl = group(actor);
    spun(
      bowl,
      '20a4a4',
      [
        [0, -0.176],
        [0.153, -0.173],
        [0.236, -0.127],
        [0.296, -0.053],
        [0.324, 0.035],
        [0.323, 0.076],
        [0.286, 0.076],
        [0, 0.031],
      ],
      1,
      'gloss'
    );
    ring(bowl, cream, 0, 0.065, 0, 0.312, 0.019, pi / 2);
    oval(bowl, 'fffbe1', 0, 0.056, 0, 0.301, 0.082, 0.301);
    for (let i = 0; i < 52; i++) {
      const r = 0.262 * sqrt(i / 52),
        theta = i * 2.39996;
      const berry = i % 6 === 0;
      const col = berry ? (i % 18 ? 'dc3d54' : '383567') : i % 4 ? 'd39543' : 'f5b765';
      const ry = berry ? 0.058 : 0.036;
      oval(bowl, col, r * cos(theta), 0.123 - r * 0.11, r * sin(theta), ry, ry * 0.87, ry * 0.8, theta);
    }
    const spoon = group(actor);
    tube(
      spoon,
      'dbe4db',
      [
        [0.323, 0, 0],
        [0.172, -0.012, 0],
        [0.059, -0.015, 0],
      ],
      0.02,
      'metal'
    );
    oval(spoon, 'c4d2da', 0, 0, 0, 0.108, 0.028, 0.063, 0, 'metal');
    oval(spoon, 'e6a558', 0, 0.032, 0, 0.087, 0.033, 0.052);
    oval(spoon, 'cb3945', 0.016, 0.057, 0, 0.036, 0.034, 0.034);
    return { mug, bowl, spoon };
  }
  function model(id) {
    const person = team[id];
    const root = group(scene),
      body = outfit(root, person, id);
    const { head, eyes } = headFor(root, person);
    const { mug, bowl, spoon } = breakfast(root);
    oval(body, person[5], 0, -0.002, 0, 0.364, 0.23, 0.235);
    const arms = [arm(root, person, -1), arm(root, person, 1)];
    const legs = [leg(root, person, -1), leg(root, person, 1)];
    // Each row has eight evenly timed frames. Keep row indices aligned with
    // the office animation states: type, stand, right, down, up, sip, brew, eat.
    // The UI can mirror the right-facing stride for leftward travel.
    function pose(row, index) {
      const f = (2 * pi * index) / 8,
        stride = sin(f);
      const seated = row === 0 || row === 7,
        walking = row >= 2 && row <= 4;
      const drink = row === 5,
        brew = row === 6,
        eat = row === 7;
      const lift = Math.pow(0.5 - 0.5 * cos(f), 1.27);
      const reach = 0.5 - 0.5 * cos(f);
      root.rotation.y = [0, 0, 1.336, 0, pi, -0.22, 1.37, 0.1][row];
      const hipY = seated ? 0.768 : walking ? 1.271 - 0.053 * stride * stride : 1.256;
      const hipX = walking ? 0.036 * stride : 0;
      body.position.set(hipX, hipY, 0);
      body.rotation.y = walking ? 0.116 * stride : 0;
      body.rotation.x = seated ? 0.102 : brew ? 0.036 + reach * 0.088 : 0.012;
      const breath = 0.019 * sin(f + 0.3);
      body.scale.y = 1 + breath;
      head.position.set(hipX, hipY + 1.706 + breath, body.rotation.x * 1.52);
      if (row === 0) {
        // Keep both wrists over the keyboard. Only the head follows the off-axis
        // screen. The dashboard mirrors this pose for monitors on the right.
        const screenYaw = -Math.atan2(0.72, 2.13) - 0.028;
        head.rotation.set(0.198 + 0.017 * sin(f * 2), screenYaw + 0.018 * stride, 0.041 + 0.017 * cos(f));
      } else {
        const gaze = seated ? 0.153 : brew ? 0.043 : -0.103;
        head.rotation.set(
          gaze + 0.023 * sin(f * 2) - (drink ? 0.154 * lift : 0) - (eat ? 0.105 * lift : 0),
          (walking ? 0.073 : 0.109) * stride + (brew ? -0.12 : 0),
          walking ? 0.045 * stride : 0.033 * cos(f)
        );
      }
      eyes.forEach(e => {
        e.scale.y = !walking && index === 6 ? 0.14 : 1;
      });
      mug.visible = drink;
      if (drink) {
        mug.position.set(0.29 * (1 - lift) + 0.065 * lift, hipY + 0.399 + 0.932 * lift, 0.575 + 0.218 * lift);
        mug.rotation.x = -0.51 * lift;
      }
      bowl.visible = spoon.visible = eat;
      if (eat) {
        bowl.position.set(-0.088, hipY + 0.486 + 0.044 * lift, 0.686);
        spoon.position.set(0.024, hipY + 0.677 + 0.658 * lift, 0.758 + 0.039 * lift);
        spoon.rotation.z = -0.064 - 0.589 * lift;
        spoon.rotation.y = -0.26 + 0.512 * lift;
      }
      for (const s of [-1, 1]) {
        const idx = +(s > 0),
          phase = stride * s,
          rising = Math.max(0, cos(f) * s);
        const hip = v(s * 0.175 + hipX, hipY - 0.007, 0);
        const ankle = seated
          ? v(s * 0.229, 0.193, 0.567)
          : walking
            ? v(0.192 * s, 0.2 + 0.193 * rising, 0.438 * phase)
            : v(0.205 * s, 0.194, 0.06 * s);
        legs[idx](hip, ankle, walking ? rising * 0.36 - 0.126 * phase : 0);
        const shoulder = v(hipX + s * 0.409, hipY + 0.788 + breath, 0.785 * body.rotation.x - s * 0.41 * body.rotation.y);
        let hand = v(s * 0.55, hipY - 0.083, 0.147 + breath);
        let pole = v(s * 0.29, -0.13, -1);
        if (walking) hand.set(s * 0.571, hipY + 0.035 + 0.074 * phase * phase, 0.047 - 0.447 * phase);
        if (seated) {
          hand.set(
            0.275 * s + 0.04 * sin(f * 2),
            hipY + 0.556 + 0.143 * Math.max(0, sin(f * 2 + 0.42) * s),
            0.83 + 0.048 * cos(2 * f + s)
          );
          pole.set(s * 0.51, -1, -0.33);
        }
        if (eat || drink || brew) {
          pole.set(s * 0.58, -1, -0.162);
          if (eat)
            hand =
              s < 0
                ? bowl.position.clone().add(v(-0.244, -0.022, 0))
                : v(0.307, spoon.position.y - 0.181 * lift, 0.786 - 0.065 * lift);
          if (drink)
            hand = s > 0 ? mug.position.clone().add(v(0.238, 0, 0)) : mug.position.clone().add(v(-0.168, -0.091, -0.019));
          if (brew)
            hand.set(s * 0.271, hipY + 0.484 + (s > 0 ? 0.51 * reach : 0.083 * stride), 0.923 + 0.076 * stride * s);
        }
        arms[idx](shoulder, hand, pole);
      }
    }
    return { root, pose };
  }
  const camera = new T.OrthographicCamera(-1, 1, 1, -1, 0.1, 38);
  function frame(span, aspect, y, angle) {
    Object.assign(camera, {
      left: -span * aspect * 0.5,
      right: span * aspect * 0.5,
      top: span * 0.5,
      bottom: -span * 0.5,
    });
    camera.position.set(0, y + 8 * sin(angle), 8 * cos(angle));
    camera.lookAt(0, y, 0);
    camera.updateProjectionMatrix();
  }
  function render(id, preview) {
    const actor = model(id),
      result = {};
    const canvas = document.createElement('canvas'),
      ctx = canvas.getContext('2d');
    // Keep cells evenly spaced for a single CSS steps() animation per row.
    const width = 192,
      height = 240;
    function setup(cols, rows, w, h) {
      canvas.width = cols * w;
      canvas.height = rows * h;
      ctx.imageSmoothingEnabled = true;
      ctx.imageSmoothingQuality = 'high';
      renderer.setSize(2 * w, 2 * h, false);
    }
    function draw(left, top, w, h) {
      renderer.render(scene, camera);
      ctx.drawImage(renderer.domElement, left * w, top * h, w, h);
    }
    function save(suffix) {
      // Reject frames with a cropped silhouette before turning them into a CSS sprite.
      if (suffix === '') {
        const { data } = ctx.getImageData(0, 0, canvas.width, canvas.height);
        for (let y = 0; y < canvas.height; y++)
          for (let x = 0; x < canvas.width; x++) {
            const u = x % width,
              v = y % height;
            if (u && v && u !== width - 1 && v !== height - 1) continue;
            if (data[4 * (x + y * canvas.width) + 3] > 8) throw Error('Cropped sprite at ' + id + ' / ' + x + ' / ' + y);
          }
      }
      result[suffix] = canvas.toDataURL('image/webp', 0.94);
    }
    if (!preview) {
      setup(1, 1, 160, 160);
      actor.pose(1, 0);
      const tall = ['puffs', 'bun', 'twist', 'quiff'].includes(team[id][2]);
      frame(tall ? 2.175 : 2.03, 1, tall ? 3.065 : 3.015, 0.076);
      draw(0, 0, 160, 160);
      save('-face');
    }
    const cols = preview ? 4 : 8,
      rows = preview ? 2 : 8;
    setup(cols, rows, width, height);
    // Orthographic world-to-sheet mapping. Feet rest near 94% of the cell.
    // Desks occlude the bottom 28% when typing. No individual recentering.
    frame(4.32, 0.8, 1.948, 0.258);
    for (let row = 0; row < 8; row++) {
      if (preview) {
        actor.pose(row, [0, 0, 2, 2, 2, 4, 4, 3][row]);
        draw(row % 4, Math.floor(row / 4), width, height);
      } else {
        for (let i = 0; i < 8; i++) {
          actor.pose(row, i);
          draw(i, row, width, height);
        }
      }
    }
    save(preview ? '-preview' : '');
    scene.remove(actor.root);
    actor.root.traverse(o => {
      if (o.geometry && o.geometry !== sphere) o.geometry.dispose();
    });
    return result;
  }
  return { count: team.length, render };
})();

/* Local Codex monitor. Native chat handles all writing and sending. */
(() => {
  'use strict';
  let office = { agents: [], projects: [], events: [], now: Date.now() };
  let phase = 'connecting',
    paused = false,
    room = 0,
    displayedRoom = 0,
    roomCount = 1,
    request,
    pendingAgent = '',
    lastSync = 0;
  let pageAgents = [],
    dialogView = '',
    lastNote = '';
  const labels = {
    all: 'All',
    working: 'Working',
    collaborating: 'Team',
    blocked: 'Failed',
    idle: 'Idle',
    stale: 'Quiet',
  };
  const stateText = (a) =>
    a.status === 'idle' ? a.turn : a.status === 'collaborating' ? 'Team active' : labels[a.status];
  const skins = Array.from({length: 16}, (_, i) => i);
  const skinMap = new Map();
  const face = (a) => skinMap.get(a.id) ?? 0;
  const short = (s, n) => (s.length > n ? s.slice(0, n - 1).trimEnd() + '…' : s);
  const $ = (selector, root = document) => root.querySelector(selector);
  const $$ = (selector, root = document) => Array.from(root.querySelectorAll(selector));
  const esc = (value) =>
    String(value).replace(
      /[&<>"']/g,
      (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c],
    );
  const icon = (name) => '<svg viewBox="0 0 24 24" aria-hidden="true">' + icons[name] + '</svg>';
  const agent = (id) => office.agents.find((a) => a.id === id);
  const project = (id) => office.projects.find((p) => p.id === id);
  const active = (a) => a.status === 'working' || a.status === 'collaborating';
  const reduced = () => matchMedia('(prefers-reduced-motion: reduce)').matches;
  const motion = () => (reduced() ? 'instant' : 'smooth');
  const pan = $('.pan'),
    scene = $('.scene'),
    input = $('#search'),
    results = $('#matches');
  const drawer = $('#drawer'),
    modal = $('#modal');
  let status = 'all',
    query = '',
    zoom = 1,
    selection = -1,
    highlighted = '',
    inspector = '';
  let projectFilter = '',
    hiddenLabels = false,
    expanded = false,
    sidebar = true;
  let toastTimer, focusTimer, lastActivity;
  let baseWidth,
    baseHeight,
    split = false;
  const movement = window.OfficeMotion.create(scene, $('#motion'), notify, (id) => {
    window.webkit.messageHandlers.office.postMessage('talk:' + id)
      .catch(() => notify('This chat is no longer available'));
  });
  const floors = window.ProjectFloors.create({
    $, esc, icon, avatar, active, notify, needsInput: a => !!requestFor(a),
    show(title, html) {
      dialogView = 'floors';
      showDialog(title, html);
    },
    changed(snapshot) {
      movement.cancel();
      office = organize(snapshot);
      reset();
      render();
      pan.scrollTo({left: 0, top: 0});
      if (matchMedia('(max-width:1000px)').matches) $('.floor').scrollIntoView({block:'start',behavior:motion()});
    },
  });
  const here = item => floors.onFloor(item);
  const floorName = a => floors.floorFor(a.floor)?.name || 'Others';
  // Every set uses the same camera and walkable aisles. Only replace scenery,
  // preserving agent elements, keyboard focus, filters, zoom and current trips.
  const spaces = {
    office: { name: 'Codex Office', detail: 'Maple desks and coffee breaks' },
    nordic: { name: 'Nordic Office', detail: 'Pale oak and snowy peaks' },
    garden: { name: 'Kyoto Garden', detail: 'Cherry blossoms and lanterns' },
    orbit: { name: 'Orbit Station', detail: 'Earthrise and a starlit sky' },
  };
  const backgrounds = (key) => ['assets/' + key + '.webp', 'assets/' + key + '-night.webp'];
  // WebKit can reject CSS masks loaded from file: URLs. Composite the local
  // room and its transparent Blender pass once per scene or lighting change.
  const foreground = $('.foreground');
  let paintID = 0;
  async function paintForeground() {
    const id = ++paintID;
    const {scene: key, theme} = document.documentElement.dataset;
    const room = $(theme === 'night' ? '.room.night-room' : '.room.day-room');
    const mask = new Image();
    mask.src = 'assets/' + key + '-mask.webp';
    const ctx = foreground.getContext('2d');
    const {width, height} = foreground;
    ctx.clearRect(0, 0, width, height);
    for (const layer of $$('.monitors')) layer.getContext('2d').clearRect(0, 0, layer.width, layer.height);
    try {
      await Promise.all([room.decode(), mask.decode()]);
    } catch { return; }
    if (id !== paintID) return;
    ctx.drawImage(room, 0, 0, width, height);
    ctx.globalCompositeOperation = 'destination-in';
    ctx.drawImage(mask, 0, 0, width, height);
    ctx.globalCompositeOperation = 'source-over';
    // Screens in the back row sit behind walkers in the aisle. Those on
    // the near desks sit in front of the typists. Both use the same pass.
    for (const [layer, start] of [['far', 3.9], ['near', 9.41]]) {
      const strip = $('.monitors.' + layer);
      const y = Math.round(start * height / 12.8);
      strip.width = Math.round(width * 11.4 / 20);
      strip.height = Math.round(height * 1.7 / 12.8);
      strip.style.top = (100 * y / height) + '%';
      strip.style.width = (100 * strip.width / width) + '%';
      strip.style.height = (100 * strip.height / height) + '%';
      strip.getContext('2d').drawImage(foreground, 0, -y);
      ctx.clearRect(0, y, strip.width, strip.height);
    }
  }
  function showSpace(key) {
    const root = document.documentElement;
    const [day, night] = backgrounds(key);
    $('.day-room', scene).src = day;
    $('.night-room', scene).src = night;
    scene.style.setProperty('--room-day', 'url("' + day + '")');
    scene.style.setProperty('--room-night', 'url("' + night + '")');
    root.dataset.scene = key;
    paintForeground();
    $('.floor').setAttribute('aria-label', spaces[key].name);
    $('.atmosphere').innerHTML = key === 'office' ? '' : '<i></i>'.repeat(6);
  }
  showSpace(Object.hasOwn(spaces, window.officeScene) ? window.officeScene : 'office');
  $('#settings').onclick = () => {
    dialogView = 'settings';
    const current = document.documentElement.dataset.scene;
    const cards = Object.entries(spaces).map(([key, space]) => {
      const [day, night] = backgrounds(key);
      return `<button type="button" class="scene-choice" data-scene="${key}" aria-pressed="${current === key}">
        <span class="space-preview"><img class="day-room" src="${day}" alt=""><img class="night-room" src="${night}" alt=""></span>
        <span class="space-caption"><strong>${space.name}</strong><small>${space.detail}</small></span>
        <span class="scene-check">${icon('check')}</span>
      </button>`;
    }).join('');
    showDialog('Settings', '<div class="office-options"><h3 id="office-design">Office design</h3>' +
      '<label>Lighting<select id="settings-light"><option value="auto">Automatic</option>' +
      '<option value="day">Day</option><option value="night">Night</option></select></label></div>' +
      '<div class="space-list" role="group" aria-labelledby="office-design">' + cards + '</div>');
    const light = $('#settings-light');
    light.value = lighting.value;
    light.onchange = () => {
      lighting.value = light.value;
      lighting.dispatchEvent(new Event('change'));
    };
    $('.scene-choice[aria-pressed=true]', modal).focus({ preventScroll: true });
    const list = $('.space-list', modal);
    list.onclick = async (e) => {
      const choice = e.target.closest('.scene-choice');
      if (!choice || list.hasAttribute('aria-busy')) return;
      const key = choice.dataset.scene;
      if (!Object.hasOwn(spaces, key)) return;
      if (key === current) return modal.close();
      list.setAttribute('aria-busy', 'true');
      try {
        await Promise.all($$('img', choice).map((img) => img.decode()));
        if (!modal.open || !list.isConnected) return;
        await window.webkit.messageHandlers.office.postMessage(key);
        showSpace(key);
        if (list.isConnected) modal.close();
      } catch {
        if (list.isConnected) modal.close();
        notify('Couldn’t load workspace. Try again.');
      } finally {
        list.removeAttribute('aria-busy');
      }
    };
  };
  const lighting = $('#lighting');
  function applyLighting() {
    const { mode, night } = window.officeLighting;
    const sceneName = night ? 'Night' : 'Day';
    document.documentElement.dataset.theme = night ? 'night' : 'day';
    paintForeground();
    lighting.value = mode;
    if ($('#settings-light')) $('#settings-light').value = mode;
    $('#lighting-label').textContent = mode === 'auto' ? 'Auto' : sceneName;
    lighting.title = mode === 'auto'
      ? 'Automatic lighting · ' + sceneName + ' until ' + (night ? '07:00' : '19:00') + ' local time'
      : 'Office lighting · Always ' + sceneName;
    lighting.setAttribute('aria-label', 'Office lighting · ' + sceneName + ' now');
    $('meta[name="theme-color"]').content = night ? '#0b0c0f' : '#ffffff';
  }
  applyLighting();
  window.addEventListener('office-lighting', applyLighting);
  lighting.onchange = async () => {
    try {
      await window.webkit.messageHandlers.office.postMessage(lighting.value);
    } catch {
      applyLighting();
      notify('Couldn’t save office lighting');
    }
  };

  function notify(message) {
    const toast = $('#toast');
    toast.textContent = message;
    toast.classList.add('show');
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => toast.classList.remove('show'), 2600);
  }
  function tool(selector, name, title) {
    const b = $(selector);
    b.title = title;
    b.setAttribute('aria-label', title);
    b.innerHTML = icon(name);
  }
  const imagePath = name => 'assets/people/' + name + '.webp';
  function avatar(a) {
    return `<span class="avatar" data-agent="${face(a)}"><img alt="" src="${imagePath(face(a) + '-face')}"></span>`;
  }
  function dress(el, index) {
    el.style.setProperty('--sheet', 'url("' + imagePath(index) + '")');
  }
  let look = 16;
  function showManager(index) {
    look = Number.isInteger(index) && index >= 0 && index <= 16 ? index : 16;
    dress($('#boss'), look);
    $('#my-face').src = imagePath(look + '-face');
  }
  showManager(window.managerLook);
  const delayLabel = (time) => {
    const s = Math.max(0, Math.floor((office.now - time) / 1000));
    return s < 10
      ? 'Now'
      : s < 60
        ? s + 's ago'
        : s < 3600
          ? Math.floor(s / 60) + 'm ago'
          : Math.floor(s / 3600) + 'h ago';
  };
  const clock = (seconds) =>
    [Math.floor(seconds / 3600), Math.floor(seconds / 60) % 60, seconds % 60]
      .map((v) => String(v).padStart(2, '0'))
      .join(':');
  function timeTag(ms) {
    return (
      '<time datetime="' + new Date(ms).toISOString() + '" data-ms="' + ms + '">' + delayLabel(ms) + '</time>'
    );
  }

  const zones = [
    ['code-2', 'Workstations', 5.77, 6.17],
    ['messages-square', 'Team table', 15.73, 6.2],
    ['book-open', 'Focus', 3.24, 11.98],
    ['shield-check', 'Review', 9.01, 11.98],
    ['coffee', 'Lounge', 15.62, 11.98],
  ];
  const mapButton = (id) => $('.agent[data-id="' + id + '"]');
  const members = (id) => office.agents.filter((a) => a.project === id);
  const recent = a => (a.status === 'idle' || a.status === 'stale') && !requestFor(a) && !movement.visiting(a.id);
  const teamLabel = (a) => (a.lead ? 'Lead' : 'Subagent');
  const stamp = (ms) =>
    new Date(ms).toLocaleTimeString([], { hour: '2-digit', minute: '2-digit', second: '2-digit' });
  const symbol = (n) =>
    '<span class="project-symbol" data-project="' +
    ['dash', 'api', 'research'][n % 3] +
    '">' +
    icon(['layout-dashboard', 'square-terminal', 'folder'][n % 3]) +
    '</span>';
  function buildMap() {
    $('.places').innerHTML = zones
      .map(([mark, name]) => '<span class="place">' + icon(mark) + name + '</span>')
      .join('');
    const stats = [
      ['bot', 'Agents'],
      ['activity', 'Active now'],
      ['layers', 'Subagents'],
      ['folder', 'Threads'],
    ];
    $('.metrics').innerHTML = stats
      .map(
        ([mark, title]) =>
          '<div class="stat"><span class="stat-icon">' +
          icon(mark) +
          '</span><div><b>–</b><small>' +
          title +
          '</small></div></div>',
      )
      .join('');
    $('.filters').innerHTML = Object.entries(labels)
      .map(
        ([id, title]) =>
          '<button data-status="' +
          id +
          '">' +
          (id === 'all' ? '' : '<i class="dot"></i>') +
          title +
          ' <span class="number"></span></button>',
      )
      .join('');
  }

  // Only short, explicitly initiated chat activity is projected onto the map.
  // No conversation history, drafts or voice audio enters the page.
  const conversations = new Map();
  // An approval belongs to the native chat. Only its state crosses the bridge.
  const approvals = new Map();
  const requestFor = a => approvals.get(a.id) || a.attention;
  const attentionTitle = {approval: 'Permission needed', question: 'Question for you',
    followup: 'Question in chat', failed: 'Task failed'};
  function decorateChat(id, el) {
    if (!el) return;
    const previous = el.querySelector('.chat-bubble');
    const entry = conversations.get(id);
    if (!entry) {
      previous?.remove();
      delete el.dataset.talk;
      return;
    }
    el.dataset.talk = entry.state;
    const bubble = previous || document.createElement('span');
    bubble.className = 'chat-bubble';
    bubble.textContent = entry.text;
    if (!previous) el.appendChild(bubble);
  }
  window.addEventListener('office-talk', ({ detail: { id, state, text } }) => {
    const hadApproval = approvals.has(id);
    if (state === 'approval') {
      if (!hadApproval) approvals.set(id, {key:'approval-' + Date.now(), kind:'approval',
        text:'Can you review my permission request in AgentHQ Chat?'});
    } else if (state === 'approvalResolved' || state === 'offline') approvals.delete(id);
    else if (hadApproval) return;
    const labels = { chat: 'In chat', listening: 'Listening…', thinking: 'Thinking…',
      typing: 'Typing…', approval: 'Needs approval', reply: text || 'Replied', offline: 'Disconnected' };
    const prior = conversations.get(id);
    clearTimeout(prior?.timer);
    conversations.delete(id);
    if (Object.hasOwn(labels, state)) {
      const entry = { state, text: labels[state] };
      entry.timer = setTimeout(() => {
        conversations.delete(id);
        decorateChat(id, mapButton(id));
      }, ['chat', 'reply', 'offline'].includes(state) ? 7500 : 55000);
      conversations.set(id, entry);
    }
    decorateChat(id, mapButton(id));
    if (hadApproval !== approvals.has(id)) render();
  });
  // Retain a keyed DOM node per visible session so live updates preserve focus and animation.
  function person(a, index) {
    let b = mapButton(a.id);
    if (!b) {
      b = document.createElement('button');
      b.className = 'agent person';
      b.dataset.id = a.id;
      b.style.setProperty('--offset', -(index * 1.03) + 's');
      b.onclick = () => movement.choosing() ? movement.visitAgent(a.id) : inspect(a.id);
      b.onfocus = () => {
        if (b.matches(':focus-visible')) centerOn(a.id);
      };
      $('.agents').appendChild(b);
    }
    const request = requestFor(a);
    const key = JSON.stringify([a.name, a.role, a.summary, a.task, a.status, a.turn, face(a), request]);
    b.classList.toggle('chosen', highlighted === a.id || inspector === a.id);
    if (b.dataset.content === key) return b;
    b.dataset.content = key;
    b.dataset.status = a.status;
    dress(b, face(a));
    const badge = a.status === 'blocked' ? '<span class="warning" aria-hidden="true">!</span>' :
      request ? '<span class="warning question-mark" aria-hidden="true">?</span>' : '';
    b.classList.toggle('needs-input', !!request);
    b.innerHTML = `<span class="figure" aria-hidden="true"></span>
      <span class="tag" aria-hidden="true">
        <span class="tag-line"><i class="dot"></i><b>${esc(a.name)}</b></span>
        <span class="snippet">${esc(a.summary)}</span>
        <span class="context">${esc(stateText(a))} · ${esc(a.lead ? 'Lead' : short(project(a.project)?.name || 'Subagent', 24))}</span>
      </span>${badge}<span class="sr-only">${esc(a.name)} ${esc(a.task)}. ${esc(stateText(a))}.</span>
      ${request ? '<span class="visit-question"><b>' + esc(a.name) +
        (request.kind === 'question' ? ' · Enter to answer' : '') + '</b>' + esc(request.text) + '</span>' : ''}`;
    decorateChat(a.id, b);
    return b;
  }

  // A project floor can use multiple rooms, each with seven work positions.
  function pagesFor(agents) {
    const working = agents.filter((a) => !recent(a));
    const lounge = agents.filter(recent);
    // A long wait can move a quiet turn behind the other active rooms in the feed.
    // Keep the visitor in the current room while the user is still on this floor.
    const index = working.findIndex(a => movement.visiting(a.id));
    if (index >= 0 && Math.floor(index / 7) !== displayedRoom && working.length > displayedRoom * 7) {
      working.splice(displayedRoom * 7, 0, working.splice(index, 1)[0]);
    }
    const pages = [];
    while (working.length || lounge.length) {
      const onDuty = working.splice(0, 7);
      const seated = lounge.splice(0, onDuty.length ? Math.min(2, 8 - onDuty.length) : 3);
      pages.push([...onDuty, ...seated]);
    }
    return pages;
  }
  function positionMap() {
    const move = (el, x, y) => {
      const right = x > 11.57;
      const left = split ? (right ? (x - 11.57) / 8.43 : x / 11.57) : x / 20;
      const top = split ? (right ? (1.106 + y / 8.43) / 2.624 : y / 11.57 / 2.624) : y / 12.8;
      el.style.left = 100 * left + '%';
      el.style.top = 100 * top + '%';
      el.classList.toggle('east', right);
    };
    $$('.place').forEach((el, i) => move(el, ...zones[i].slice(2)));
    for (const b of $$('.agent')) if (!pageAgents.some((a) => a.id === b.dataset.id)) b.remove();
    const available = pageAgents.filter((a) => !recent(a)),
      lounge = pageAgents.filter(recent);
    const places = new Map();
    const slots = window.OfficePaths.places.slice(0, 7);
    function put(a, i) {
      if (a && !places.has(a.id) && slots[i]) {
        places.set(a.id, slots[i]);
        slots[i] = null;
      }
    }
    // Keep an occupied desk reserved while its owner comes over for help.
    for (const a of available) {
      if (requestFor(a) || movement.visiting(a.id)) put(a, slots.indexOf(movement.seatOf(a.id)));
    }
    put(
      available.find((a) => a.status === 'blocked' || /\b(review|qa|test|tests)\b/i.test(a.role)),
      4,
    );
    put(
      available.find((a) => !places.has(a.id) && /research|review|analysis|audit/i.test(a.role)),
      3,
    );
    const partners = available.filter((a) => a.status === 'collaborating' && !places.has(a.id));
    const pair = partners.find((a) => partners.some((b) => a.id !== b.id && a.project === b.project));
    if (pair) {
      put(pair, 5);
      put(
        partners.find((b) => b.id !== pair.id && b.project === pair.project),
        6,
      );
    }
    for (const a of available) if (!places.has(a.id)) put(a, slots.findIndex(Boolean));
    lounge.forEach((a, i) => {
      const seat = lounge.length === 1 ? 1 : lounge.length === 2 ? i * 2 : i;
      places.set(a.id, window.OfficePaths.places[7 + seat]);
    });
    pageAgents.forEach((a, i) => {
      const el = person(a, i);
      window.OfficeActions.update(el, a, icon);
      el.classList.toggle('seated', !recent(a));
      el.classList.toggle('compact', recent(a) && lounge.length >= 3);
      movement.place(el, {...a, attention:requestFor(a)}, places.get(a.id));
    });
    movement.sync();
  }
  // Resize the map while keeping the same point under the center of the viewport.
  function sizeMap() {
    const w = $('.viewport').clientWidth;
    if (!w) return;
    const cx =
      zoom === 1 ? 0.5 : pan.scrollWidth ? (pan.scrollLeft + pan.clientWidth / 2) / pan.scrollWidth : 0.5;
    const cy =
      zoom === 1 ? 0.5 : pan.scrollHeight ? (pan.scrollTop + pan.clientHeight / 2) / pan.scrollHeight : 0.5;
    const previousSplit = split;
    split = w < 681 && matchMedia('(max-width:722px)').matches;
    if (previousSplit !== split) scene.classList.add('arranging');
    const desired =
      window.innerHeight -
      $('.viewport').getBoundingClientRect().top -
      window.scrollY -
      $('#walkbar').offsetHeight -
      $('.floor-bottom').offsetHeight -
      parseFloat(getComputedStyle($('main')).marginBottom) -
      2;
    baseWidth = w;
    baseHeight = Math.round(split ? w * 2.624 : Math.max(w * 0.551, Math.min(w * 0.706, desired)));
    $('.viewport').style.height = baseHeight + 'px';
    scene.classList.toggle('split', split);
    scene.style.width = w * zoom + 'px';
    scene.style.height = baseHeight * zoom + 'px';
    pan.classList.toggle('movable', zoom > 1);
    positionMap(true);
    if (previousSplit !== split) {
      // A breakpoint changes the floor projection instantly. Only work events animate.
      void scene.offsetWidth;
      scene.classList.remove('arranging');
    }
    pan.scrollLeft = zoom <= 1 || previousSplit !== split ? 0 : cx * pan.scrollWidth - w / 2;
    pan.scrollTop = zoom <= 1 || previousSplit !== split ? 0 : cy * pan.scrollHeight - baseHeight / 2;
    $('#percent').textContent = Math.round(zoom * 100) + '%';
    $('#percent').setAttribute('aria-label', $('#percent').textContent + ' · Reset zoom');
    $('#out').disabled = zoom === 1;
    $('#in').disabled = zoom >= 2;
  }
  function centerOn(id) {
    const el = mapButton(id);
    if (!el) return;
    if (zoom > 1)
      pan.scrollTo({
        left: el.offsetLeft - pan.clientWidth / 2,
        top: el.offsetTop - pan.clientHeight / 2,
        behavior: motion(),
      });
    const rect = el.getBoundingClientRect();
    if (rect.top < 90 || rect.bottom > innerHeight || split) {
      el.scrollIntoView({ block: 'center', inline: 'nearest', behavior: motion() });
    }
  }
  function highlight(id) {
    clearTimeout(focusTimer);
    highlighted = id;
    applyFilters();
    if (id) {
      centerOn(id);
      focusTimer = setTimeout(() => {
        highlighted = '';
        applyFilters();
      }, 3700);
    }
  }
  function matches(a) {
    return (
      !query ||
      [a.name, a.role, a.summary, a.task, a.note, a.log[0]?.message, project(a.project)?.name, floorName(a), stateText(a)]
        .filter(Boolean)
        .join(' ')
        .toLowerCase()
        .includes(query)
    );
  }
  // Search results can be navigated with the keyboard without moving focus out of the input.
  function hideMatches() {
    results.hidden = true;
    input.setAttribute('aria-expanded', 'false');
    input.removeAttribute('aria-activedescendant');
    selection = -1;
    $('#clear').hidden = !input.value;
    $('kbd').hidden = !!input.value;
  }
  function search() {
    hideMatches();
    query = input.value.toLowerCase().trim();
    if (query) {
      status = 'all';
      projectFilter = '';
      highlighted = '';
      const found = office.agents.filter(matches);
      results.innerHTML =
        found
          .map(
            (a) =>
              '<button class="result" type="button" id="option-' +
              a.id +
              '" data-id="' +
              a.id +
              '" data-status="' +
              a.status +
              '" tabindex="-1" role="option" aria-selected="false">' +
              avatar(a) +
              '<span><strong>' +
              esc(a.name) +
              ' · ' +
              esc(a.role) + ' · ' + esc(floorName(a)) +
              '</strong><small>' +
              esc(a.summary) +
              ' · ' +
              esc(project(a.project)?.name || 'Idle') +
              '</small></span><i class="dot"></i></button>',
          )
          .join('') || '<p class="empty">No agent or task found</p>';
      results.hidden = false;
      input.setAttribute('aria-expanded', 'true');
    }
    room = 0;
    applyFilters();
  }
  function chooseMatch(id) {
    reset();
    reveal(id);
    inspect(id);
  }
  input.addEventListener('input', search);
  input.addEventListener('focus', search);
  input.addEventListener('keydown', (e) => {
    const options = $$('.result');
    if (e.key === 'Escape') {
      e.preventDefault();
      reset();
      input.blur();
      return;
    }
    if (e.key === 'Tab') hideMatches();
    if (!options.length || results.hidden) return;
    if (e.key === 'Enter') {
      e.preventDefault();
      chooseMatch(options[Math.max(selection, 0)].dataset.id);
    }
    if (['ArrowDown', 'ArrowUp'].includes(e.key)) {
      e.preventDefault();
      selection =
        (selection + (e.key === 'ArrowDown' ? 1 : selection < 0 ? 0 : -1) + options.length) % options.length;
      options.forEach((b, i) => b.setAttribute('aria-selected', i === selection));
      input.setAttribute('aria-activedescendant', options[selection].id);
      options[selection].scrollIntoView({ block: 'nearest' });
    }
  });
  results.onclick = (e) => {
    const choice = e.target.closest('.result');
    if (choice) chooseMatch(choice.dataset.id);
  };
  $('#clear').onclick = () => {
    input.value = '';
    search();
    input.focus();
  };
  document.addEventListener('pointerdown', (e) => {
    if (!e.target.closest('.search')) hideMatches();
  });

  // Native modal dialogs provide Escape, focus trapping and focus restoration.
  function heading(title, id) {
    return (
      '<div class="dialog-heading"><h2 id="' +
      id +
      '">' +
      esc(title) +
      '</h2>' +
      '<button class="icon-btn" data-close title="Close" aria-label="Close">' +
      icon('x') +
      '</button></div>'
    );
  }
  function showDialog(title, body) {
    modal.innerHTML = heading(title, 'dialog-title') + '<div class="dialog-body">' + body + '</div>';
    if (!modal.open) modal.showModal();
    else $('[data-close]', modal)?.focus({ preventScroll: true });
    modal.scrollTop = 0;
  }
  $('#appearance').onclick = () => {
    dialogView = 'appearance';
    const portraits = [16, ...skins].map(index =>
      `<button data-look="${index}" aria-pressed="${look === index}"
          aria-label="${index === 16 ? 'Default manager' : 'Character ' + (index + 1)}">
        <img src="${imagePath(index + '-face')}" alt="">${icon('check')}
      </button>`).join('');
    showDialog('Choose your character',
      '<p class="message">You manage this floor. Choose a look, then visit a colleague.</p>' +
      '<div class="portrait-list">' + portraits + '</div>');
    $('.portrait-list [aria-pressed=true]').focus({ preventScroll: true });
    $('.portrait-list').onclick = async event => {
      const choice = event.target.closest('[data-look]');
      if (!choice) return;
      const index = Number(choice.dataset.look);
      showManager(index);
      modal.close();
      try {
        await window.webkit.messageHandlers.office.postMessage('look:' + index);
      } catch {
        notify('Character selected for this window only');
      }
    };
  };
  function openCafe(id = '') {
    dialogView = 'cafe';
    const options = pageAgents.map(a =>
      `<option value="${esc(a.id)}">${esc(a.name)} · ${esc(a.role)}</option>`).join('');
    showDialog('Coffee break', `
      <label class="bar-order" for="customer">Who’s taking a break?
        <select id="customer"><option value="">You</option>${options}</select>
      </label>
      <div class="treats">
        <button data-serve="coffee"><span class="machine-preview"></span>
          <strong>Espresso</strong><small>Grind, brew &amp; steam milk</small></button>
        <button data-serve="granola"><span class="meal-preview"></span>
          <strong>Granola</strong><small>Yogurt, oats &amp; berries</small></button>
      </div>
      <p class="message">Breaks only change the animation. Codex keeps working.</p>`);
    const customer = $('#customer');
    function preview() {
      const a = agent(customer.value);
      dress($('.meal-preview'), a ? face(a) : look);
    }
    customer.value = id;
    customer.onchange = preview;
    preview();
    $('.treats').onclick = event => {
      const choice = event.target.closest('[data-serve]');
      if (!choice) return;
      modal.close();
      movement.serve(choice.dataset.serve, customer.value);
    };
  }
  $('#break').onclick = $('#cafe').onclick = () => openCafe();
  for (const dialog of [modal, drawer]) {
    dialog.addEventListener('click', (event) => {
      if (event.target.closest('[data-close]')) dialog.close();
      if (event.target !== dialog) return;
      const r = dialog.getBoundingClientRect();
      if (
        event.clientX < r.left ||
        event.clientX > r.right ||
        event.clientY < r.top ||
        event.clientY > r.bottom
      )
        dialog.close();
    });
  }

  function applyFilters() {
    if (projectFilter && (!project(projectFilter) || !here(project(projectFilter)))) projectFilter = '';
    const candidates = office.agents.filter(
      (a) => here(a) && matches(a) && (!projectFilter || a.project === projectFilter),
    );
    const pages = pagesFor(candidates.filter((a) => status === 'all' || a.status === status));
    roomCount = pages.length;
    const preferred = inspector || highlighted;
    const followed = preferred ? pages.findIndex((row) => row.some((a) => a.id === preferred)) : -1;
    room = followed >= 0 ? followed : Math.max(0, Math.min(room, roomCount - 1));
    pageAgents = pages[room] || [];
    displayedRoom = room;
    positionMap();
    $('.pager').hidden = roomCount < 2;
    const text = 'Room ' + (room + 1) + ' / ' + roomCount;
    if ($('#page').textContent !== text) $('#page').textContent = text;
    for (const b of $$('.filters button')) {
      const value = b.dataset.status;
      b.setAttribute('aria-pressed', status === value);
      const count = candidates.filter((a) => value === 'all' || a.status === value).length;
      $('.number', b).textContent = count;
      b.hidden = ['stale', 'blocked'].includes(value) && !count && status !== value;
    }
    if ($('#project').value !== projectFilter) $('#project').value = projectFilter;
    $('#project-name').textContent = project(projectFilter)?.name || 'All threads';
    $('.picker').classList.toggle('active', !!projectFilter);
    for (const b of $$('.project-btn')) b.setAttribute('aria-pressed', b.dataset.filter === projectFilter);
    $('#no-results').hidden = pageAgents.length > 0;
    const filtered = query || status !== 'all' || projectFilter;
    const f = floors.current();
    $('#empty').textContent = phase === 'offline' ? 'Local connection unavailable'
      : phase === 'connecting' ? 'Connecting to local Codex…'
      : filtered ? 'No matching agents on this floor'
      : f.id && !f.roots.some(r => r.available) ? 'Project folder unavailable · Check it in Codex'
      : f.id ? 'No recent agents · Start work or reopen a chat in Agents'
      : 'No recent activity outside projects';
    $('#reset').hidden = !filtered;
  }
  function reset() {
    query = projectFilter = input.value = highlighted = '';
    status = 'all';
    room = 0;
    hideMatches();
    applyFilters();
  }
  function filterByProject(id) {
    highlighted = '';
    room = 0;
    hideMatches();
    projectFilter = id;
    applyFilters();
    if (pageAgents[0]) centerOn(pageAgents[0].id);
  }
  function reveal(id) {
    if (!agent(id)) return;
    if (!here(agent(id))) floors.choose(agent(id).floor);
    if (modal.open) modal.close();
    highlight(id);
    mapButton(id)?.focus({ preventScroll: true });
  }
  function locate(id) {
    reset();
    reveal(id);
  }
  function nextPage(step) {
    if (roomCount < 2) return;
    highlighted = '';
    room = (room + step + roomCount) % roomCount;
    applyFilters();
    if (zoom > 1) pan.scrollTo({ left: 0, top: 0, behavior: motion() });
  }
  $('#next').onclick = () => nextPage(1);
  $('#prev').onclick = () => nextPage(-1);

  function activity(events) {
    return (
      events
        .map((e) => {
          const a = agent(e.agent);
          if (!a) return '';
          return `<button class="feed-item" data-inspect="${a.id}">${avatar(a)}<span><b>${esc(a.name)}</b> ${esc(e.message)}</span>${timeTag(e.time)}</button>`;
        })
        .join('') || '<p class="empty">Waiting for activity</p>'
    );
  }
  function directory() {
    return (
      office.agents
        .map(
          (a) => `<button class="feed-item roster" data-inspect="${a.id}" data-status="${a.status}">
      ${avatar(a)}<span><b>${esc(a.name)}</b> · ${esc(a.role)}<span class="subline">${esc(floorName(a))} · ${esc(project(a.project).name)}</span>
      <span class="subline">${esc(a.log[0]?.message || a.turn)} · ${timeTag(a.log[0]?.time || a.last)}</span></span>
      <span class="state"><i class="dot"></i>${esc(stateText(a))}</span></button>`,
        )
        .join('') || '<p class="empty">No sessions in this window.</p>'
    );
  }
  function replaceKeepingFocus(container, html) {
    const activeButton = container.contains(document.activeElement) ? document.activeElement : null;
    const id = activeButton?.dataset.inspect || activeButton?.dataset.locate || activeButton?.dataset.filter;
    if (container.innerHTML === html) return;
    container.innerHTML = html;
    if (id)
      $(
        '[data-inspect="' + id + '"],[data-locate="' + id + '"],[data-filter="' + id + '"]',
        container,
      )?.focus({ preventScroll: true });
  }
  // Keep order stable while working agents record new events at different times.
  const threadOrder = new Map();
  function organize(snapshot) {
    for (const thread of snapshot.projects)
      if (!threadOrder.has(thread.id)) threadOrder.set(thread.id, threadOrder.size);
    snapshot.projects.sort(
      (a, b) => Number(!!b.active) - Number(!!a.active) || threadOrder.get(a.id) - threadOrder.get(b.id),
    );
    const known = new Set(snapshot.agents.map((a) => a.id));
    for (const id of skinMap.keys()) if (!known.has(id)) skinMap.delete(id);
    const grouped = new Map();
    for (const a of snapshot.agents) {
      if (!grouped.has(a.floor)) grouped.set(a.floor, []);
      grouped.get(a.floor).push(a);
    }
    for (const occupants of [...grouped.values()].flatMap(pagesFor)) {
      const used = new Set();
      for (const a of occupants) {
        let skin = skins[a.avatar] ?? skinMap.get(a.id);
        if (skin == null || used.has(skin)) skin = skins.find((s) => !used.has(s));
        skinMap.set(a.id, skin);
        used.add(skin);
      }
    }
    return snapshot;
  }
  let teamSignature = '';
  function overview() {
    floors.render(phase === 'live');
    const threads = office.projects.filter(here);
    const events = office.events.filter(e => agent(e.agent) && here(agent(e.agent)));
    const values = [
      office.agents.length,
      office.agents.filter(active).length,
      office.agents.filter((a) => !a.lead).length,
      office.projects.length,
    ];
    $$('.stat b').forEach((b, i) => (b.textContent = values[i]));
    $('.count').textContent = threads.length;
    $('.picker').hidden = threads.length < 2 && !projectFilter;
    const signature = JSON.stringify([
      floors.current().id, office.projects.map((p) => [p.id, p.name, p.active, p.workspace, p.floor]),
      office.agents.map((a) => [a.id, a.name, a.project, a.status, face(a)]),
    ]);
    if (teamSignature !== signature) {
      teamSignature = signature;
      $('#project').innerHTML =
        '<option value="">All threads</option>' +
        threads.map((p) => '<option value="' + p.id + '">' + esc(p.name) + '</option>').join('');
      replaceKeepingFocus(
        $('#project-list'),
        threads
          .map((p, i) => {
            const list = members(p.id);
            const description = p.active
              ? p.active + ' active'
              : list.some((a) => a.status === 'blocked')
                ? 'Failed'
                : list.some((a) => a.status === 'stale')
                  ? 'Quiet'
                  : 'Idle';
            return `<article class="project"><button class="project-btn" data-filter="${p.id}" title="${esc(p.name)}">
          ${symbol(i)}<span>${esc(p.name)}</span></button>
          <div class="assigned">${list.map((a) => `<button data-locate="${a.id}" title="Locate ${esc(a.name)} · ${esc(a.role)}" aria-label="Locate ${esc(a.name)} · ${esc(a.role)}">${avatar(a)}</button>`).join('')}
          <small>${description}</small></div></article>`;
          })
          .join('') || '<p class="empty">No active threads in the last 15 minutes. Open Agents for saved conversations.</p>',
      );
    }
    const activityKey = teamSignature + JSON.stringify(events);
    if (lastActivity !== activityKey) {
      lastActivity = activityKey;
      replaceKeepingFocus($('#feed'), activity(events.slice(0, 12)));
      if (modal.open && dialogView === 'history')
        replaceKeepingFocus($('#all-events'), activity(events));
    }
    if (modal.open && dialogView === 'directory') {
      const key = JSON.stringify([teamSignature, office.agents.map((a) => a.log[0])]);
      if (lastNote !== key) {
        lastNote = key;
        replaceKeepingFocus($('#roster'), directory());
      }
    }
    $$('time[data-ms]').forEach((t) => {
      const label = delayLabel(+t.dataset.ms);
      if (label !== t.textContent) t.textContent = label;
    });
  }
  function inspect(id) {
    if (!agent(id)) return;
    if (!here(agent(id))) floors.choose(agent(id).floor);
    if (modal.open) modal.close();
    inspector = id;
    highlight('');
    centerOn(id);
    updateDrawer();
    if (!drawer.open) drawer.showModal();
    drawer.scrollTop = 0;
  }
  function updateDrawer() {
    if (!inspector) return;
    const a = agent(inspector);
    if (!a) {
      if (drawer.dataset.key !== 'expired') {
        drawer.dataset.key = 'expired';
        drawer.innerHTML =
          heading('Agent details', 'inspector-name') +
          '<p class="dialog-body">This agent is no longer in the recent activity window.</p>';
        $('[data-close]', drawer).focus();
      }
      return;
    }
    const p = project(a.project);
    const request = requestFor(a);
    const lead = agent(a.project);
    const team = members(a.project);
    const key = JSON.stringify([
      a.id,
      a.role,
      a.turn,
      a.status,
      a.note,
      a.task,
      request,
      a.log,
      p.name,
      phase,
      paused,
      lead?.note,
      team.map((m) => [m.id, m.status, face(m)]),
    ]);
    if (drawer.dataset.key !== key) {
      drawer.dataset.key = key;
      const notice =
        phase === 'offline'
          ? 'Disconnected · showing last known state'
          : paused
            ? 'Display paused · Codex continues running'
            : 'Local Codex · Live activity';
      const closed = a.status === 'idle' || a.status === 'blocked';
      const title =
        a.status === 'stale'
          ? 'No update for five minutes. The turn may still be running.'
          : a.status === 'collaborating'
            ? 'Other agents are active in this thread.'
            : a.status === 'blocked'
              ? 'Codex recorded a failed turn. Check the original thread for details.'
              : '';
      const handoff = team.filter((b) => b.id !== a.id);
      const html =
        heading('Agent details', 'inspector-name') +
        `<div class="dialog-body">
        <div class="identity">${avatar(a)}<div><h2>${esc(a.name)}</h2><p>${esc(teamLabel(a))}</p></div>
        <span class="state" data-status="${a.status}"><i class="dot"></i>${esc(stateText(a))}</span></div>
        <div class="sync">${notice}</div>
        ${request ? '<p class="attention-detail"><b>' + esc(attentionTitle[request.kind]) + '</b>' + esc(request.text) + '</p>' : ''}
        <button class="primary talk-open" data-talk-open>${icon('messages-square')}${request?.kind === 'question' ? 'Answer question' : 'Open chat'}</button>
        <div class="visit-options">
          <button data-visit>${icon('messages-square')}Walk over &amp; chat</button>
          <button data-break>${icon('coffee')}Take a break</button>
        </div>
        <section class="assignment">
          <h3>${symbol(office.projects.indexOf(p))}<span>${esc(p.name)}</span></h3>
          ${p.workspace ? '<p>' + esc(p.workspace) + '</p>' : ''}
          ${a.lead ? '' : '<div class="subheading">Assigned role</div><p>' + esc(a.role) + '</p>'}
          <div class="roster-detail"><strong>Latest recorded step</strong>
          <p>${esc(a.log[0]?.message ? a.log[0].message[0].toUpperCase() + a.log[0].message.slice(1) : a.turn)}</p></div>
          ${title ? '<p class="explain">' + esc(title) + '</p>' : ''}
          <div class="task-meta"><span>${icon('timer')}${closed ? 'Turn duration' : a.status === 'stale' ? 'Last known duration' : 'Current turn'}</span><b id="elapsed"></b></div>
          <div class="task-meta">Last update ${timeTag(a.last)}</div>
        </section>
        ${lead?.note ? '<h3 class="subheading">' + (a.lead ? 'Latest public update' : 'Thread update from ' + esc(lead.name)) + '</h3><p class="message">' + esc(lead.note) + '</p>' : ''}
        <h3 class="subheading">Recorded activity</h3>
        <div class="timeline">${a.log
          .slice(0, 6)
          .map(
            (e) =>
              '<div class="event"><i class="dot"></i><span>' +
              esc(e.message[0].toUpperCase() + e.message.slice(1)) +
              '</span>' +
              timeTag(e.time) +
              '</div>',
          )
          .join('')}</div>
        ${handoff.length ? '<h3 class="subheading">Same thread</h3>' + handoff.map((b) => `<button class="member" data-member="${b.id}">${avatar(b)}<span>${esc(b.name)} · ${esc(b.role)}</span>${icon('arrow-right')}</button>`).join('') : ''}
        <p class="session-label">Session <code>${esc(a.id)}</code></p>
      </div>`;
      if (!drawer.open) drawer.innerHTML = html;
      else {
        const keepAction = ['[data-talk-open]', '[data-visit]', '[data-break]'].find(s => document.activeElement.matches(s)),
          keep = document.activeElement.dataset.member,
          top = drawer.scrollTop;
        $('.dialog-body', drawer)?.remove();
        drawer.insertAdjacentHTML('beforeend', html.slice(html.indexOf('<div class="dialog-body">')));
        if (keepAction) $(keepAction, drawer)?.focus({ preventScroll: true });
        else if (keep)
          ($('[data-member="' + keep + '"]', drawer) || $('[data-close]', drawer)).focus({
            preventScroll: true,
          });
        drawer.scrollTop = top;
      }
    }
    if ($('#elapsed')) $('#elapsed').textContent = a.elapsed === null ? 'Unavailable' : clock(a.elapsed);
  }
  drawer.addEventListener('close', () => {
    inspector = '';
    drawer.dataset.key = '';
    applyFilters();
  });
  drawer.addEventListener('click', (e) => {
    if (e.target.closest('[data-visit], [data-break]')) {
      const id = inspector;
      drawer.close();
      if (!mapButton(id)) locate(id);
      if (e.target.closest('[data-visit]')) movement.visitAgent(id);
      else openCafe(id);
      return;
    }
    if (e.target.closest('[data-talk-open]')) {
      const target = inspector;
      window.webkit.messageHandlers.office.postMessage('talk:' + target).then(() => {
        if (inspector === target) drawer.close();
      }).catch(() => {
        const button = $('[data-talk-open]', drawer);
        if (button && inspector === target) button.textContent = 'Session unavailable · Retry';
      });
      return;
    }
    const id = e.target.closest('[data-member]')?.dataset.member;
    if (!id) return;
    reset();
    inspect(id);
    $('[data-close]', drawer).focus({ preventScroll: true });
  });
  $('#new').onclick = () => {
    dialogView = 'directory';
    lastNote = '';
    showDialog(
      'All agents',
      '<p class="message">Current and recently finished Codex turns on this Mac. Select an agent for details.</p><div id="roster">' +
        directory() +
        '</div>',
    );
  };
  function showActivity(value) {
    $('#threads-tab').setAttribute('aria-pressed', !value);
    $('#activity-tab').setAttribute('aria-pressed', value);
    $('#thread-panel').hidden = $('#about').hidden = value;
    $('#feed').hidden = $('#history').hidden = !value;
  }
  $('#threads-tab').onclick = () => showActivity(false);
  $('#activity-tab').onclick = () => showActivity(true);
  function showHistory() {
    dialogView = 'history';
    const events = office.events.filter(e => agent(e.agent) && here(agent(e.agent)));
    showDialog('Activity · ' + floors.current().name, '<div id="all-events">' + activity(events) + '</div>');
  }
  $('#history').onclick = showHistory;
  $('#about').onclick = () => {
    dialogView = 'about';
    showDialog(
      'Local Codex monitor',
      `<section class="about">
      <p>AgentHQ checks this Mac’s Codex records every two seconds. Pausing the dashboard leaves the menu bar and Codex running. Choose Quit AgentHQ to stop monitoring.</p>
      <h3>Project floors</h3><p>Each local Codex project has a floor. Others collects work outside projects. Choose Manage to hide or restore floors. The top totals and search cover active floors. The menu bar still monitors the whole Mac.</p>
      <h3>Start work</h3><p>Open a project and choose Start work to begin a chat in its folder. Choose Agents to find older conversations. Press ⌘N to chat with Codex on any floor. Add a folder only if you need one.</p>
      <h3>Who’s here</h3><p>Each lead represents a conversation. Its short name uses the last four characters of its thread ID. Delegates use Codex nicknames and assignment labels. Select a thread to isolate the team.</p>
      <h3>Reading the floor</h3><p>Working means one turn is in progress. Team means multiple turns are running in the same conversation. It does not imply a meeting. Failed marks a failed turn. Quiet means the last update was more than five minutes ago. Completed and interrupted turns move to the lounge.</p>
      <p>Sessions leave the view after 15 minutes without updates. The displayed times and events reflect the latest turn. The people and seating are illustrative. Codex does not report a completion percentage here.</p>
      <h3>When an agent visits</h3><p>Agents wait beside you until you answer. Press Enter to answer in AgentHQ Chat. Choose an option or type an answer, then review and send. Send answer reaches the current AgentHQ turn. Queue answer adds a reply for the next turn of a conversation running elsewhere. Permissions have their own prompt. Use × to dismiss a failed task or optional follow-up without retrying it.</p>
      <h3>Talk to Codex</h3><p>Select an agent and choose Open chat. You can also press ⌘J or use Chat in the menu bar. Send with ⌘Return. If Codex is busy in another app, Queue message sends a follow-up for its next turn. The voice settings let you choose a language, a hold-to-talk shortcut and spoken replies. A task running in another client must be steered there.</p>
      <h3>Workspaces</h3><p>Open Settings (⌘,) to choose Codex Office, Nordic Office, Kyoto Garden or Orbit Station. Your Mac remembers the selection. Agents, filters and activity stay in place.</p>
      <h3>Lighting</h3><p>Automatic follows your Mac’s local time. Day starts at 07:00 and night starts at 19:00, even while the display is paused. Use the sun or moon menu to keep any workspace in day or night mode.</p>
      <h3>Explore the office</h3><p>Choose your character under You. Hold an arrow key to walk. Turn at the dotted paths. When a colleague lights up, press Enter or click Chat with their name. You decide when to send a message.</p>
      <p>Use Paths to click a walkway, or choose Visit &amp; chat and pick a colleague to open their chat on arrival. Escape cancels a visit. Choose Café for a break. Codex keeps running while you explore.</p>
      <h3>Office motion</h3><p>Action badges reflect the latest recorded action, such as a file edit, search or team update. Use the walking icon to turn off animations while keeping live updates on.</p>
      <h3>Updates</h3><p>AgentHQ checks GitHub at launch and daily. When ↑ appears, finish active chats, save drafts and choose <strong>Update &amp; Restart</strong> in the robot menu. Use the gear for manual checks and settings.</p>
      <h3>Privacy</h3><p>AgentHQ reads local activity for this macOS user. The update request sends no Codex records. The app excludes full prompts, raw terminal output and internal reasoning.</p></section>`,
    );
  };
  function showSidebar(value) {
    sidebar = value;
    $('#overview').hidden = !value || expanded;
    $('#toggle').setAttribute('aria-expanded', !$('#overview').hidden);
    tool(
      '#toggle',
      value ? 'panel-right-close' : 'panel-right-open',
      value ? 'Hide floors and activity' : 'Show floors and activity',
    );
    sizeMap();
  }
  function expand() {
    expanded = !expanded;
    document.body.classList.toggle('expanded', expanded);
    tool('#expand', expanded ? 'minimize' : 'maximize', expanded ? 'Exit expanded view' : 'Expand office');
    showSidebar(sidebar);
    window.scrollTo({ top: 0 });
  }
  $('#toggle').onclick = () => {
    showSidebar(!sidebar);
    if (matchMedia('(max-width:1000px)').matches) {
      if (sidebar) $('#overview').scrollIntoView({ block: 'start', behavior: motion() });
      else notify('Floors and activity hidden');
    }
  };
  $('#expand').onclick = expand;
  $('#labels').onclick = () => {
    hiddenLabels = !hiddenLabels;
    scene.classList.toggle('clean', hiddenLabels);
    $('#labels').setAttribute('aria-pressed', !hiddenLabels);
    tool('#labels', hiddenLabels ? 'eye' : 'tags', hiddenLabels ? 'Show task labels' : 'Hide task labels');
  };
  $('#project').onchange = (e) => filterByProject(e.target.value);
  $('.filters').onclick = (e) => {
    const b = e.target.closest('button');
    if (!b) return;
    status = b.dataset.status;
    room = 0;
    highlight('');
    const first = $('.agent:not(.dim)');
    if (first && (zoom > 1 || split)) centerOn(first.dataset.id);
  };
  $('#project-list').onclick = (e) => {
    const id = e.target.closest('[data-locate]')?.dataset.locate;
    if (id) return locate(id);
    const filter = e.target.closest('[data-filter]')?.dataset.filter;
    if (filter) filterByProject(filter === projectFilter ? '' : filter);
  };
  document.addEventListener('click', (e) => {
    const id = e.target.closest('[data-inspect]')?.dataset.inspect;
    if (id) {
      reset();
      reveal(id);
      inspect(id);
    }
  });
  document.addEventListener('keydown', (e) => {
    if (modal.open || drawer.open) return;
    if ((e.ctrlKey || e.metaKey) && [',', '3'].includes(e.key)) {
      e.preventDefault();
      $('#settings').click();
    } else if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 'k') {
      e.preventDefault();
      if (expanded) expand();
      input.focus();
      input.select();
    } else if (e.key === 'Escape' && e.target !== input) {
      if (movement.cancel()) return;
      if (expanded) expand();
      else reset();
    }
  });
  $('#reset').onclick = reset;
  $('#in').onclick = () => {
    zoom = Math.min(2, zoom + 0.25);
    sizeMap();
  };
  $('#out').onclick = () => {
    zoom = Math.max(1, zoom - 0.25);
    sizeMap();
  };
  $('#percent').onclick = () => {
    zoom = 1;
    sizeMap();
  };
  let drag;
  pan.addEventListener('pointerdown', (e) => {
    if (zoom === 1 || e.target.closest('button') || e.pointerType !== 'mouse' || e.button !== 0) return;
    pan.setPointerCapture(e.pointerId);
    pan.classList.add('dragging');
    drag = [e.clientX + pan.scrollLeft, e.clientY + pan.scrollTop];
  });
  pan.addEventListener('pointermove', (e) => {
    if (drag) pan.scrollTo(drag[0] - e.clientX, drag[1] - e.clientY);
  });
  pan.addEventListener('lostpointercapture', () => {
    drag = null;
    pan.classList.remove('dragging');
  });
  function connection() {
    const button = $('#live'),
      stopped = paused || phase === 'connecting' || (phase === 'offline' && office.agents.length > 0);
    document.body.classList.toggle('paused', stopped);
    movement.setPaused(stopped);
    document.body.classList.toggle('unavailable', phase === 'offline');
    const text = paused
      ? 'Paused'
      : phase === 'live'
        ? 'Live'
        : phase === 'offline'
          ? 'Offline'
          : 'Connecting';
    const action = paused ? 'Resume display' : phase === 'offline' ? 'Retry connection' : 'Pause display';
    button.title = action + ' · Monitoring only';
    button.setAttribute('aria-label', text + ' · ' + action);
    button.disabled = phase === 'connecting';
    if (button.dataset.mode !== text) {
      button.dataset.mode = text;
      button.innerHTML = text + (phase === 'connecting' ? '' : '<i></i>' + icon(stopped ? 'play' : 'pause'));
    }
    $('#sync').textContent =
      (paused ? 'Paused' : phase === 'live' ? 'This Mac · Updated' : 'Last sync') +
      ' ' +
      (lastSync ? stamp(lastSync) : 'pending');
    $('#offline').hidden = phase !== 'offline';
    if (phase === 'offline')
      $('#offline').textContent = lastSync
        ? 'Disconnected · Last update ' + stamp(lastSync) + ' · Retrying…'
        : 'Waiting for local records. Sign in and start a Codex task on this Mac. Open the menu bar robot for setup help. AgentHQ retries automatically.';
  }
  function render() {
    connection();
    overview();
    applyFilters();
    updateDrawer();
    if (!results.hidden && query && input === document.activeElement) {
      const chosen = $('.result[aria-selected="true"]')?.dataset.id;
      search();
      if (chosen) {
        const row = $('.result[data-id="' + chosen + '"]');
        if (row) {
          selection = $$('.result').indexOf(row);
          row.setAttribute('aria-selected', 'true');
          input.setAttribute('aria-activedescendant', row.id);
        }
      }
    }
  }

  // Never synthesize progress or replace a missing source with the demo.
  async function poll() {
    if (paused || request) return;
    const controller = new AbortController();
    request = controller;
    const timeout = setTimeout(() => controller.abort(), 6500);
    try {
      const data = await Promise.race([
        window.webkit.messageHandlers.office.postMessage('snapshot'),
        new Promise((_, reject) => {
          controller.signal.addEventListener('abort', () => reject(Error('Read cancelled')), { once: true });
        }),
      ]);
      if (
        !Array.isArray(data.agents) ||
        !Array.isArray(data.events) ||
        !Array.isArray(data.projects) ||
        !Number.isFinite(data.now) ||
        !data.agents.every(
          (a) => /^[a-zA-Z0-9_-]+$/.test(a.id) && data.projects.some((p) => p.id === a.project),
        ) ||
        !data.projects.every((p) => /^[a-zA-Z0-9_-]+$/.test(p.id))
      )
        throw Error('Unknown local data format');
      if (!paused && !controller.signal.aborted) {
        const previous = floors.current().id;
        office = organize(floors.read(data));
        if (previous !== floors.current().id) {
          movement.cancel();
          reset();
        }
        lastSync = data.now;
        phase = 'live';
      }
    } catch {
      if (!paused) phase = 'offline';
    } finally {
      clearTimeout(timeout);
      request = null;
      render();
      if (pendingAgent && phase === 'live') openFromMenu();
    }
  }
  $('#live').onclick = () => {
    if (phase === 'offline') {
      poll();
      return;
    }
    paused = !paused;
    if (paused) {
      request?.abort();
    } else {
      phase = 'connecting';
      poll();
    }
    connection();
    floors.render(phase === 'live');
    updateDrawer();
    notify(paused ? 'Dashboard paused · Menu bar stays live' : 'Refreshing local activity');
  };
  window.addEventListener('focus', () => {
    if (!paused && !request) poll();
  });
  // The native monitor owns the refresh timer, even when the window is closed.
  window.addEventListener('office-tick', poll);
  function openFromMenu() {
    const id = pendingAgent;
    pendingAgent = '';
    if (!agent(id)) {
      notify(floors.hiddenAgent(id) ? 'This floor is inactive. Enable it under Manage.' : 'This agent has left the recent activity window.');
      return;
    }
    if (expanded) expand();
    reset();
    inspect(id);
  }
  window.addEventListener('office-inspect', ({ detail }) => {
    pendingAgent = detail;
    if (paused) $('#live').click();
    else if (!request && phase === 'live' && agent(detail)) openFromMenu();
    else poll();
  });
  // The Mac menu sends only fixed navigation actions. Refresh preserves the display pause.
  window.addEventListener('office-command', ({ detail }) => {
    if (detail === 'refresh') {
      if (paused) notify('Display paused · Resume to refresh');
      else poll();
      return;
    }
    if (drawer.open) drawer.close();
    if (modal.open) modal.close();
    if (expanded && detail !== 'settings') expand();
    if (detail === 'search') {
      input.focus();
      input.select();
    } else if (detail === 'history') {
      showHistory();
    } else if (['new', 'settings', 'about'].includes(detail)) {
      document.getElementById(detail).click();
    }
  });
  $$('[data-icon]').forEach((el) => {
    el.innerHTML = icon(el.dataset.icon);
  });
  if (!/Mac|iPhone|iPad/.test(navigator.platform)) $('kbd').textContent = 'Ctrl K';
  buildMap();
  sizeMap();
  connection();
  floors.render(false);
  poll();
  new ResizeObserver(() => {
    if ($('.viewport').clientWidth !== baseWidth) sizeMap();
  }).observe($('.viewport'));
  window.addEventListener('resize', sizeMap);
})();

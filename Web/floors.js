/* Project floors are independent of the rooms needed to seat a large team.
   Starting a chat sends an opaque project ID, folder index and catalog revision. */
(() => {
  'use strict';
  function create({ $, esc, icon, avatar, active, needsInput, show, notify, changed }) {
    const post = message => window.webkit.messageHandlers.office.postMessage(message);
    const modal = $('#modal'), start = $('#start-work'), list = $('#floor-list');
    const others = {id: '', name: 'Others', roots: [], number: '●'};
    const preferences = window.officeFloorPrefs || {};
    let selected = preferences.selected;
    let inactive = new Set(preferences.inactive || []);
    let catalog = [others], visible = [others], source, online = false, launching = false;
    let displayed = '';
    const onFloor = item => (item.floor || '') === selected;
    const floorFor = id => visible.find(f => f.id === id);
    const current = () => floorFor(selected) || others;
    const include = item => !inactive.has(item.floor || '');

    function read(snapshot) {
      source = snapshot;
      const ids = new Set(['']);
      const projects = (snapshot.floors || []).filter(f => {
        if (!f || !/^[a-zA-Z0-9_-]+$/.test(f.id) || ids.has(f.id)) return false;
        ids.add(f.id);
        return true;
      });
      catalog = [others, ...projects.map((f, index) => ({
        ...f, number: String(index + 1).padStart(2, '0'), roots: f.roots || [],
      }))];
      inactive = new Set([...inactive].filter(id => id && ids.has(id)));
      visible = catalog.filter(f => !inactive.has(f.id));
      for (const row of [...snapshot.projects, ...snapshot.agents]) {
        if (!ids.has(row.floor)) row.floor = '';
      }
      if (selected == null) {
        const first = snapshot.agents.find(a => include(a) && active(a)) || snapshot.agents.find(include);
        selected = first?.floor || '';
      }
      if (!floorFor(selected)) selected = '';
      const agents = snapshot.agents.filter(include);
      const known = new Set(agents.map(a => a.id));
      return {...snapshot, agents, projects: snapshot.projects.filter(include),
        events: snapshot.events.filter(e => known.has(e.agent))};
    }
    function save() {
      return post('floors:' + JSON.stringify({selected, inactive: [...inactive]}));
    }
    function choose(id) {
      if (!floorFor(id)) return;
      if (modal.open) modal.close();
      selected = id;
      changed(read(source));
      save().catch(() => notify('Floor changed for this window only'));
    }
    function badge(f) {
      return '<span class="level" aria-hidden="true">' + (f.id ? f.number : icon('layers')) + '</span>';
    }
    function rows() {
      return visible.map(f => {
        const team = source.agents.filter(a => a.floor === f.id);
        const running = team.filter(active).length;
        const failed = team.filter(a => a.status === 'blocked').length;
        const questions = team.filter(a => a.status !== 'blocked' && needsInput(a)).length;
        const state = team.length ? running + ' active of ' + team.length + ' recent' : 'No recent agents';
        const title = (f.id ? 'Floor ' + f.number + ' · ' + f.name : 'Others · Outside projects') +
          ' · ' + state + (failed ? ' · ' + failed + ' failed' : '') +
          (questions ? ' · ' + questions + ' need your input' : '');
        const faces = team.slice(0, 3).map(avatar).join('');
        return '<button class="floor-row" data-floor="' + f.id + '" title="' + esc(title) +
          '" aria-label="' + esc(title) + '" aria-current="' + (f.id === selected) + '">' +
          badge(f) + '<span class="level-title">' + esc(f.name) + '</span>' +
          (questions ? '<span class="floor-question">?</span>' : '') +
          (failed ? '<span class="floor-failed">' + icon('triangle-alert') + failed + '</span>' : '') +
          '<span class="floor-faces">' + faces + '</span>' +
          '<span class="level-total' + (running ? ' busy' : '') + '">' +
          (running && running !== team.length ? running + '/' : '') + team.length + '</span></button>';
      }).join('');
    }
    function render(isLive) {
      online = isLive;
      const f = current();
      const available = !f.id || f.roots.some(r => r.available);
      start.disabled = (!!f.id && !online) || !available || launching;
      $('#compose').disabled = launching;
      $('#start-label').textContent = launching ? 'Opening…' : !available ? 'No folder' : f.id ? 'Start work' : 'New chat';
      start.title = !available ? 'No local project folder is available' :
        f.id ? 'Start a Codex chat in ' + f.name : 'New Codex chat (⌘N)';
      $('#floor-roster').disabled = !online;
      $('#floor-roster').setAttribute('aria-label', 'All agents on ' + f.name + ', including older chats');
      $('#floor-switcher').disabled = !source;
      $('#manage-floors').disabled = !source || !online;
      $('#floor-switcher').title = 'Switch floor · ' + f.name;
      $('#floor-name').textContent = f.name;
      $('#floor-number').innerHTML = f.id ? f.number : icon('layers');
      if (!source) return;
      const html = rows();
      if (html !== displayed) {
        const focus = list.contains(document.activeElement) ? document.activeElement.dataset.floor : null;
        const prior = list.querySelector('[aria-current=true]')?.dataset.floor;
        const top = list.scrollTop;
        list.innerHTML = displayed = html;
        list.scrollTop = top;
        if (focus != null) list.querySelector('[data-floor="' + focus + '"]')?.focus({preventScroll:true});
        const row = list.querySelector('[aria-current=true]');
        if (row && prior !== selected) {
          const y = row.getBoundingClientRect().top - list.getBoundingClientRect().top;
          if (!selected) list.scrollTop = 0;
          else if (y < list.firstElementChild.offsetHeight || y + row.offsetHeight > list.clientHeight)
            list.scrollTop += y - list.clientHeight / 2;
        }
      }
    }
    function pick(e) {
      const row = e.target.closest('[data-floor]');
      if (row) choose(row.dataset.floor);
    }
    list.onclick = pick;
    $('#floor-switcher').onclick = () => {
      show('Switch floor', '<div class="floor-options">' + rows() + '</div>' +
        '<button class="link" id="manage-here">Manage active projects</button>');
      $('.floor-options', modal).onclick = pick;
      $('#manage-here').disabled = !online;
      $('#manage-here').onclick = manage;
      $('.floor-options [aria-current=true]', modal)?.focus();
    };
    function manage() {
      const items = catalog.slice(1);
      const entries = items.map(f => '<label class="floor-choice">' + badge(f) +
        '<span>' + esc(f.name) + '</span><input type="checkbox" data-project-id="' + f.id + '"' +
        (inactive.has(f.id) ? '' : ' checked') + '></label>').join('');
      show('Active projects', '<p class="message">Choose which projects appear on the dashboard. Others stays at the top for work outside projects. Hidden projects keep running in Codex.</p>' +
        '<div class="floor-bulk"><b id="active-count"></b><button class="link" id="show-every">Select all</button>' +
        '<button class="link" id="hide-every">Clear all</button></div>' +
        '<div id="floor-choices">' + (entries || '<p class="empty">No local projects found. Add one in Codex to get a floor here.</p>') + '</div>' +
        '<p id="floor-error" role="alert"></p><div class="floor-actions"><button data-close>Cancel</button>' +
        '<button class="primary" id="save-floors">Save changes</button></div>');
      const boxes = [...modal.querySelectorAll('input[data-project-id]')];
      const count = () => {
        const n = boxes.filter(b => b.checked).length;
        $('#active-count').textContent = n + ' of ' + boxes.length + ' active';
        $('#show-every').disabled = n === boxes.length;
        $('#hide-every').disabled = !n;
      };
      $('#floor-choices').onchange = count;
      $('#show-every').onclick = () => { boxes.forEach(b => b.checked = true); count(); };
      $('#hide-every').onclick = () => { boxes.forEach(b => b.checked = false); count(); };
      count();
      const button = $('#save-floors');
      button.disabled = !items.length;
      button.onclick = async () => {
        const next = boxes.filter(b => !b.checked).map(b => b.dataset.projectId);
        const nextFloor = next.includes(selected) ? '' : selected;
        button.disabled = true;
        try {
          await post('floors:' + JSON.stringify({selected: nextFloor, inactive: next}));
          selected = nextFloor;
          inactive = new Set(next);
          if (button.isConnected) modal.close();
          changed(read(source));
        } catch {
          if (!button.isConnected) return;
          button.disabled = false;
          $('#floor-error').textContent = 'Could not save your selection. Reopen this list to refresh projects.';
        }
      };
    }
    $('#manage-floors').onclick = manage;

    async function launch(f, root) {
      if (launching || (f.id && (!online || selected !== f.id))) return;
      launching = true;
      render(online);
      try {
        await post(f.id ? 'start:' + f.id + ':' + root.index + ':' + f.revision : 'new-chat');
      } catch {
        notify(f.id ? 'Could not open this folder. Check the project in Codex and try again.' :
          'Finish the current chat action and try again.');
      } finally {
        launching = false;
        render(online);
      }
    }
    $('#compose').onclick = () => launch(others);
    start.onclick = () => {
      const f = current();
      if (!f.id || f.roots.length === 1) return launch(f, f.roots[0]);
      show('Choose a working folder', '<p class="message">Start a new chat in ' + esc(f.name) +
        '. You can review your message before sending.</p><div class="folder-options">' +
        f.roots.map(r => '<button data-root-index="' + r.index + '"' + (r.available ? '' : ' disabled') +
          '>' + icon('folder') + '<span>' + esc(r.label) + (r.available ? '' : ' · Unavailable') +
          '</span>' + icon('arrow-right') + '</button>').join('') + '</div>');
      $('.folder-options').onclick = e => {
        const button = e.target.closest('[data-root-index]');
        if (!button) return;
        const root = f.roots.find(r => r.index === Number(button.dataset.rootIndex) && r.available);
        if (!root) return;
        modal.close();
        launch(f, root);
      };
    };

    $('#floor-roster').onclick = async () => {
      const f = current();
      show('Agents · ' + f.name, '<p class="message">Open a saved conversation from this floor. Leads and their subagents are listed together.</p>' +
        '<input type="search" id="floor-search" aria-label="Search this floor" placeholder="Search agents and conversations…">' +
        '<div id="saved-agents" aria-live="polite">Loading agents…</div><p id="floor-error" role="alert"></p>');
      const panel = $('#saved-agents'), search = $('#floor-search');
      search.focus();
      try {
        const records = await post('roster:' + f.id);
        if (!panel.isConnected || !modal.open) return;
        const groups = new Map();
        for (const record of records) {
          if (!groups.has(record.project)) groups.set(record.project, []);
          groups.get(record.project).push(record);
        }
        const update = () => {
          const term = search.value.toLowerCase().trim();
          const html = [];
          for (const group of groups.values()) {
            const matching = group.filter(r => [r.title,r.role,r.name].join(' ').toLowerCase().includes(term));
            if (!matching.length) continue;
            const agents = matching.sort((a,b) => Number(b.lead) - Number(a.lead));
            html.push('<section><h3>' + esc(group[0].title) + '</h3>' + agents.map(r => {
              const live = source.agents.find(a => a.id === r.id);
              const when = live && active(live) ? 'Active' : new Date(r.last).toLocaleDateString();
              return '<button data-resume="' + esc(r.id) + '">' + (live ? avatar(live) : icon('messages-square')) +
                '<span><b>' + esc(r.name) + '</b> · ' + esc(r.role) + '</span><small>' + esc(when) +
                '</small>' + icon('arrow-right') + '</button>';
            }).join('') + '</section>');
          }
          panel.innerHTML = html.join('') || '<p class="empty">' + (term ? 'No matching agents.' :
            'No saved conversations on this floor yet.') + '</p>';
          panel.scrollTop = 0;
        };
        search.oninput = update;
        update();
        panel.onclick = async e => {
          const row = e.target.closest('[data-resume]');
          if (!row || panel.hasAttribute('aria-busy')) return;
          panel.setAttribute('aria-busy', 'true');
          try {
            await post('resume:' + f.id + ':' + row.dataset.resume);
            if (panel.isConnected) modal.close();
          } catch {
            if (panel.isConnected) $('#floor-error').textContent = 'Conversation unavailable. Reopen the agents list to refresh.';
          } finally { panel.removeAttribute('aria-busy'); }
        };
      } catch { panel.textContent = 'Could not read saved conversations. Close and try again.'; }
    };
    return {read, render, choose, onFloor, current, floorFor, hiddenAgent: id =>
      source?.agents.find(a => a.id === id && !include(a))};
  }
  window.ProjectFloors = {create};
})();

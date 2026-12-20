// Only recorded, public activity categories choose a prop. Status takes precedence
// when an agent finishes, goes quiet or reports a failure.
(() => {
  'use strict';
  const actions = new Map([
    ['started an edit', 'edit'],
    ['edited files', 'edit'],
    ['started a command', 'terminal'],
    ['ran a command', 'terminal'],
    ['read a file', 'read'],
    ['listed files', 'read'],
    ['searched files', 'search'],
    ['searched the web', 'search'],
    ['checked an image', 'image'],
    ['generated an image', 'image'],
    ['updated the plan', 'plan'],
    ['posted an update', 'chat'],
    ['posted the final reply', 'chat'],
    ['coordinated with the team', 'chat'],
    ['started a subagent', 'chat'],
    ['received a handoff', 'chat'],
    ['used a connected tool', 'tool'],
    ['used a tool', 'tool'],
    ['started a tool call', 'tool'],
    ['had a tool error', 'error'],
  ]);
  const marks = {
    edit: 'code-2',
    terminal: 'square-terminal',
    read: 'book-open',
    search: 'search',
    image: 'eye',
    plan: 'list',
    chat: 'messages-square',
    tool: 'command',
    error: 'triangle-alert',
    active: 'activity',
    rest: 'coffee',
    quiet: 'timer',
  };

  function update(button, agent, icon) {
    const event = agent.log?.[0]?.message;
    const working = agent.status === 'working' || agent.status === 'collaborating';
    const action = working ? actions.get(event) || 'active' :
      agent.status === 'blocked' ? 'blocked' : agent.status === 'stale' ? 'quiet' : 'rest';
    const description = working && event ? 'Latest recorded step · ' + agent.name + ' ' + event : '';
    if (description !== button.title) {
      button.title = description;
      if (description) button.setAttribute('aria-description', description);
      else button.removeAttribute('aria-description');
    }

    // Keep the same DOM and animation phase between polls. The dashboard can
    // rebuild the pose separately when a label, status or robot color changes.
    const current = button.querySelector('.office-action');
    if (button.dataset.action === action && current) return;
    button.dataset.action = action;
    current?.remove();
    if (action === 'blocked') return; // The failed-turn warning is already present.
    const prop = document.createElement('span');
    prop.className = 'office-action';
    prop.setAttribute('aria-hidden', 'true');
    prop.innerHTML = icon(marks[action]);
    button.querySelector('.robot').appendChild(prop);
  }

  window.OfficeActions = Object.freeze({ update });
})();

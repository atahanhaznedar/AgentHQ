/* A local illustration. Only the floor controller starts or ends a break. */
(() => {
  'use strict';
  const bar = document.getElementById('cafe');
  const captions = {
    idle: 'Café', grind: 'Grinding', brew: 'Brewing', steam: 'Steaming', ready: 'Ready', granola: 'Granola',
  };
  // Blender camera bounds, expressed in hundredths of one floor unit.
  bar.innerHTML = `
    <img class="cafe-day" alt="" src="assets/cafe/counter.webp" draggable="false">
    <img class="cafe-night" alt="" src="assets/cafe/counter-night.webp" draggable="false">
    <svg class="cafe-fx" aria-hidden="true" viewBox="0 0 252 360" preserveAspectRatio="none">
      <g class="mill">
        <circle cx="43" cy="127" r="13" stroke="#ffd277" stroke-width="2.8" stroke-dasharray="7 6.6"/>
        <circle cx="43" cy="127" r="8" fill="#262428"/>
        <path d="M43 127v-7" stroke="#ffe0a6" stroke-width="3"/>
      </g>
      <g class="crema">
        <ellipse cx="132" cy="199" rx="14" ry="9" fill="#ba682b"/>
        <ellipse cx="132" cy="198" rx="12" ry="7" fill="#4a200b"/>
      </g>
      <g class="espresso">
        <circle cx="132" cy="142" r="5" fill="#9affc2"/>
        <path d="M132 171v27" stroke="#ac531d" stroke-width="6"/>
        <path d="M131 171v27" stroke="#ffb356" stroke-width="2.5"/>
        <path class="drops" d="M132 171v27" stroke="#7e370c" stroke-dasharray="2 12" stroke-width="3"/>
        <ellipse class="foam" cx="132" cy="198" rx="9" ry="5" stroke="#f8c56d" stroke-width="2.4"/>
      </g>
      <g class="froth">
        <ellipse class="foam" cx="200" cy="187" rx="10" ry="6" stroke="white" stroke-width="4"/>
        <path d="M198 184q-7 -8 0 -16t-1 -16" stroke="#fff9ed" stroke-width="6" class="vapour"/>
        <path d="M207 184q-6 -5 0 -11t-1 -13" stroke="#fff9ed" stroke-width="5" class="vapour"/>
      </g>
      <g class="served">
        <ellipse cx="132" cy="199" rx="14" ry="9" fill="#cb8243"/>
        <path d="M132 204Q112 192 132 196Q152 192 132 204Z" fill="#fff3cd"/>
        <path d="M128 193q-7 -7 0 -15t-1 -16" stroke="#fff9ed" stroke-width="5" class="vapour"/>
        <path d="M137 193q-5 -7 0 -11t-1 -13" stroke="#fff9ed" stroke-width="4" class="vapour"/>
      </g>
      <g class="oats">
        <ellipse cx="45" cy="199" rx="32" ry="23" stroke="#ffce55" stroke-width="4" class="foam"/>
        <path d="M65 168h17M73 160v17m-53 -22v13m-6 -7h12" stroke="#fff2b3" stroke-width="5"/>
      </g>
    </svg>
    <span class="cafe-sign" aria-hidden="true">
      <svg viewBox="0 0 24 24"><path d="M3 9h14v6a5 5 0 0 1-5 5H8a5 5 0 0 1-5-5zM17 10h2a3 3 0 0 1 0 6h-2M6 3v2m4-2v2m4-2v2"/></svg>
      <span></span>
      <svg class="cafe-menu" viewBox="0 0 14 14"><path d="M5 3l4 4-4 4"/></svg>
    </span>`;
  function setPhase(phase) {
    if (!Object.hasOwn(captions, phase)) phase = 'idle';
    bar.dataset.phase = phase;
    bar.querySelector('.cafe-sign span').textContent = captions[phase];
    bar.title = phase === 'idle' ? 'Coffee bar · Espresso or granola' : 'Coffee bar · ' + captions[phase];
    bar.setAttribute('aria-label', bar.title);
  }
  setPhase('idle');
  window.CafeBar = { setPhase };
})();

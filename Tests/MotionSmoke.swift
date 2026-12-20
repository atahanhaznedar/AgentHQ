// For --smoke-test builds with TEST_MOTION=1 and the "small" synthetic fixture.
// Query the rendered WebKit page. Never read or log real thread contents.
import WebKit

@MainActor
enum MotionSmoke {
    static func run(office: LocalOffice) async throws {
        let suite = #"""
        const one = selector => document.querySelector(selector);
        const all = selector => Array.from(document.querySelectorAll(selector));
        const wait = ms => new Promise(resolve => setTimeout(resolve, ms));
        async function until(predicate, timeout = 6000) {
          const deadline = performance.now() + timeout;
          do {
            const result = predicate();
            if (result) return result;
            await wait(60);
          } while (performance.now() < deadline);
          return false;
        }
        const pressed = button => button.getAttribute('aria-pressed') === 'true';
        const walk = () => one('.agent.walking');
        const center = el => {
          const r = el.getBoundingClientRect();
          return [r.left + r.width / 2, r.top + r.height / 2];
        };
        const distance = (a, b) => Math.hypot(a[0] - b[0], a[1] - b[1]);
        const positions = () => all('.agent').map(center);
        const unchanged = original => {
          const next = positions();
          return next.length === original.length && next.every((p, i) => distance(p, original[i]) < 1);
        };
        const key = (node, key, metaKey = false) => node.dispatchEvent(new KeyboardEvent(
          'keydown', { key, metaKey, bubbles: true, cancelable: true }
        ));
        const drawer = one('#drawer');
        const live = one('#live');
        const motion = one('#motion');
        if (!await until(() => !drawer.open && !one('.agent.chosen'), 1200))
          return 'previous inspector still open';
        if (all('.agent[data-status="collaborating"]').length !== 2 ||
            all('.agent[data-status="idle"]').length !== 1)
          return 'requires the small menu fixture';
        if (!one('.agent[data-action="chat"] .office-action svg') ||
            !one('.agent[data-action="terminal"] .office-action svg') ||
            !one('.agent[data-action="rest"] .office-action svg'))
          return 'activity cues disagree with the recorded update, command or idle state';
        if (!motion?.getAttribute('aria-label') ||
            !['true','false'].includes(motion.getAttribute('aria-pressed')))
          return 'motion toggle missing an accessible name or state';
        const reduced = matchMedia('(prefers-reduced-motion: reduce)').matches;
        if (pressed(motion) === reduced) return 'motion default and system preference disagree';
        if (reduced) {
          const start = positions();
          await wait(1800);
          if (walk() || !unchanged(start)) return 'movement despite reduced motion';
          if (!motion.disabled) motion.click();
        }

        if (pressed(motion)) {
          // Hidden WebKit views and the search field intentionally suspend ambient trips.
          if (!await until(() => !document.hidden, 10000)) return 'test window is occluded';
          if (document.activeElement?.id === 'search') motion.focus({ preventScroll: true });
          // A CSS class alone is insufficient. Verify the hit target and its label both travel.
          const bot = await until(walk);
          if (!bot) return 'no automatic walk after opening the office';
          const tag = bot.querySelector('.tag');
          const start = center(bot), labelStart = center(tag);
          if (!await until(() => bot.matches('.walking') && distance(center(bot), start) > 6, 2500))
            return 'walking state without travel across the floor';
          const point = center(bot);
          const map = one('.scene').getBoundingClientRect();
          if (point[0] < map.left || point[0] > map.right || point[1] < map.top || point[1] > map.bottom)
            return 'walker outside the map';
          if (distance(center(tag), labelStart) < 2) return 'floating label left behind';
          const hit = document.elementFromPoint(...point)?.closest('.agent');
          if (hit !== bot) return 'moving agent is not clickable at its visual center';
          const name = bot.querySelector('.tag-line b').textContent;
          hit.click();
          if (!drawer.open || one('#drawer .identity h2')?.textContent !== name)
            return 'moving agent opened the wrong inspector';
          drawer.close();
          await wait(100);

          motion.click();
          await wait(900); // Permit the final return to a desk to settle.
          const rest = positions();
          await wait(500);
          if (pressed(motion) || walk() || !unchanged(rest) || live.dataset.mode !== 'Live')
            return 'disabling motion did not leave a stationary, live office';

          motion.click();
          if (!pressed(motion) || !await until(walk)) return 'motion did not restart';
          live.click();
          await wait(900);
          const paused = positions();
          const stamp = one('#sync').textContent;
          await wait(2150); // Longer than one native refresh.
          if (live.dataset.mode !== 'Paused' || !unchanged(paused) || one('#sync').textContent !== stamp)
            return 'display pause failed to freeze the map';
          live.click();
          if (!await until(() => live.dataset.mode === 'Live')) return 'live display did not resume';
          if (!walk()) {
            motion.click();
            motion.click();
          }
          if (!await until(walk)) return 'walking did not recover from a display pause';
        }

        // Recompute the map and remove the current walkers with a status filter.
        one('#in').click();
        if (one('#percent').textContent !== '125%') return 'zoom in during motion';
        one('#percent').click();
        if (one('#percent').textContent !== '100%') return 'zoom reset during motion';
        one('.filters [data-status="idle"]').click();
        if (all('.agent').length !== 1 || !one('.agent[data-status="idle"]'))
          return 'status filter left a stale walker';
        one('.filters [data-status="all"]').click();
        if (new Set(all('.agent').map(b => b.dataset.id)).size !== 3 || all('.agent').length !== 3)
          return 'resetting filters duplicated or lost agents';

        const input = one('#search');
        key(document, 'k', true);
        if (document.activeElement !== input) return 'keyboard search focus';
        input.value = 'form validation';
        input.dispatchEvent(new Event('input', { bubbles: true }));
        key(input, 'ArrowDown');
        if (!one('.result[aria-selected="true"]') || all('.agent').length !== 1)
          return 'keyboard task search selection';
        key(input, 'Enter');
        if (!drawer.open || one('#drawer .identity h2')?.textContent !== 'Ada')
          return 'search did not inspect the matching agent';
        drawer.close();
        await wait(100);
        if (pressed(motion) === reduced) motion.click();
        input.blur();
        if (all('.agent').length !== 3 || live.dataset.mode !== 'Live') return 'office not restored';
        return reduced && motion.disabled ? 'reduced' : 'pass';
        """#
        let result = try await office.view.callAsyncJavaScript(suite, contentWorld: .page)
        let message = result as? String ?? "Missing motion test result"
        guard message == "pass" || message == "reduced" else {
            throw OfficeSmoke.Failure(message: message)
        }
        print("Verified", message == "pass" ? "walking, labels, inspection and pause" : "reduced motion",
              "with zoom, status filtering and keyboard search.")
    }
}

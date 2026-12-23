"""Generate temporary local Codex data for menu bar UI tests.

    home=$(mktemp -d)
    python3 -B Tests/menu_fixture.py "$home" small

Launch the test binary with CODEX_HOME set to that directory. Repeat the command
with busy, empty, offline or small to switch states while the app stays open.
Only use an empty temporary directory dedicated to these fixtures.
"""

import argparse
from contextlib import closing
import hashlib
import json
import os
from pathlib import Path
import sqlite3
import tempfile
import time

from test_feed import HISTORY, STATE, uid


MARKER = ".agenthq-menu-fixture"
STATE_FILE = "state_5.sqlite"
HISTORY_FILE = "thread_history_1.sqlite"


def manifest(folder):
    # A fixture directory may be reused only while its indexes are unchanged.
    hashes = [hashlib.sha256((folder / f).read_bytes()).hexdigest() for f in (STATE_FILE, HISTORY_FILE)]
    return "AgentHQ synthetic menu data v1\n" + "\n".join(hashes) + "\n"


def check_destination(path):
    home = path.resolve()
    if path.is_symlink() or not any(root in home.parents for root in
                                    (Path("/tmp").resolve(), Path(tempfile.gettempdir()).resolve())):
        raise SystemExit("Choose a dedicated directory inside the system temporary folder.")
    home.mkdir(mode=0o700, parents=True, exist_ok=True)
    if home.stat().st_uid != os.getuid():
        raise SystemExit("The test folder must belong to this user.")
    files = list(home.iterdir())
    if not files:
        return home
    if ({f.name for f in files} != {MARKER, STATE_FILE, HISTORY_FILE}
            or any(f.is_symlink() or not f.is_file() for f in files)
            or (home / MARKER).read_text() != manifest(home)):
        raise SystemExit("Choose an empty directory or an unchanged AgentHQ menu fixture.")
    return home


def populate(state, history, mode, home):
    if mode == "offline":
        for db in (state, history):
            db.execute("CREATE TABLE unavailable (id INTEGER)")
        return

    state.executescript(STATE)
    history.executescript(HISTORY)
    state.execute("INSERT INTO projects VALUES ('studio', 'Fieldwork Studio')")
    now = int(time.time())

    def agent(n, title, *, parent=None, name=None, note=None, age=2, duration=78,
              status="inProgress", action="fileChange"):
        tid, turn = uid(n), uid(2000 + n)
        updated = now - age
        end = None if status == "inProgress" else updated
        if parent:
            state.execute("INSERT INTO thread_spawn_edges VALUES (?, ?, 'open')", (uid(parent), tid))
        state.execute(
            """INSERT INTO threads
               (id, updated_at, archived, thread_source, agent_nickname, agent_role, name, project_id)
               VALUES (?, ?, 0, ?, ?, ?, ?, 'studio')""",
            (tid, updated, "subagent" if parent else "user", name,
             title if parent else None, None if parent else title),
        )
        history.execute("INSERT INTO thread_turns VALUES (?, ?, 1, ?, ?, ?, ?)",
                        (tid, turn, status, updated - duration, end, duration * 1000 if end else None))
        events = [{"type": action, "status": "completed"}]
        if note:
            events.append({"type": "agentMessage", "phase": "commentary", "text": note})
        for i, payload in enumerate(events, 2):
            stamp = (updated - len(events) + i - 1) * 1000
            history.execute("INSERT INTO thread_items VALUES (?, ?, ?, ?, ?, ?, ?)",
                            (tid, turn, i, stamp, stamp, payload["type"], json.dumps(payload)))

    agent(100, "Archive last month’s reports", age=54, status="completed")
    if mode == "empty":
        return

    agent(1, "Polish the onboarding flow", duration=652,
          note="I’m checking keyboard navigation through the welcome screens.")
    agent(2, "Form validation", parent=1, name="Ada", duration=95, action="commandExecution")
    if mode == "floors":
        state.execute("CREATE TABLE project_roots(project_id TEXT, position INTEGER, path TEXT)")
        state.execute("INSERT INTO projects VALUES ('archive', 'Archive')")
        state.executemany("INSERT INTO project_roots VALUES (?, ?, ?)", [
            ("studio", 0, str(home)), ("studio", 1, str(home.parent)),
            ("archive", 0, str(home)),
        ])
        agent(200, "Prior session", age=3600, status="completed")
        state.execute("UPDATE threads SET project_id=NULL WHERE id=?", (uid(100),))
        return
    if mode == "small":
        return

    agent(3, "Accessibility review", parent=1, name="Lin", action="imageView")
    agent(4, "Welcome email copy", parent=1, name="Kai", action="plan")
    agent(5, "Investigate slow search results", duration=3783,
          note="I’ve narrowed the delay to the catalogue query and am timing the new index.")
    agent(6, "Query performance", parent=5, name="Cleo", action="commandExecution")
    agent(7, "Search suggestions", parent=5, name="Noor", action="webSearch")
    agent(8, "Build an interactive guide to neighborhood parks and walking trails",
          duration=43, note="I’m comparing two map layouts at narrow screen sizes.")
    agent(9, "Trail map illustrations", parent=8, name="Mika", action="imageGeneration")
    agent(10, "Mobile navigation", parent=8, name="Emil")
    agent(11, "Prepare a weekly metrics brief", duration=15, action="mcpToolCall")
    agent(12, "Update the design library", duration=129, action="imageView")
    agent(101, "Check the latest release build", age=79, status="failed")
    agent(102, "Refresh the component gallery", age=350, duration=549)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    parser.add_argument("mode", choices=("busy", "empty", "small", "offline", "floors"))
    args = parser.parse_args()
    home = check_destination(args.directory)
    # Replace completed files so a running viewer never sees a half-built table.
    with tempfile.TemporaryDirectory(dir=home.parent) as scratch:
        stage = Path(scratch)
        with closing(sqlite3.connect(stage / STATE_FILE)) as state, \
                closing(sqlite3.connect(stage / HISTORY_FILE)) as history, state, history:
            populate(state, history, args.mode, home)
        (stage / MARKER).write_text(manifest(stage))
        for filename in (STATE_FILE, HISTORY_FILE, MARKER):
            (stage / filename).replace(home / filename)
    print(f"AgentHQ menu fixture ready ({args.mode})")


if __name__ == "__main__":
    main()

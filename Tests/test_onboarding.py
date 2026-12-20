"""Run python3 -B Tests/test_onboarding.py from the Mac source directory.

Exercise the production reader and monitor against two isolated, synthetic homes.
"""

from contextlib import closing
import os
from pathlib import Path
import sqlite3
import subprocess
import tempfile
import time

from test_feed import HISTORY, STATE, uid


ROOT = Path(__file__).resolve().parents[1]


def fixture(folder, profile=None):
    folder.mkdir()
    with closing(sqlite3.connect(folder / "state_5.sqlite")) as state, \
            closing(sqlite3.connect(folder / "thread_history_1.sqlite")) as history:
        state.executescript(STATE)
        history.executescript(HISTORY)
        if profile:
            now = int(time.time())
            thread = uid(1 if profile == "Alpha" else 2)
            with state, history:
                state.execute("""
                    INSERT INTO threads (id, updated_at, archived, thread_source, name)
                    VALUES (?, ?, 0, 'user', ?)
                """, (thread, now, profile))
                history.execute("INSERT INTO thread_turns VALUES (?, ?, 1, 'inProgress', ?, NULL, NULL)",
                                (thread, uid(3), now - 5))


def main():
    with tempfile.TemporaryDirectory(prefix="AgentHQ onboarding ") as tmp:
        root = Path(tmp).resolve()
        binary = root / "probe"
        subprocess.run([
            "xcrun", "swiftc", "-swift-version", "5", "-parse-as-library",
            "-module-cache-path", os.getenv("SWIFT_MODULECACHE_PATH", root / "modules"),
            ROOT / "Source/ActivityMonitor.swift", ROOT / "Source/CodexFeed.swift",
            ROOT / "Tests/OnboardingSmoke.swift", "-lsqlite3", "-o", binary,
        ], check=True)
        home = root / "User"
        home.mkdir()
        fixture(root / "empty")
        fixture(root / "alpha", "Alpha")
        fixture(root / "bravo", "Bravo")
        env = dict(os.environ, HOME=str(home), CFFIXED_USER_HOME=str(home))
        env.pop("CODEX_HOME", None)
        for mode in ["fresh", "override", "reopen"]:
            profile = env.copy()
            if mode == "override":
                profile["CODEX_HOME"] = str(root / "bravo")
            subprocess.run([binary, root, mode], env=profile, check=True, timeout=40)


if __name__ == "__main__":
    main()

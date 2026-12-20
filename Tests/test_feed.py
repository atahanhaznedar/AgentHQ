"""Run python3 -B Tests/test_feed.py from the Mac source directory.

Build a temporary Swift client and exercise it against synthetic SQLite files.
Python is used only for the test fixtures and assertions.
"""

import json
import os
from pathlib import Path
import sqlite3
import subprocess
import tempfile
import unittest
from uuid import UUID


NOW = 1_798_000_000
PRIVATE = "PRIVATE_PAYLOAD_8293"
RAW_PATH = "/Users/synthetic/private-repository"
SOURCE = Path(__file__).resolve().parents[1] / "Source" / "CodexFeed.swift"

CLIENT = """
import Foundation

guard CommandLine.arguments.count == 3, let now = Int(CommandLine.arguments[2]) else {
    exit(2)
}
do {
    let home = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
    let result = try CodexFeed(home: home).snapshot(now: now)
    FileHandle.standardOutput.write(try JSONSerialization.data(withJSONObject: result))
} catch {
    exit(1)
}
"""

STATE = """
CREATE TABLE threads (
    id TEXT PRIMARY KEY, updated_at INTEGER, archived INTEGER, thread_source TEXT,
    agent_nickname TEXT, agent_path TEXT, agent_role TEXT, name TEXT, project_id TEXT,
    title TEXT, first_user_message TEXT, preview TEXT, cwd TEXT, rollout_path TEXT
);
CREATE TABLE projects (id TEXT PRIMARY KEY, name TEXT);
CREATE TABLE thread_spawn_edges (parent_thread_id TEXT, child_thread_id TEXT PRIMARY KEY, status TEXT);
"""

HISTORY = """
CREATE TABLE thread_turns (
    thread_id TEXT, turn_id TEXT, rollout_ordinal INTEGER, status TEXT,
    started_at INTEGER, completed_at INTEGER, duration_ms INTEGER,
    PRIMARY KEY (thread_id, turn_id)
);
CREATE TABLE thread_items (
    thread_id TEXT, turn_id TEXT, rollout_ordinal INTEGER, created_at_ms INTEGER,
    completed_at_ms INTEGER, item_type TEXT, item_json TEXT
);
"""


def uid(n):
    return str(UUID(int=0x01900000000070008000000000000000 + (n << 80) + n))


class FeedTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        temp = tempfile.TemporaryDirectory()
        cls.addClassCleanup(temp.cleanup)
        build = Path(temp.name)
        main = build / "main.swift"
        main.write_text(CLIENT)
        cls.client = build / "feed-probe"
        cache = os.getenv("SWIFT_MODULECACHE_PATH", build / "modules")
        subprocess.run(["xcrun", "swiftc", "-swift-version", "5", "-module-cache-path",
                        cache, SOURCE, main, "-lsqlite3", "-o", cls.client],
                       check=True)

    def setUp(self):
        temp = tempfile.TemporaryDirectory(prefix="Office fixtures ")
        self.addCleanup(temp.cleanup)
        self.home = Path(temp.name)
        self.state = self.database("state_5.sqlite", STATE)
        self.history = self.database("thread_history_1.sqlite", HISTORY)

    def database(self, name, schema):
        db = sqlite3.connect(str(self.home / name), isolation_level=None)
        self.addCleanup(db.close)
        db.executescript(schema)
        return db

    def thread(self, n, *, parent=None, archived=False, age=2, source="user"):
        tid = uid(n)
        if parent:
            self.state.execute("INSERT INTO thread_spawn_edges VALUES (?, ?, 'open')", (parent, tid))
        self.state.execute(
            "INSERT INTO threads VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
            (tid, NOW - age, int(archived), "subagent" if parent else source,
             f"Worker{n}" if parent else None, f"/root/test_worker_{n}" if parent else None,
             None, None if parent else f"Test thread {n}", "workspace",
             PRIVATE, PRIVATE, PRIVATE, RAW_PATH, RAW_PATH + "/session.jsonl"),
        )
        return tid

    def turn(self, tid, status="inProgress", *, ordinal=10, age=2, items=()):
        stamp = NOW - age
        end = None if status == "inProgress" else stamp
        turn_id = uid(2000 + ordinal)
        self.history.execute(
            "INSERT INTO thread_turns VALUES (?, ?, ?, ?, ?, ?, ?)",
            (tid, turn_id, ordinal, status, stamp - 90, end, 90000 if end else None),
        )
        for i, payload in enumerate(items, start=1):
            t = (stamp - len(items) + i) * 1000
            self.history.execute(
                "INSERT INTO thread_items VALUES (?, ?, ?, ?, ?, ?, ?)",
                (tid, turn_id, ordinal+i, t, t, payload["type"], json.dumps(payload)),
            )

    def query(self, now=NOW):
        return subprocess.run(
            [self.client, self.home, str(now)], capture_output=True, timeout=10,
            env={**os.environ, "HOME": str(self.home), "CODEX_HOME": str(self.home)},
        )

    def snapshot(self, now=NOW):
        result = self.query(now)
        result.check_returncode()
        data = json.loads(result.stdout)
        self.assertEqual(data["now"], now * 1000)
        self.assertEqual(len(data["agents"]), len({a["id"] for a in data["agents"]}))
        self.assertNotIn(PRIVATE, json.dumps(data))
        self.assertNotIn(RAW_PATH, json.dumps(data))
        return data

    def test_empty_office(self):
        self.assertEqual(self.snapshot(), {"agents": [], "events": [], "projects": [], "now": NOW*1000})

    def test_latest_ordinal_wins_over_unclosed_turn(self):
        root = self.thread(1)
        self.turn(root, "completed", ordinal=90)
        self.turn(root, ordinal=10, age=80)
        agent, = self.snapshot()["agents"]
        self.assertEqual((agent["id"], agent["status"], agent["elapsed"]), (root, "idle", 90))

    def test_team_larger_than_one_floor_keeps_all_names_and_associations(self):
        self.state.execute("INSERT INTO projects VALUES ('workspace', 'Office')")
        root = self.thread(1)
        children = [self.thread(n, parent=root) for n in range(2, 15)]
        for tid in [root, *children]:
            self.turn(tid)
        result = self.snapshot()
        agents = {a["id"]: a for a in result["agents"]}
        self.assertEqual(set(agents), {root, *children})
        self.assertTrue(agents[root]["lead"])
        self.assertFalse(agents[children[0]]["lead"])
        self.assertEqual(agents[children[0]]["name"], "Worker2")
        self.assertEqual(agents[children[0]]["role"], "Test worker 2")
        self.assertEqual({a["project"] for a in agents.values()}, {root})
        self.assertTrue(all(a["status"] == "collaborating" for a in agents.values()))
        project, = result["projects"]
        self.assertEqual((project["id"], project["active"], project["workspace"]), (root, 14, "Office"))

    def test_archived_internal_orphaned_and_cyclic_threads_are_excluded(self):
        live = self.thread(1)
        archived = self.thread(2, archived=True)
        for tid in [live, archived, self.thread(3, source="guardian_review"),
                    self.thread(4, parent=archived), self.thread(5, parent=uid(99)),
                    self.thread(6, parent=uid(7)), self.thread(7, parent=uid(6))]:
            self.turn(tid)
        agent, = self.snapshot()["agents"]
        self.assertEqual((agent["id"], agent["status"]), (live, "working"))

    def test_quiet_and_recent_boundaries(self):
        for age in [300, 301, 900, 901]:
            self.turn(self.thread(age, age=age), age=age)
        agents = self.snapshot()["agents"]
        self.assertEqual({a["id"]: a["status"] for a in agents},
                         {uid(300): "working", uid(301): "stale", uid(900): "stale"})

    def test_current_turn_activity_can_be_newer_than_thread_index(self):
        for n, thread_age, event_age in [(1, 400, 1), (2, 900, 300), (3, 400, 301), (4, 901, 1)]:
            tid = self.thread(n, age=thread_age)
            self.turn(tid, age=thread_age, items=[{"type": "fileChange", "status": "completed"}])
            self.history.execute("UPDATE thread_items SET completed_at_ms=? WHERE thread_id=?",
                                 ((NOW - event_age) * 1000, tid))
        data = self.snapshot()
        self.assertEqual({a["id"]: (a["status"], a["last"]) for a in data["agents"]}, {
            uid(1): ("working", (NOW-1)*1000), uid(2): ("working", (NOW-300)*1000),
            uid(3): ("stale", (NOW-301)*1000),
        })
        self.assertEqual(sum(p["active"] for p in data["projects"]), 2)

    def test_active_nested_worker_preserves_expired_parent_context(self):
        root = self.thread(1, age=1200)
        middle = self.thread(2, parent=root, age=1000)
        self.turn(root, "completed", age=1200)
        self.turn(middle, "completed", age=1000)
        self.turn(self.thread(3, parent=middle))
        data = self.snapshot()
        agent, = data["agents"]
        project, = data["projects"]
        self.assertEqual((agent["id"], agent["project"], project["name"]), (uid(3), root, "Test thread 1"))

    def test_new_completion_is_visible_on_next_snapshot(self):
        self.turn(self.thread(1))
        self.assertEqual(self.snapshot()["agents"][0]["status"], "working")
        self.history.execute(
            "UPDATE thread_turns SET status='completed', completed_at=?, duration_ms=92000", (NOW,)
        )
        agent, = self.snapshot()["agents"]
        self.assertEqual((agent["status"], agent["elapsed"]), ("idle", 92))

    def test_failed_millisecond_turn(self):
        self.turn(self.thread(1), "failed")
        self.history.execute("UPDATE thread_turns SET started_at=started_at*1000, completed_at=completed_at*1000")
        agent, = self.snapshot()["agents"]
        self.assertEqual((agent["status"], agent["turn"], agent["last"]), ("blocked", "Failed", (NOW-2)*1000))

    def test_closed_turn_without_end_does_not_keep_counting(self):
        self.turn(self.thread(1, age=5), "completed", age=5)
        self.turn(self.thread(2, age=5), "failed", age=5)
        self.history.execute("UPDATE thread_turns SET completed_at=NULL")
        self.history.execute("UPDATE thread_turns SET duration_ms=85000 WHERE status='completed'")
        self.history.execute("UPDATE thread_turns SET duration_ms=NULL WHERE status='failed'")
        for instant in [NOW, NOW + 40]:
            agents = self.snapshot(instant)["agents"]
            self.assertEqual({a["id"]: a["elapsed"] for a in agents}, {uid(1): 85, uid(2): 90})

    def test_malformed_items_do_not_drop_agents_or_valid_commentary(self):
        lead = self.thread(1)
        self.turn(lead, items=[{"type": "agentMessage", "phase": "commentary", "text": "Ready."}])
        self.turn(self.thread(2), items=[{"type": "webSearch"}])
        for i, kind in enumerate(["agentMessage", "commandExecution", "subAgentActivity",
                                  "fileChange", "mcpToolCall"], 12):
            self.history.execute("INSERT INTO thread_items VALUES (?, ?, ?, ?, NULL, ?, ?)",
                                 (lead, uid(2010), i, NOW * 1000, kind, "{" + PRIVATE))
        agents = {a["id"]: a for a in self.snapshot()["agents"]}
        self.assertEqual(agents[lead]["note"], "Ready.")
        self.assertEqual([e["message"] for e in agents[lead]["log"]], ["posted an update", "started a turn"])
        self.assertEqual(agents[uid(2)]["log"][0]["message"], "searched the web")

    def test_public_update_survives_long_log_private_messages_excluded(self):
        root = self.thread(1)
        self.turn(root, items=[
            {"type": "agentMessage", "phase": "commentary", "text": "Preparing **fixtures**."},
            {"type": "agentMessage", "phase": "final_answer", "text": PRIVATE},
            *[{"type": "fileChange", "status": "completed"} for _ in range(25)],
        ])
        self.turn(self.thread(2, parent=root), items=[
            {"type": "agentMessage", "phase": "commentary", "text": PRIVATE},
        ])
        lead, worker = self.snapshot()["agents"]
        self.assertEqual(lead["note"], "Preparing fixtures.")
        self.assertEqual(len(lead["log"]), 10)
        self.assertEqual(worker["note"], "")

    def test_sensitive_commentary_and_missing_display_name(self):
        self.turn(self.thread(1), items=[
            {"type": "agentMessage", "phase": "commentary", "text": "Access token " + PRIVATE},
        ])
        self.state.execute("UPDATE threads SET name=NULL")
        agent, = self.snapshot()["agents"]
        self.assertEqual(agent["note"], "")
        self.assertTrue(agent["task"].startswith("Codex thread "))

    def test_only_link_labels_and_visible_text_survive_redaction(self):
        self.turn(self.thread(1), items=[
            {"type": "agentMessage", "phase": "commentary",
             "text": f"Checking [Résumé](https://example.test/{PRIVATE}) in {RAW_PATH}."},
        ])
        agent, = self.snapshot()["agents"]
        self.assertIn("Checking Résumé", agent["note"])
        self.assertNotIn("example.test", agent["note"])

    def test_metadata_only_and_source_files_remain_unchanged(self):
        self.turn(self.thread(1), items=[
            {"type": "userMessage", "content": [{"type": "text", "text": PRIVATE}]},
            {"type": "reasoning", "summary": [PRIVATE], "content": [PRIVATE]},
            {"type": "commandExecution", "command": PRIVATE, "cwd": RAW_PATH,
             "status": "completed", "aggregatedOutput": PRIVATE, "commandActions": [{"type": "read"}]},
            {"type": "mcpToolCall", "status": "completed", "arguments": {"query": PRIVATE}},
            {"type": "imageView", "path": RAW_PATH + "/mockup.png"},
        ])
        self.state.close()
        self.history.close()
        for db in self.home.glob("*.sqlite"):
            db.chmod(0o444)
        before = {db.name: db.read_bytes() for db in self.home.iterdir()}
        agent, = self.snapshot()["agents"]
        self.assertIn("read a file", [item["message"] for item in agent["log"]])
        self.assertEqual(before, {db.name: db.read_bytes() for db in self.home.iterdir()})

    def test_missing_and_linked_index_fail_closed(self):
        self.state.close()
        path = self.home / "state_5.sqlite"
        moved = path.rename(self.home / "other.sqlite")
        self.assertEqual(self.query().returncode, 1)
        self.assertFalse(path.exists())
        path.symlink_to(moved)
        self.assertEqual(self.query().returncode, 1)


if __name__ == "__main__":
    unittest.main(verbosity=2)

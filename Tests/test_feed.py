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

let args = CommandLine.arguments
guard args.count >= 4, let now = Int(args[2]) else { exit(2) }
do {
    let feed = CodexFeed(home: URL(fileURLWithPath: args[1], isDirectory: true))
    let bindings = try JSONDecoder().decode([String: String].self, from: Data(args[3].utf8))
    let result: Any
    if args.count == 6 {
        var visits = CodexFeed.PendingVisits()
        _ = try feed.snapshot(now: now, visits: &visits)
        let file = try FileHandle(forWritingTo: URL(fileURLWithPath: args[4]))
        _ = try file.seekToEnd()
        try file.write(contentsOf: Data(repeating: 32, count: 1_048_576) + Data([10]))
        let waiting = try feed.snapshot(now: now + 1800, visits: &visits)
        try file.write(contentsOf: Data(args[5].utf8))
        try file.close()
        let answered = try feed.snapshot(now: now + 1802, visits: &visits)
        let returning = try feed.snapshot(now: now + 1810, visits: &visits)
        let menu = try feed.snapshot(now: now + 1812, includeRequests: false, visits: &visits)
        result = [waiting, answered, returning, menu]
    } else if args.count == 5 {
        result = try feed.floorRoster(id: args[4], bindings: bindings)
    } else if args.count == 7, let index = Int(args[5]) {
        let floors = try feed.snapshot(now: now)["floors"] as? [[String: Any]]
        let revision = floors?.first { $0["id"] as? String == args[4] }?["revision"] as? String ?? ""
        let url = try feed.floorRoot(id: args[4], index: index, revision: revision)
        let stale = try feed.floorRoot(id: args[4], index: index, revision: "stale")
        result = ["match": (url?.path ?? "") == args[6] && stale == nil]
    } else {
        result = try feed.snapshot(now: now, bindings: bindings)
    }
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

    def query(self, now=NOW, *args, bindings=None):
        return subprocess.run(
            [self.client, self.home, str(now), json.dumps(bindings or {}), *args], capture_output=True, timeout=10,
            env={**os.environ, "HOME": str(self.home), "CODEX_HOME": str(self.home)},
        )

    def snapshot(self, now=NOW, bindings=None):
        result = self.query(now, bindings=bindings)
        result.check_returncode()
        data = json.loads(result.stdout)
        self.assertEqual(data["now"], now * 1000)
        self.assertEqual(len(data["agents"]), len({a["id"] for a in data["agents"]}))
        self.assertNotIn(PRIVATE, json.dumps(data))
        self.assertNotIn(RAW_PATH, json.dumps(data))
        self.assertNotIn(str(self.home), json.dumps(data))
        return data

    def test_questions_are_turn_scoped_and_clear_on_reply(self):
        lead = self.thread(1)
        self.turn(lead)
        folder = self.home / "sessions"
        folder.mkdir()
        path = folder / ("rollout-local-" + lead + ".jsonl")
        self.state.execute("UPDATE threads SET rollout_path=? WHERE id=?", (str(path), lead))
        def append(item, turn=uid(2010)):
            with path.open("a") as out:
                print(json.dumps({"type":"event_msg", "payload":{
                    "type":"item_completed", "turn_id":turn, "item":item}}), file=out)
        def ask(title, key):
            return {"type":"AgentMessage", "id":key, "questions":[{"title":title,"options":[PRIVATE]}]}
        def answer(key):
            body = [{"questionItemId":json.dumps(["request_user_input_async",key,0]),"answer":PRIVATE}]
            return {"type":"UserMessage","content":[{"type":"text","text":
                "<send_user_message_question_reply>\n" + json.dumps(body) + "\n</send_user_message_question_reply>"}]}
        append(ask(PRIVATE, "call_old"), uid(2009))
        append({"type":"CommandExecution", "questions":[{"title":PRIVATE}]})
        self.assertNotIn("attention", self.snapshot()["agents"][0])
        append(ask("Which version?", "call_one"))
        append(answer("call_other"))
        request = self.snapshot()["agents"][0]["attention"]
        self.assertEqual(request, {"kind":"question","key":"call_one","text":"Which version?"})
        reply = json.dumps({"type":"event_msg", "payload":{"type":"item_completed",
                           "turn_id":uid(2010), "item":answer("call_one")}}) + "\n"
        result = self.query(NOW, str(path), reply)
        result.check_returncode()
        waiting, answered, returning, menu = json.loads(result.stdout)
        self.assertEqual(waiting["agents"][0]["attention"], request)
        self.assertEqual(waiting["agents"][0]["status"], "stale")
        self.assertNotIn("attention", answered["agents"][0])
        self.assertNotIn("attention", returning["agents"][0])
        self.assertFalse(menu["agents"])
        self.assertNotIn(PRIVATE, result.stdout.decode())
        append(ask("Which version?", "call_one"))
        append(answer("call_one"))
        self.assertNotIn("attention", self.snapshot()["agents"][0])
        append(ask("Password " + PRIVATE, "call_two"))
        self.assertEqual(self.snapshot()["agents"][0]["attention"]["kind"], "question")
        outside = self.home / path.name
        path.rename(outside)
        path.symlink_to(outside)
        self.assertNotIn("attention", self.snapshot()["agents"][0])

    def test_final_question_and_failure_cues_only(self):
        for n, text in [(1, PRIVATE + "?"), (2, "Finished.")]:
            self.turn(self.thread(n), "completed", items=[
                {"type":"agentMessage","phase":"final_answer","text":text}])
        self.turn(self.thread(3), "failed")
        self.turn(self.thread(4), items=[{"type":"commandExecution","status":"failed"}])
        self.turn(self.thread(5), "interrupted")
        cues = {a["id"]:a["attention"]["kind"] for a in self.snapshot()["agents"] if "attention" in a}
        self.assertEqual(cues, {uid(1): "followup", uid(3): "failed"})

    def catalog(self, projects, roots=()):
        self.state.executescript("""
            ALTER TABLE projects ADD COLUMN position INTEGER;
            CREATE TABLE project_roots (project_id TEXT, position INTEGER, path TEXT,
                                        PRIMARY KEY(project_id, position));
        """)
        self.state.executemany("INSERT INTO projects VALUES (?, ?, ?)", projects)
        self.state.executemany("INSERT INTO project_roots VALUES (?, ?, ?)", roots)

    def settings(self, assignments, unassigned, mappings):
        db = self.database(".codex-global-state.sqlite", """
            CREATE TABLE settings (scope TEXT, key TEXT, value TEXT, PRIMARY KEY(scope, key));
        """)
        db.executemany("INSERT INTO settings VALUES ('global', ?, ?)", [
            ("thread-project-assignments", json.dumps({
                key: {"projectKind": "local", "projectId": value} for key, value in assignments.items()
            })),
            ("projectless-thread-ids", json.dumps(unassigned)),
            ("app-server-project-id-by-legacy-project-id-by-host", json.dumps(mappings)),
            ("unrelated", PRIVATE),
        ])
        return db

    def roster(self, floor, bindings=None):
        result = self.query(NOW, floor, bindings=bindings)
        result.check_returncode()
        self.assertNotIn(PRIVATE.encode(), result.stdout)
        self.assertNotIn(RAW_PATH.encode(), result.stdout)
        return json.loads(result.stdout)

    def test_empty_office(self):
        self.assertEqual(self.snapshot(), {"agents": [], "events": [], "projects": [], "floors": [], "now": NOW*1000})

    def test_project_catalog_without_turns_and_fresh_root_validation(self):
        first = self.home / "Main Folder"
        first.mkdir()
        second = self.home / ".codex" / uid(91)
        second.mkdir(parents=True)
        other = self.home / "Second"
        other.mkdir()
        self.catalog([("idle", "Quiet", 1), ("app", "App", 0), ("bad/id", PRIVATE, 2)], [
            ("app", 1, str(second)), ("app", 0, str(first)), ("app", 2, "relative"),
            ("app", 3, str(self.home / "state_5.sqlite")), ("app", 4, str(self.home / "missing")),
            ("app", 5, "https://example.test/" + PRIVATE), ("app", 6, str(first / "..")),
            ("bad/id", 0, str(other)),
        ])
        self.history.close()
        (self.home / "thread_history_1.sqlite").rename(self.home / "unused")
        floors = self.snapshot()["floors"]
        self.assertEqual([f["id"] for f in floors], ["app", "idle"])
        self.assertEqual(floors[1]["roots"], [])
        self.assertEqual(floors[0]["roots"][:2], [
            {"index": 0, "label": "Main Folder", "available": True},
            {"index": 1, "label": "App", "available": True},
        ])
        self.assertNotIn(uid(91), json.dumps(floors))
        self.assertTrue(all(not root["available"] for root in floors[0]["roots"][2:]))

        def verify(project_id, index, expected=""):
            result = self.query(NOW, project_id, str(index), str(expected))
            result.check_returncode()
            self.assertTrue(json.loads(result.stdout)["match"], (project_id, index))

        verify("app", 0, first)
        verify("app", 1, second)
        for i in [-1, 2, 3, 4, 5, 6, 9]:
            verify("app", i)
        for identifier in ("bad/id", "idle", "unknown", "", "app' OR 1=1 --"):
            verify(identifier, 0)
        self.state.execute("UPDATE project_roots SET path=? WHERE project_id='app' AND position=0", (str(other),))
        verify("app", 0, other)
        other.rename(self.home / "moved")
        verify("app", 0)
        self.assertFalse((self.home / "thread_history_1.sqlite").exists())

    def test_project_membership_and_nested_agents_use_the_lead_floor(self):
        self.catalog([("a", "One", 0), ("b", "Two", 1)], [("a", 0, RAW_PATH)])
        lead = self.thread(1, age=1200)
        child = self.thread(2, parent=lead)
        for tid in (child, self.thread(3, parent=child), *(self.thread(i) for i in range(4, 9))):
            self.turn(tid)
        self.state.execute("UPDATE threads SET project_id=NULL")
        self.state.execute("UPDATE threads SET project_id='b' WHERE id=?", (uid(4),))
        db = self.settings({lead: "legacy", child: "a", uid(4): "a", uid(5): "legacy",
                            uid(6): "legacy", uid(7): "ambiguous"}, [uid(5)],
                           {"local": {"legacy": "b", "ambiguous": "a"}, "remote": {"ambiguous": "b"}})
        # Another account's settings must not override this local catalog.
        db.execute("INSERT INTO settings VALUES ('other','projectless-thread-ids',?)", (json.dumps([lead]),))
        binding = {uid(4): "a", uid(6): "a", uid(8): "b"}
        data = self.snapshot(bindings=binding)
        expected = {uid(i): floor for i, floor in zip(range(2, 9), ("b", "b", "b", "", "a", "", "b"))}
        self.assertEqual({a["id"]: a["floor"] for a in data["agents"]}, expected)
        self.assertEqual({a["id"] for a in data["agents"] if a["status"] == "collaborating"}, {child, uid(3)})
        first = next(p for p in data["projects"] if p["id"] == lead)
        self.assertEqual((first["floor"], first["workspace"], first["active"]), ("b", "Two", 2))
        self.assertEqual({a["id"] for a in self.roster("b", binding)}, {lead, child, uid(3), uid(4), uid(8)})
        self.assertEqual({a["id"] for a in self.roster("", binding)}, {uid(5), uid(7)})

    def test_registered_folder_alias_and_private_project_labels(self):
        target = self.home / "Project"
        target.mkdir()
        alias = self.home / "Workspace"
        alias.symlink_to(target, target_is_directory=True)
        self.catalog([("one", f"  {RAW_PATH} {PRIVATE}", 0), ("two", f"file:///{PRIVATE}", 1)], [
            ("one", 0, str(alias)), ("two", 0, "/."),
        ])
        self.turn(self.thread(1))
        self.state.execute("UPDATE threads SET project_id=NULL, cwd=?", (str(target),))
        data = self.snapshot()
        self.assertEqual(data["agents"][0]["floor"], "one")
        self.assertEqual(data["projects"][0]["workspace"], "Project ONE")
        self.assertFalse(data["floors"][1]["roots"][0]["available"])
        self.assertTrue(json.loads(self.query(NOW, "one", "0", str(alias)).stdout)["match"])

    def test_cwd_needs_a_full_boundary_and_an_unambiguous_deepest_root(self):
        self.catalog([("base", "Base", 0), ("nested", "Nested", 1)], [
            ("base", 0, RAW_PATH), ("base", 1, RAW_PATH + "/shared"),
            ("nested", 0, RAW_PATH + "/tools"), ("nested", 1, RAW_PATH + "/shared"),
        ])
        for i, suffix in enumerate(("", "/tools/test", "/toolset", "-other", "/shared/data", "/tools")):
            tid = self.thread(i)
            self.state.execute("UPDATE threads SET project_id=NULL, cwd=? WHERE id=?", (RAW_PATH + suffix, tid))
            self.turn(tid)
        db = self.settings({}, [], {})
        db.execute("UPDATE settings SET value='{'")
        self.assertEqual({a["id"]: a["floor"] for a in self.snapshot()["agents"]}, {
            uid(0): "base", uid(1): "nested", uid(2): "base", uid(3): "", uid(4): "", uid(5): "nested",
        })

    def test_roster_includes_older_threads_without_turns_but_no_orphans(self):
        self.state.execute("INSERT INTO projects VALUES ('workspace', 'Office')")
        lead = self.thread(1, age=1200)
        child = self.thread(2, parent=lead, age=1000)
        self.thread(3, archived=True)
        self.thread(4, parent=uid(3))
        self.thread(5, source="guardian_review")
        self.thread(6, parent=uid(7))
        self.thread(7, parent=uid(6))
        self.assertEqual(self.snapshot()["agents"], [])
        self.assertEqual(self.roster("unknown"), [])
        self.assertEqual(self.roster(""), [])
        roster = self.roster("workspace")
        self.assertEqual([item["id"] for item in roster], [child, lead])
        self.assertEqual(roster[0], {"id": child, "name": "Worker2", "lead": False, "project": lead,
                                     "role": "Test worker 2", "title": "Test thread 1", "last": (NOW-1000)*1000})
        self.state.execute("UPDATE threads SET archived=1 WHERE id=?", (lead,))
        self.assertEqual(self.roster("workspace"), [])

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

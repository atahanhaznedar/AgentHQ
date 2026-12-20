import Foundation
import SQLite3

/// One short-lived, read-only view of the local Codex indexes per refresh.
/// All database errors stay local. The UI can retry without receiving SQL or paths.
struct CodexFeed {
    static func publicPreview(_ text: String) -> String { clean(text, limit: 70) }
    private let home: URL
    private static let recent = 15 * 60
    private static let quiet = 5 * 60

    init(home: URL? = nil) {
        if let home = home {
            self.home = home
        } else if let value = ProcessInfo.processInfo.environment["CODEX_HOME"], !value.isEmpty {
            self.home = URL(fileURLWithPath: (value as NSString).expandingTildeInPath)
        } else {
            self.home = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex")
        }
    }

    private struct ThreadInfo {
        let id, title, nickname, role, parent, workspace: String
        let updated: Int
        let lead: Bool

        init(_ row: Row) {
            id = row.text(0)
            title = clean(row.text(1), limit: 95)
            nickname = clean(row.text(2), limit: 30)
            let pathLabel = clean(row.text(4).components(separatedBy: "/").last ?? "", limit: 60)
            let label = pathLabel.isEmpty ? clean(row.text(3), limit: 50) : pathLabel
            let words = label.replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: "-", with: " ")
            lead = row.text(5) == "user"
            role = lead ? "Lead" : words.isEmpty ? "Subagent" : String(words.prefix(1)).uppercased() + words.dropFirst()
            updated = seconds(row.number(6))
            parent = row.text(7)
            workspace = clean(row.text(8), limit: 55)
        }

        var displayName: String {
            nickname.isEmpty ? (lead ? "Codex " : "Agent ") + id.suffix(4).uppercased() : nickname
        }

        var projectName: String {
            title.isEmpty ? "Codex thread " + id.suffix(5).uppercased() : title
        }

        func root(in index: [String: ThreadInfo]) -> ThreadInfo? {
            var current = self
            var seen = Set<String>()
            while !current.lead {
                guard seen.insert(current.id).inserted, let owner = index[current.parent] else { return nil }
                current = owner
            }
            return current
        }
    }

    private struct Turn {
        let id, raw: String
        let start, end: Int
        let duration: Int?

        init(_ row: Row) {
            id = row.text(0)
            raw = row.text(1)
            start = seconds(row.number(2))
            end = seconds(row.number(3))
            duration = row.number(4)
        }

        var label: String {
            switch raw {
            case "inProgress": return "In progress"
            case "completed": return "Completed"
            case "failed": return "Failed"
            case "interrupted": return "Interrupted"
            case "cancelled", "canceled": return "Cancelled"
            default: return "Unknown"
            }
        }

        func status(age: Int) -> String {
            switch raw {
            case "inProgress": return age <= CodexFeed.quiet ? "working" : "stale"
            case "failed": return "blocked"
            case "completed", "interrupted", "cancelled", "canceled": return "idle"
            default: return "stale"
            }
        }
    }

    private struct Event {
        let agent: String
        let time: Int
        let message: String
        var json: [String: Any] { ["agent": agent, "time": time, "message": message] }
    }

    private struct Report {
        let thread, owner: ThreadInfo
        let turn: Turn
        let status, note: String
        let last: Int
        let elapsed: Int?
        let log: [Event]

        func json(teamSize: Int) -> [String: Any] {
            let team = status == "working" && teamSize > 1
            let title = owner.projectName
            return [
                "id": thread.id, "name": thread.displayName, "role": thread.role, "lead": thread.lead,
                "project": owner.id, "summary": thread.lead ? title : thread.role,
                "task": thread.lead ? title : thread.role + " · " + title, "note": note,
                "status": team ? "collaborating" : status, "turn": turn.label,
                "started": turn.start * 1000, "last": last * 1000, "elapsed": elapsed.map { $0 as Any } ?? NSNull(),
                "log": log.map(\.json)
            ]
        }
    }

    // Codex's other title fields can contain a full prompt. Only use the display name.
    private func recentThreads(_ db: Index, now: Int) throws -> [ThreadInfo] {
        let select = """
            SELECT t.id, t.name, t.agent_nickname, t.agent_role, t.agent_path, t.thread_source,
                   t.updated_at, e.parent_thread_id, p.name
              FROM threads AS t
              LEFT JOIN thread_spawn_edges AS e ON e.child_thread_id=t.id
              LEFT JOIN projects AS p ON p.id=t.project_id
             WHERE t.archived=0 AND t.thread_source IN ('user','subagent')
            """
        var queue = try db.query(select + " AND t.updated_at >= ?", [String(now - Self.recent)], ThreadInfo.init)
            .filter { validID($0.id) }
        // A quiet parent can own an active delegate. Walk only those ancestors.
        var seen = Set(queue.map(\.id))
        var i = 0
        while i < queue.count {
            let parent = queue[i].parent
            i += 1
            if validID(parent), seen.insert(parent).inserted,
               let owner = try db.query(select + " AND t.id=?", [parent], ThreadInfo.init).first {
                queue.append(owner)
            }
        }
        return queue
    }

    func snapshot(now: Int = Int(Date().timeIntervalSince1970)) throws -> [String: Any] {
        // Foundation can shorten /private/var to /var, a symlink. Resolve
        // the parent via POSIX so SQLite can reject symlinked indexes.
        guard let directory = realpath(home.path, nil) else { throw CocoaError(.fileReadNoSuchFile) }
        let base = URL(fileURLWithPath: String(cString: directory), isDirectory: true)
        free(directory)
        let state = try Index(base.appendingPathComponent("state_5.sqlite"))
        let history = try Index(base.appendingPathComponent("thread_history_1.sqlite"))
        let threads = try recentThreads(state, now: now)
        let index = Dictionary(threads.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let latest = """
            SELECT turn_id, status, started_at, completed_at, duration_ms
              FROM thread_turns WHERE thread_id=? ORDER BY rollout_ordinal DESC LIMIT 1
            """
        var reports = [Report]()
        var active = [String: Int]()
        var updated = [String: Int]()
        for thread in threads {
            guard let owner = thread.root(in: index),
                  let turn = try history.query(latest, [thread.id], Turn.init).first else { continue }
            var last = turn.end > 0 ? turn.end : max(thread.updated, turn.start)
            guard now - last <= Self.recent else { continue }
            let (note, log) = try activity(history, thread, turn)
            // The thread index can lag the event log. Reuse this turn's bounded
            // public event list without searching older threads or previous turns.
            if turn.raw == "inProgress", let event = log.first {
                last = max(last, min(now, event.time / 1000))
            }
            let status = turn.status(age: now - max(thread.updated, last, turn.start))
            let stop = status == "working" && turn.end == 0 ? now : last
            var elapsed = turn.start > 0 ? max(0, stop - turn.start) : nil
            if let duration = turn.duration, turn.end > 0 || status == "idle" || status == "blocked" {
                elapsed = max(0, duration / 1000)
            }
            reports.append(Report(thread: thread, owner: owner, turn: turn, status: status,
                                  note: note, last: last, elapsed: elapsed, log: log))
            if status == "working" { active[owner.id, default: 0] += 1 }
            updated[owner.id] = max(last, updated[owner.id] ?? 0)
        }

        let events = reports.flatMap(\.log).sorted { $0.time > $1.time }.prefix(90).map(\.json)
        reports.sort {
            ($0.status == "working" ? 0 : 1, $0.thread.lead ? 0 : 1, -$0.turn.start, $0.thread.id)
            < ($1.status == "working" ? 0 : 1, $1.thread.lead ? 0 : 1, -$1.turn.start, $1.thread.id)
        }
        let owners = updated.keys.compactMap { index[$0] }.sorted {
            (active[$0.id] == nil ? 1 : 0, -(updated[$0.id] ?? 0), $0.id)
            < (active[$1.id] == nil ? 1 : 0, -(updated[$1.id] ?? 0), $1.id)
        }
        let projects: [[String: Any]] = owners.map {
            ["id": $0.id, "name": $0.projectName, "workspace": $0.workspace,
             "active": active[$0.id] ?? 0, "last": (updated[$0.id] ?? 0) * 1000]
        }
        let agents = reports.map { $0.json(teamSize: active[$0.owner.id] ?? 0) }
        return ["agents": agents, "projects": projects, "events": events, "now": now * 1000]
    }

    private static let messages = [
        "agentMessage": "posted an update", "webSearch": "searched the web",
        "commandExecution": "ran a command", "fileChange": "edited files",
        "imageView": "checked an image", "imageGeneration": "generated an image",
        "mcpToolCall": "used a connected tool", "dynamicToolCall": "used a tool",
        "collabAgentToolCall": "coordinated with the team", "subAgentActivity": "coordinated with the team",
        "plan": "updated the plan"
    ]

    private func activity(_ history: Index, _ thread: ThreadInfo, _ turn: Turn) throws -> (String, [Event]) {
        let ids = [thread.id, turn.id]
        var note = ""
        if thread.lead {
            // Only a lead's public progress update may contribute message text.
            let commentary = """
                SELECT substr(json_extract(item_json,'$.text'),1,500)
                  FROM thread_items WHERE thread_id=? AND turn_id=? AND item_type='agentMessage'
                   AND CASE WHEN json_valid(item_json) THEN json_extract(item_json,'$.phase') END='commentary'
                 ORDER BY rollout_ordinal DESC LIMIT 1
                """
            note = try history.query(commentary, ids) { clean($0.text(0), limit: 310) }.first ?? ""
        }

        // Project only categories in SQLite. Command lines, outputs, prompts and
        // private messages never cross into the app's memory as query results.
        let types = Self.messages.keys.filter { thread.lead || $0 != "agentMessage" }
        let placeholders = Array(repeating: "?", count: types.count).joined(separator: ",")
        let sql = """
            SELECT item_type, COALESCE(NULLIF(completed_at_ms,0),created_at_ms),
                   CASE item_type
                     WHEN 'agentMessage' THEN json_extract(item_json,'$.phase')
                     WHEN 'commandExecution' THEN json_extract(item_json,'$.commandActions[0].type')
                     WHEN 'subAgentActivity' THEN json_extract(item_json,'$.kind')
                   END,
                   CASE WHEN item_type IN ('commandExecution','fileChange','mcpToolCall')
                        THEN json_extract(item_json,'$.status') END
              FROM thread_items WHERE thread_id=? AND turn_id=? AND item_type IN (\(placeholders))
               AND json_valid(item_json)
             ORDER BY rollout_ordinal DESC LIMIT 20
            """
        var events = try history.query(sql, ids + types) { row -> Event? in
            let type = row.text(0), detail = row.text(2)
            guard var message = Self.messages[type], let when = row.number(1), when > 0 else { return nil }
            switch type {
            case "agentMessage":
                guard detail == "commentary" || detail == "final_answer" else { return nil }
                if detail == "final_answer" { message = "posted the final reply" }
            case "commandExecution":
                message = ["read": "read a file", "listFiles": "listed files", "search": "searched files"][detail] ?? message
            case "subAgentActivity":
                message = ["started": "started a subagent", "finished": "received a handoff"][detail] ?? message
            default: break
            }
            switch row.text(3) {
            case "failed": message = "had a tool error"
            case "inProgress":
                message = ["commandExecution": "started a command", "fileChange": "started an edit"][type] ?? "started a tool call"
            default: break
            }
            return Event(agent: thread.id, time: when, message: message)
        }.compactMap { $0 }
        if turn.start > 0 {
            events.append(Event(agent: thread.id, time: turn.start * 1000, message: "started a turn"))
        }
        if turn.end > 0 {
            let message = ["completed": "completed the turn", "failed": "reported a failed turn"][turn.raw] ?? "stopped the turn"
            events.insert(Event(agent: thread.id, time: turn.end * 1000, message: message), at: 0)
        }
        events.sort { $0.time > $1.time }
        return (note, Array(events.prefix(10)))
    }
}

private func seconds(_ value: Int?) -> Int {
    guard let value = value, value > 0 else { return 0 }
    return value > 100_000_000_000 ? value / 1000 : value
}

private func validID(_ value: String) -> Bool {
    value.range(of: #"\A[A-Za-z0-9_-]{1,100}\z"#, options: .regularExpression) != nil
}

private func clean(_ input: String, limit: Int) -> String {
    let sensitive = #"(?i)(?:\b(?:password|authorization|access[_ -]?token|api[_ -]?key|client[_ -]?secret|bearer)\b|sk-[a-zA-Z0-9_-]{9,}|[A-Za-z0-9+_/=-]{40,}|BEGIN .*PRIVATE KEY)"#
    guard !input.isEmpty, input.range(of: sensitive, options: .regularExpression) == nil else { return "" }
    let text = input
        .replacingOccurrences(of: #"\[([^\]]+)\]\([^)]+\)"#, with: "$1", options: .regularExpression)
        .replacingOccurrences(of: #"(?:https?://|file:|[~/]+(?:Users|home|private|var|tmp)/)\S+"#, with: "…", options: .regularExpression)
        .replacingOccurrences(of: #"(?<!\w)(?:[A-Za-z]:[\\/]|[~/]+)[^\s]*[\\/][^\s]*"#, with: "…", options: .regularExpression)
        .replacingOccurrences(of: "**", with: "")
        .replacingOccurrences(of: "`", with: "")
        .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    return String(text.prefix(limit)).trimmingCharacters(in: .whitespaces) + (text.count > limit ? "…" : "")
}

private struct Row {
    let statement: OpaquePointer
    func text(_ column: Int32) -> String {
        guard let value = sqlite3_column_text(statement, column) else { return "" }
        return String(cString: value)
    }
    func number(_ column: Int32) -> Int? {
        sqlite3_column_type(statement, column) == SQLITE_NULL ? nil : Int(sqlite3_column_int64(statement, column))
    }
}

private final class Index {
    private enum Failure: Error { case unavailable }
    private let db: OpaquePointer

    init(_ url: URL) throws {
        guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else { throw Failure.unavailable }
        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_NOFOLLOW
        guard sqlite3_open_v2(url.path, &handle, flags, nil) == SQLITE_OK, let connection = handle else {
            sqlite3_close(handle)
            throw Failure.unavailable
        }
        db = connection
        guard sqlite3_busy_timeout(db, 1500) == SQLITE_OK,
              sqlite3_exec(db, "PRAGMA query_only=ON; PRAGMA trusted_schema=OFF; BEGIN", nil, nil, nil) == SQLITE_OK
        else { throw Failure.unavailable }
    }

    deinit { sqlite3_close(db) }

    func query<T>(_ sql: String, _ params: [String], _ map: (Row) -> T) throws -> [T] {
        var pointer: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &pointer, nil) == SQLITE_OK, let statement = pointer else {
            throw Failure.unavailable
        }
        defer { sqlite3_finalize(statement) }
        for (i, param) in params.enumerated() {
            let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
            guard sqlite3_bind_text(statement, Int32(i + 1), param, -1, transient) == SQLITE_OK else {
                throw Failure.unavailable
            }
        }
        var result = [T]()
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW: result.append(map(Row(statement: statement)))
            case SQLITE_DONE: return result
            default: throw Failure.unavailable
            }
        }
    }
}

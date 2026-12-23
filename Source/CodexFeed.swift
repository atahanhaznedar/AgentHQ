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

    // A project is a persistent workspace. A lead thread and its delegates
    // share a conversation, which can move from one workspace to another.
    private struct FloorRoot {
        let index: Int
        let directory: URL?

        static func localDirectory(_ path: String) -> URL? {
            guard path.hasPrefix("/"), !path.hasPrefix("//"), path != "/",
                  !path.contains("\0"), !path.split(separator: "/").contains("..") else { return nil }
            // Preserve Codex's spelling (including /private and symlinks)
            // when launching. Resolve aliases only for membership checks.
            return URL(fileURLWithPath: path, isDirectory: true)
        }

        var availableDirectory: URL? {
            guard let directory, directory.resolvingSymlinksInPath().path != "/" else { return nil }
            let files = FileManager.default
            var folder: ObjCBool = false
            guard files.fileExists(atPath: directory.path, isDirectory: &folder), folder.boolValue,
                  files.isReadableFile(atPath: directory.path), files.isExecutableFile(atPath: directory.path)
            else { return nil }
            return directory
        }

        func json(projectName: String) -> [String: Any] {
            var label = projectName
            if let directory, !directory.pathComponents.contains(".codex"),
               !directory.lastPathComponent.hasPrefix("."), UUID(uuidString: directory.lastPathComponent) == nil {
                let basename = clean(directory.lastPathComponent, limit: 55)
                if !basename.isEmpty { label = basename }
            }
            return ["index": index, "label": label, "available": availableDirectory != nil]
        }
    }

    private struct Floor {
        let id, name: String
        let roots: [FloorRoot]
        // Per-process change marker, never persisted. A folder picker can
        // outlive a Codex edit that swaps two roots at the same positions.
        var revision: String {
            var hash = Hasher()
            hash.combine(id)
            for root in roots {
                hash.combine(root.index)
                hash.combine(root.directory?.path)
                hash.combine(root.directory?.resolvingSymlinksInPath().path)
            }
            return String(hash.finalize(), radix: 16)
        }
        var json: [String: Any] {
            ["id": id, "name": name, "revision": revision, "roots": roots.map { $0.json(projectName: name) }]
        }
    }

    // Older indexes have a projects table with just id and name.
    private func floors(_ state: Index) throws -> [Floor] {
        let columns = try state.query("PRAGMA table_info(projects)", []) { $0.text(1) }
        guard !columns.isEmpty else { return [] }
        let order = columns.contains("position") ? "position, id" : "name COLLATE NOCASE, id"
        let names = try state.query("SELECT id, name FROM projects WHERE instr(id, char(0))=0 ORDER BY \(order)", []) {
            ($0.text(0), $0.text(1))
        }
        let roots = (try? state.query("""
            SELECT project_id, position, path FROM project_roots
             WHERE typeof(position)='integer' AND position >= 0
               AND instr(project_id, char(0))=0 AND instr(path, char(0))=0
             ORDER BY project_id, position
            """, []) {
            ($0.text(0), FloorRoot(index: $0.number(1) ?? 0, directory: FloorRoot.localDirectory($0.text(2))))
        }) ?? []
        let grouped = Dictionary(grouping: roots, by: { $0.0 })
        return names.compactMap { id, raw in
            guard validID(id) else { return nil }
            // Detect path-shaped project titles before cleaning. A path with
            // spaces could otherwise retain the portion after the first space.
            let title = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            let name = clean(title, limit: 70)
            let hidden = name.isEmpty || title.hasPrefix("/") || title.hasPrefix("~/") || title.contains("://")
            return Floor(id: id, name: hidden ? "Project " + id.suffix(5).uppercased() : name,
                         roots: grouped[id]?.map { $0.1 } ?? [])
        }
    }

    // The page can identify a root only by its project and position. Resolve
    // both against a new transaction at launch, even if a snapshot is cached.
    func floorRoot(id: String, index: Int, revision: String) throws -> URL? {
        guard validID(id), index >= 0 else { return nil }
        let state = try Index(baseDirectory().appendingPathComponent("state_5.sqlite"))
        guard let floor = try floors(state).first(where: { $0.id == id }), floor.revision == revision else { return nil }
        return floor.roots.first { $0.index == index }?.availableDirectory
    }

    private struct Membership {
        private let assignments: [String: String]
        private let projectless: Set<String>
        private let known: Set<String>
        private let folders: [(id: String, path: String)]

        init(directory: URL, floors: [Floor]) {
            let known = Set(floors.map(\.id))
            self.known = known
            folders = floors.flatMap { floor in
                floor.roots.compactMap { root in
                    guard let path = root.directory?.resolvingSymlinksInPath().path, path != "/" else { return nil }
                    return (floor.id, path)
                }
            }
            // Some desktop versions keep membership in three local settings
            // while threads.project_id is NULL. Do not read unrelated settings.
            let sql = """
                SELECT key, value FROM settings WHERE scope='global' AND key IN
                    ('thread-project-assignments','projectless-thread-ids',
                     'app-server-project-id-by-legacy-project-id-by-host')
                """
            let settings = try? Index(directory.appendingPathComponent(".codex-global-state.sqlite"))
            let rows = try? settings?.query(sql, []) { ($0.text(0), $0.text(1)) }
            var data = [String: Any]()
            for (key, value) in rows ?? [] {
                data[key] = try? JSONSerialization.jsonObject(with: Data(value.utf8))
            }
            projectless = Set(data["projectless-thread-ids"] as? [String] ?? [])
            let hosts = data["app-server-project-id-by-legacy-project-id-by-host"] as? [String: Any] ?? [:]
            var aliases = [String: Set<String>]()
            for case let map as [String: String] in hosts.values {
                for (legacy, id) in map where known.contains(id) { aliases[legacy, default: []].insert(id) }
            }
            let entries = data["thread-project-assignments"] as? [String: Any] ?? [:]
            assignments = entries.mapValues { entry in
                guard let record = entry as? [String: Any], record["projectKind"] as? String == "local",
                      let id = record["projectId"] as? String else { return "" }
                if known.contains(id) { return id }
                guard let matches = aliases[id], matches.count == 1 else { return "" }
                return matches.first ?? ""
            }
        }

        func floor(for owner: ThreadInfo, binding: String?) -> String {
            if known.contains(owner.projectID) { return owner.projectID }
            if let binding, known.contains(binding) { return binding }
            if projectless.contains(owner.id) { return "" }
            if let assigned = assignments[owner.id] { return assigned }
            // Only infer membership when Codex has made no explicit choice.
            // Prefer a nested project, but never guess between shared roots.
            guard let path = FloorRoot.localDirectory(owner.cwd)?.resolvingSymlinksInPath().path else { return "" }
            let matches = folders.filter { path == $0.path || path.hasPrefix($0.path + "/") }
            guard let longest = matches.map({ $0.path.count }).max() else { return "" }
            let ids = Set(matches.filter { $0.path.count == longest }.map(\.id))
            return ids.count == 1 ? ids.first ?? "" : ""
        }
    }

    private struct ThreadInfo {
        let id, title, nickname, role, parent, projectID, cwd: String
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
            projectID = row.text(8)
            cwd = row.text(9)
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
        let attention: [String: String]?

        func json(teamSize: Int, floor: String) -> [String: Any] {
            let team = status == "working" && teamSize > 1
            let title = owner.projectName
            var result: [String: Any] = [
                "id": thread.id, "name": thread.displayName, "role": thread.role, "lead": thread.lead,
                "project": owner.id, "floor": floor, "summary": thread.lead ? title : thread.role,
                "task": thread.lead ? title : thread.role + " · " + title, "note": note,
                "status": team ? "collaborating" : status, "turn": turn.label,
                "started": turn.start * 1000, "last": last * 1000, "elapsed": elapsed.map { $0 as Any } ?? NSNull(),
                "log": log.map(\.json)
            ]
            if let attention { result["attention"] = attention }
            return result
        }
    }

    // Codex's other title fields can contain a full prompt. Only use the display name.
    private func threads(_ db: Index, since: Int? = nil, pinned: Set<String> = []) throws -> [ThreadInfo] {
        let select = """
            SELECT t.id, t.name, t.agent_nickname, t.agent_role, t.agent_path, t.thread_source,
                   t.updated_at, e.parent_thread_id, t.project_id,
                   CASE WHEN t.thread_source='user' THEN t.cwd END
              FROM threads AS t
              LEFT JOIN thread_spawn_edges AS e ON e.child_thread_id=t.id
             WHERE t.archived=0 AND t.thread_source IN ('user','subagent')
            """
        guard let since else { return try db.query(select, [], ThreadInfo.init).filter { validID($0.id) } }
        var queue = try db.query(select + " AND t.updated_at >= ?", [String(since)], ThreadInfo.init)
            .filter { validID($0.id) }
        // A quiet parent can own an active delegate. Walk only those ancestors.
        var seen = Set(queue.map(\.id))
        for id in pinned where validID(id) && seen.insert(id).inserted {
            if let thread = try db.query(select + " AND t.id=?", [id], ThreadInfo.init).first {
                queue.append(thread)
            }
        }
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

    private func baseDirectory() throws -> URL {
        // Foundation can shorten /private/var to /var, a symlink. Resolve
        // the parent via POSIX so SQLite can reject symlinked indexes.
        guard let directory = realpath(home.path, nil) else { throw CocoaError(.fileReadNoSuchFile) }
        defer { free(directory) }
        return URL(fileURLWithPath: String(cString: directory), isDirectory: true)
    }

    /// Fetch saved conversations on demand. Older sessions belong in the
    /// directory, but never count as live agents or require a history read.
    func floorRoster(id: String, bindings: [String: String] = [:]) throws -> [[String: Any]] {
        let base = try baseDirectory()
        let state = try Index(base.appendingPathComponent("state_5.sqlite"))
        let catalog = try floors(state)
        guard id.isEmpty || catalog.contains(where: { $0.id == id }) else { return [] }
        let membership = Membership(directory: base, floors: catalog)
        let all = try threads(state)
        let index = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let owners = Set(all.filter { $0.lead && membership.floor(for: $0, binding: bindings[$0.id]) == id }.map(\.id))
        return all.sorted { $0.updated == $1.updated ? $0.id < $1.id : $0.updated > $1.updated }
            .compactMap { thread in
                guard let owner = thread.root(in: index), owners.contains(owner.id) else { return nil }
                return ["id": thread.id, "name": thread.displayName, "role": thread.role,
                        "lead": thread.lead, "project": owner.id, "title": owner.projectName,
                        "last": thread.updated * 1000]
            }
    }

    // Keep only observed questions, scoped to this dashboard and the originating turn.
    struct PendingVisits: Sendable {
        fileprivate var requests: [String: (turn: String, request: [String: String])] = [:]
        fileprivate var returningUntil: [String: Int] = [:]
    }

    func snapshot(now: Int = Int(Date().timeIntervalSince1970),
                  bindings: [String: String] = [:], includeRequests: Bool = true) throws -> [String: Any] {
        var visits = PendingVisits()
        return try snapshot(now: now, bindings: bindings, includeRequests: includeRequests, visits: &visits)
    }

    func snapshot(now: Int = Int(Date().timeIntervalSince1970),
                  bindings: [String: String] = [:], includeRequests: Bool = true,
                  visits: inout PendingVisits, approvals: Set<String> = []) throws -> [String: Any] {
        let base = try baseDirectory()
        let state = try Index(base.appendingPathComponent("state_5.sqlite"))
        let catalog = try floors(state)
        if !includeRequests { visits = PendingVisits() }
        visits.returningUntil = visits.returningUntil.filter { $0.value > now }
        let pinned = includeRequests ? approvals.union(visits.requests.keys).union(visits.returningUntil.keys) : []
        let threads = try threads(state, since: now - Self.recent, pinned: pinned)
        let historyURL = base.appendingPathComponent("thread_history_1.sqlite")
        if threads.isEmpty, !catalog.isEmpty, !FileManager.default.fileExists(atPath: historyURL.path) {
            return ["agents": [], "projects": [], "floors": catalog.map(\.json), "events": [], "now": now * 1000]
        }
        let history = try Index(historyURL)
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
            let previous = visits.requests[thread.id]
            let prior = previous?.turn == turn.id ? previous?.request : nil
            guard now - last <= Self.recent || pinned.contains(thread.id) else { continue }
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
            let request = includeRequests ? attention(state, history, base, thread, turn, prior) : nil
            // Give the walk home time to finish if the thread index lags the reply.
            if (prior != nil && request == nil) || (includeRequests && approvals.contains(thread.id)) {
                visits.returningUntil[thread.id] = now + 15
            }
            reports.append(Report(thread: thread, owner: owner, turn: turn, status: status,
                                  note: note, last: last, elapsed: elapsed, log: log, attention: request))
            if status == "working" { active[owner.id, default: 0] += 1 }
            updated[owner.id] = max(last, updated[owner.id] ?? 0)
        }

        visits.requests.removeAll(keepingCapacity: true)
        for report in reports {
            if let request = report.attention, request["kind"] != "failed" {
                visits.requests[report.thread.id] = (report.turn.id, request)
            }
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
        let membership = Membership(directory: base, floors: catalog)
        var floorByOwner = [String: String]()
        let projects: [[String: Any]] = owners.map { owner in
            let floor = membership.floor(for: owner, binding: bindings[owner.id])
            floorByOwner[owner.id] = floor
            return ["id": owner.id, "name": owner.projectName, "floor": floor,
                    "workspace": catalog.first { $0.id == floor }?.name ?? "",
                    "active": active[owner.id] ?? 0, "last": (updated[owner.id] ?? 0) * 1000]
        }
        let agents = reports.map { $0.json(teamSize: active[$0.owner.id] ?? 0, floor: floorByOwner[$0.owner.id] ?? "") }
        return ["agents": agents, "projects": projects, "floors": catalog.map(\.json),
                "events": events, "now": now * 1000]
    }

    // Match explicit desktop questions to the reply for the same call and turn.
    // Only the recent tail of the active lead's own local session is eligible.
    // Skip all other records, including tool arguments, reasoning and answers.
    private func pendingQuestion(_ state: Index, _ base: URL, _ thread: ThreadInfo, _ turn: Turn,
                                 _ prior: [String: String]?) -> [String: String]? {
        guard UUID(uuidString: thread.id) != nil,
              let path = try? state.query("SELECT rollout_path FROM threads WHERE id=?", [thread.id], { $0.text(0) }).first,
              path.hasPrefix("/"), path.hasSuffix("-\(thread.id).jsonl") else { return nil }
        let file = URL(fileURLWithPath: path).standardizedFileURL
        let root = base.resolvingSymlinksInPath().appendingPathComponent("sessions", isDirectory: true)
        guard file.resolvingSymlinksInPath().path.hasPrefix(root.path + "/"),
              (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { return nil }
        let fd = open(file.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        guard fd >= 0 else { return prior }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        let limit: UInt64 = 1_048_576
        guard let size = try? handle.seekToEnd(),
              (try? handle.seek(toOffset: size > limit ? size - limit : 0)) != nil,
              let data = try? handle.read(upToCount: Int(limit)) else { return prior }
        let questions = Data("\"questions\"".utf8)
        guard prior != nil || data.range(of: questions) != nil else { return nil }
        let reply = Data("<send_user_message_question_reply>".utf8)
        var pending = [(id: String, title: String)]()
        if let key = prior?["key"], let text = prior?["text"] { pending.append((key, text)) }
        for line in data.split(separator: 10) where line.count < 65536 &&
            (line.range(of: questions) != nil || line.range(of: reply) != nil) {
            guard let record = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                  record["type"] as? String == "event_msg",
                  let payload = record["payload"] as? [String: Any],
                  payload["type"] as? String == "item_completed", payload["turn_id"] as? String == turn.id,
                  let item = payload["item"] as? [String: Any] else { continue }
            if item["type"] as? String == "AgentMessage",
               let id = item["id"] as? String, validID(id),
               let list = item["questions"] as? [[String: Any]],
               let title = list.first?["title"] as? String {
                if !pending.contains(where: { $0.id == id }) { pending.append((id, clean(title, limit: 115))) }
            } else if item["type"] as? String == "UserMessage",
                      let parts = item["content"] as? [[String: Any]],
                      let text = parts.first?["text"] as? String, text.hasPrefix("<send_user_message_question_reply>") {
                let body = text.dropFirst("<send_user_message_question_reply>".count)
                guard let end = body.range(of: "</send_user_message_question_reply>"),
                      let answers = try? JSONSerialization.jsonObject(with: Data(body[..<end.lowerBound].utf8)) as? [[String: Any]] else { continue }
                for answer in answers {
                    guard let key = answer["questionItemId"] as? String,
                          let fields = try? JSONSerialization.jsonObject(with: Data(key.utf8)) as? [Any],
                          fields.count >= 2, let id = fields[1] as? String else { continue }
                    pending.removeAll { $0.id == id }
                }
            }
        }
        guard let question = pending.first else { return nil }
        return ["kind": "question", "key": question.id, "text": question.title.isEmpty ? "Can you check my question in Codex?" : question.title]
    }

    private func attention(_ state: Index, _ history: Index, _ base: URL, _ thread: ThreadInfo,
                           _ turn: Turn, _ prior: [String: String]?) -> [String: String]? {
        let key = validID(turn.id) ? turn.id : String(turn.start)
        if turn.raw == "failed" {
            return ["kind": "failed", "key": key, "text": "My task failed. Can you take a look?"]
        }
        guard thread.lead else { return nil }
        if turn.raw == "inProgress" {
            return pendingQuestion(state, base, thread, turn, prior?["kind"] == "question" ? prior : nil)
        }
        guard turn.raw == "completed" else { return nil }
        // A final reply ending in a question is a hint, not a blocking state.
        // Check the punctuation in SQLite without returning final reply text.
        let sql = """
            SELECT substr(rtrim(json_extract(item_json,'$.text'),char(9)||char(10)||char(13)||' *'),-1) IN ('?','？','؟')
            FROM thread_items WHERE thread_id=? AND turn_id=? AND item_type='agentMessage'
            AND CASE WHEN json_valid(item_json) THEN json_extract(item_json,'$.phase') END='final_answer'
            ORDER BY rollout_ordinal DESC LIMIT 1
            """
        guard (try? history.query(sql, [thread.id, turn.id], { $0.number(0) == 1 }).first) == true else { return nil }
        return ["kind": "followup", "key": key, "text": "Can you check my question in chat?"]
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

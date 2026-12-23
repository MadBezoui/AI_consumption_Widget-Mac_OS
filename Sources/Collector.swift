// Lecture locale, en lecture seule, des traces laissées par Claude, Codex, ChatGPT et Antigravity.
// Aucune requête réseau, aucun identifiant lu.
import AppKit
import SQLite3

enum Status: Int, Comparable, Codable {
    // L'ordre donne la priorité d'affichage dans la barre.
    case inactive = 0, done, problem, running, waiting
    static func < (a: Status, b: Status) -> Bool { a.rawValue < b.rawValue }
    var label: String {
        switch self {
        case .inactive: return "Inactif"
        case .done: return "Terminé"
        case .running: return "En cours"
        case .problem: return "Erreur"
        case .waiting: return "Vous attend"
        }
    }
}

struct Task_: Identifiable, Codable {
    var id: String
    var title: String
    var detail: String
    var status: Status
    var date: Date
}

struct Quota: Identifiable, Codable {
    var id: String
    var label: String
    var percent: Double
    var resets: Date
}

struct Usage: Codable {
    var fresh = 0      // entrée hors cache + écriture de cache + sortie
    var cached = 0     // lecture de cache
    static func + (a: Usage, b: Usage) -> Usage { Usage(fresh: a.fresh + b.fresh, cached: a.cached + b.cached) }
}

struct Provider: Identifiable, Codable {
    var id: String
    var name: String
    var appOpen = false
    var tasks: [Task_] = []
    var today = Usage()
    var week = Usage()
    var daily: [Int] = []              // 7 jours, le plus ancien d'abord
    var models: [String: Int] = [:]    // jetons hors cache sur 7 jours
    var quotas: [Quota] = []
    var quotaAsOf: Date?
    var notes: [String] = []
    var status: Status { tasks.map(\.status).max() ?? .inactive }
    func count(_ s: Status) -> Int { tasks.filter { $0.status == s }.count }
}

private let home = FileManager.default.homeDirectoryForCurrentUser.path
private let recentWindow: TimeInterval = 30 * 60

private func json(_ data: Data) -> [String: Any]? {
    (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
}
private func jsonFile(_ path: String) -> [String: Any]? {
    FileManager.default.contents(atPath: path).flatMap(json)
}
private func mtime(_ path: String) -> Date {
    (try? FileManager.default.attributesOfItem(atPath: path)[.modificationDate] as? Date) ?? .distantPast
}
private func msDate(_ v: Any?) -> Date {
    Date(timeIntervalSince1970: ((v as? NSNumber)?.doubleValue ?? 0) / 1000)
}
private let isoFrac: ISO8601DateFormatter = {
    let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f
}()
private let isoPlain = ISO8601DateFormatter()
private func isoDate(_ s: String?) -> Date? {
    guard let s else { return nil }
    return isoFrac.date(from: s) ?? isoPlain.date(from: s)
}
private func readable(_ title: String?, _ folder: String) -> String {
    guard let title, !title.hasPrefix("Local session") else {
        return folder.isEmpty || folder.hasPrefix("scratch-") ? "Session sans titre" : "Session dans \(folder)"
    }
    return title
}
private func appRunning(_ names: [String]) -> Bool {
    NSWorkspace.shared.runningApplications.contains { names.contains($0.localizedName ?? "") }
}

private func sql(_ path: String, _ query: String) -> [[String: String]] {
    var db: OpaquePointer?
    // Base en mode WAL refermée proprement (plus de fichier -wal) : la lecture seule simple échoue,
    // on la lit alors comme un fichier figé.
    let closed = !FileManager.default.fileExists(atPath: path + "-wal")
    let uri = URL(fileURLWithPath: path).absoluteString + (closed ? "?immutable=1" : "")
    guard sqlite3_open_v2(uri, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK else { sqlite3_close(db); return [] }
    defer { sqlite3_close(db) }
    sqlite3_busy_timeout(db, 200)
    var st: OpaquePointer?
    guard sqlite3_prepare_v2(db, query, -1, &st, nil) == SQLITE_OK else { return [] }
    defer { sqlite3_finalize(st) }
    var rows: [[String: String]] = []
    while sqlite3_step(st) == SQLITE_ROW {
        var row: [String: String] = [:]
        for i in 0..<sqlite3_column_count(st) {
            if let t = sqlite3_column_text(st, i) { row[String(cString: sqlite3_column_name(st, i))] = String(cString: t) }
        }
        rows.append(row)
    }
    return rows
}

/// Lit uniquement les lignes complètes ajoutées depuis le dernier passage.
private final class Tail {
    private var offsets: [String: UInt64] = [:]
    func newLines(_ path: String, _ body: (Data) -> Void) {
        guard let h = FileHandle(forReadingAtPath: path) else { return }
        defer { try? h.close() }
        let size = (try? h.seekToEnd()) ?? 0
        var offset = offsets[path] ?? 0
        if size < offset { offset = 0 }
        if size == offset { return }
        try? h.seek(toOffset: offset)
        var rest = Data()
        while true {
            let more: Bool = autoreleasepool {
                guard let chunk = try? h.read(upToCount: 4 << 20), !chunk.isEmpty else { return false }
                rest.append(chunk)
                var start = rest.startIndex
                while let nl = rest[start...].firstIndex(of: 10) {
                    body(rest.subdata(in: start..<nl))
                    offset += UInt64(nl - start + 1)
                    start = nl + 1
                }
                rest = rest.subdata(in: start..<rest.endIndex)
                return true
            }
            if !more { break }
        }
        offsets[path] = offset
    }
}

private func jsonlFiles(_ root: String, since: Date) -> [String] {
    guard let e = FileManager.default.enumerator(at: URL(fileURLWithPath: root),
                                                 includingPropertiesForKeys: [.contentModificationDateKey]) else { return [] }
    return e.compactMap { item -> String? in
        guard let u = item as? URL, u.pathExtension == "jsonl",
              let m = try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
              m >= since else { return nil }
        return u.path
    }
}

private func has(_ d: Data, _ needle: String) -> Bool { d.range(of: Data(needle.utf8)) != nil }

private func aggregate(_ entries: [(Date, String, Usage)], into p: inout Provider) {
    let cal = Calendar.current
    let start = cal.startOfDay(for: Date())
    var daily = [Int](repeating: 0, count: 7)
    for (date, model, u) in entries {
        let age = cal.dateComponents([.day], from: cal.startOfDay(for: date), to: start).day ?? 99
        guard age >= 0, age < 7 else { continue }
        daily[6 - age] += u.fresh
        p.week = p.week + u
        p.models[model, default: 0] += u.fresh
        if age == 0 { p.today = p.today + u }
    }
    p.daily = daily
}

// MARK: - Claude (Claude Code en terminal et dans l'app Claude)

final class ClaudeSource {
    private let tail = Tail()
    private var usage: [String: (Date, String, Usage)] = [:]
    private var lastLimit: (Date, String)?
    private let plan = ClaudeQuota()
    private var lastReply: [String: (Date, Bool)] = [:]   // session → date, est une erreur

    func read() -> Provider {
        var p = Provider(id: "claude", name: "Claude")
        p.appOpen = appRunning(["Claude"])
        let now = Date()

        for file in jsonlFiles(home + "/.claude/projects", since: now.addingTimeInterval(-8 * 86400)) {
            tail.newLines(file) { line in
                guard has(line, "\"usage\"") || has(line, "\"rate_limit\""), let d = json(line),
                      let date = isoDate(d["timestamp"] as? String),
                      let msg = d["message"] as? [String: Any] else { return }
                if let sid = d["sessionId"] as? String, d["type"] as? String == "assistant", d["isSidechain"] as? Bool != true,
                   date >= (lastReply[sid]?.0 ?? .distantPast) {
                    lastReply[sid] = (date, d["isApiErrorMessage"] as? Bool == true)
                }
                if d["isApiErrorMessage"] as? Bool == true {
                    if d["error"] as? String == "rate_limit",
                       let text = (msg["content"] as? [[String: Any]])?.first?["text"] as? String,
                       date > (lastLimit?.0 ?? .distantPast) { lastLimit = (date, text) }
                    return
                }
                guard let u = msg["usage"] as? [String: Any], let model = msg["model"] as? String, model != "<synthetic>" else { return }
                let n = { (k: String) in (u[k] as? NSNumber)?.intValue ?? 0 }
                // La même réponse est répétée sur plusieurs lignes : une seule entrée par message.
                let key = (msg["id"] as? String ?? UUID().uuidString) + (d["requestId"] as? String ?? "")
                usage[key] = (date, model.replacingOccurrences(of: "claude-", with: ""),
                              Usage(fresh: n("input_tokens") + n("cache_creation_input_tokens") + n("output_tokens"),
                                    cached: n("cache_read_input_tokens")))
            }
        }
        aggregate(Array(usage.values), into: &p)

        // Titres des sessions de l'app de bureau.
        var desktop: [String: [String: Any]] = [:]
        let root = home + "/Library/Application Support/Claude/claude-code-sessions"
        if let e = FileManager.default.enumerator(atPath: root) {
            for case let f as String in e where f.hasSuffix(".json") && (f as NSString).lastPathComponent.hasPrefix("local_") {
                if let d = jsonFile(root + "/" + f), let id = d["cliSessionId"] as? String { desktop[id] = d }
            }
        }

        let failed = { (id: String) -> Bool in
            guard let (date, isError) = self.lastReply[id] else { return false }
            return isError && now.timeIntervalSince(date) < 24 * 3600
        }

        var live = Set<String>()
        let dir = home + "/.claude/sessions"
        for f in (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? [] where f.hasSuffix(".json") {
            guard let d = jsonFile(dir + "/" + f), let pid = (d["pid"] as? NSNumber)?.int32Value,
                  kill(pid, 0) == 0, let id = d["sessionId"] as? String else { continue }
            live.insert(id)
            let changed = msDate(d["statusUpdatedAt"] ?? d["updatedAt"])
            var status: Status
            switch d["status"] as? String {
            case "busy", "shell": status = .running
            case "waiting": status = .waiting
            default: status = now.timeIntervalSince(changed) < recentWindow ? .done : .inactive
            }
            if failed(id) && status != .running && status != .waiting { status = .problem }
            let meta = desktop[id]
            let folder = ((d["cwd"] as? String ?? "") as NSString).lastPathComponent
            var detail = folder.hasPrefix("scratch-") ? "Sans dossier" : folder
            if let w = d["waitingFor"] as? String { detail = w }
            p.tasks.append(Task_(id: id, title: readable(meta?["title"] as? String ?? d["name"] as? String, folder),
                                 detail: detail, status: status, date: changed))
        }

        for (id, d) in desktop where !live.contains(id) && d["isArchived"] as? Bool != true {
            let date = msDate(d["lastActivityAt"])
            guard now.timeIntervalSince(date) < 48 * 3600 else { continue }
            let cut = d["lastTurnCutShort"] as? Bool == true
            let folder = ((d["cwd"] as? String ?? "") as NSString).lastPathComponent
            p.tasks.append(Task_(id: id, title: readable(d["title"] as? String, folder),
                                 detail: (cut ? "Arrêtée avant la fin · " : "") + (folder.hasPrefix("scratch-") ? "Sans dossier" : folder),
                                 status: failed(id) ? .problem : (!cut && now.timeIntervalSince(date) < recentWindow ? .done : .inactive), date: date))
        }

        if let (date, text) = lastLimit, now.timeIntervalSince(date) < 7 * 86400 {
            p.notes.append("Dernière limite atteinte le \(Fmt.day(date)) : \(text)")
        }
        if let q = plan.read() {
            p.quotas = q.quotas
            p.quotaAsOf = q.date
        } else {
            p.notes.append("Quota : ouvrez Réglages puis Utilisation dans l’app Claude pour l’actualiser.")
        }
        p.notes.append("Conversations claude.ai (chat) : non suivies.")
        return p
    }
}

// MARK: - Codex

final class CodexSource {
    private let tail = Tail()
    private struct Turn { var open = false; var aborted = false; var changed = Date.distantPast; var pendingAsk: String? }
    private var turns: [String: Turn] = [:]
    private var usage: [(Date, String, Usage)] = []
    private var lastTotal: [String: Int] = [:]
    private var model: [String: String] = [:]
    private var limits: (Date, [String: Any])?

    func read() -> Provider {
        var p = Provider(id: "codex", name: "Codex")
        p.appOpen = appRunning(["Codex", "ChatGPT"])
        let now = Date()
        let base = home + "/.codex"

        // Les quotas viennent du dernier relevé, même ancien : on élargit à 45 jours.
        for file in jsonlFiles(base + "/sessions", since: now.addingTimeInterval(-45 * 86400)) {
            tail.newLines(file) { line in
                guard has(line, "\"token_count\"") || has(line, "\"task_") || has(line, "\"turn_aborted\"")
                        || has(line, "\"turn_context\"") || has(line, "request_user_input") || has(line, "\"function_call_output\""),
                      let d = json(line), let pl = d["payload"] as? [String: Any],
                      let date = isoDate(d["timestamp"] as? String) else { return }
                if d["type"] as? String == "turn_context" { model[file] = pl["model"] as? String; return }
                var t = turns[file] ?? Turn()
                switch pl["type"] as? String {
                case "task_started": t = Turn(open: true, changed: date)
                case "task_complete": t = Turn(changed: date)
                case "turn_aborted": t = Turn(aborted: true, changed: date)
                case "function_call" where pl["name"] as? String == "request_user_input":
                    t.pendingAsk = pl["call_id"] as? String; t.changed = date
                case "function_call_output" where pl["call_id"] as? String == t.pendingAsk:
                    t.pendingAsk = nil; t.changed = date
                case "token_count":
                    if let r = pl["rate_limits"] as? [String: Any], date > (limits?.0 ?? .distantPast) { limits = (date, r) }
                    if let info = pl["info"] as? [String: Any],
                       let total = (info["total_token_usage"] as? [String: Any])?["total_tokens"] as? Int,
                       let last = info["last_token_usage"] as? [String: Any], lastTotal[file] != total {
                        lastTotal[file] = total
                        let n = { (k: String) in (last[k] as? NSNumber)?.intValue ?? 0 }
                        usage.append((date, model[file] ?? "codex",
                                      Usage(fresh: n("input_tokens") - n("cached_input_tokens") + n("output_tokens"),
                                            cached: n("cached_input_tokens"))))
                    }
                    return
                default: return
                }
                turns[file] = t
            }
        }
        usage.removeAll { now.timeIntervalSince($0.0) > 8 * 86400 }
        aggregate(usage, into: &p)

        let threads = sql(base + "/state_5.sqlite", """
            select id, coalesce(nullif(name,''), title) as title, cwd, rollout_path, model,
                   coalesce(updated_at_ms, updated_at*1000) as ms, tokens_used
            from threads where archived = 0 and coalesce(thread_source,'') != 'subagent'
            order by ms desc limit 8
            """)
        for row in threads {
            let path = row["rollout_path"] ?? ""
            let turn = turns[path]
            let date = max(Date(timeIntervalSince1970: (Double(row["ms"] ?? "") ?? 0) / 1000), turn?.changed ?? .distantPast)
            let age = now.timeIntervalSince(date)
            var status: Status = age < recentWindow ? .done : .inactive
            if let turn, turn.open {
                // Tour ouvert sans fin : actif seulement si Codex écrit encore.
                if turn.pendingAsk != nil && p.appOpen { status = .waiting }
                else if now.timeIntervalSince(mtime(path)) < 180 && p.appOpen { status = .running }
                else { status = .inactive }   // arrêtée avant la fin
            } else if let turn, turn.aborted { status = .inactive }
            let title = (row["title"] ?? "").split(separator: "\n").first.map(String.init) ?? "Tâche"
            let folder = ((row["cwd"] ?? "") as NSString).lastPathComponent
            p.tasks.append(Task_(id: row["id"] ?? path, title: title.isEmpty ? "Tâche" : title,
                                 detail: [folder, row["model"] ?? ""].filter { !$0.isEmpty }.joined(separator: " · "),
                                 status: status, date: date))
        }

        // Un relevé ancien peut venir d’un autre abonnement : on ne garde que ceux du jour.
        if let (date, r) = limits, now.timeIntervalSince(date) < 24 * 3600 {
            p.quotaAsOf = date
            for (key, fallback) in [("primary", "5 h"), ("secondary", "7 j")] {
                guard let w = r[key] as? [String: Any], let pct = (w["used_percent"] as? NSNumber)?.doubleValue else { continue }
                let minutes = (w["window_minutes"] as? NSNumber)?.intValue ?? 0
                let label = minutes == 0 ? fallback : minutes >= 1440 ? "\(minutes / 1440) j" : "\(minutes / 60) h"
                p.quotas.append(Quota(id: key, label: label, percent: pct,
                                      resets: Date(timeIntervalSince1970: (w["resets_at"] as? NSNumber)?.doubleValue ?? 0)))
            }
        }
        for a in sql(base + "/sqlite/codex-dev.db", "select name, next_run_at from automations where status = 'ACTIVE'") {
            let next = a["next_run_at"].flatMap(Double.init).map { Fmt.day(Date(timeIntervalSince1970: $0 / 1000)) }
            p.notes.append("Automatisation « \(a["name"] ?? "") »" + (next.map { ", prochaine le \($0)" } ?? ""))
        }
        return p
    }
}

// MARK: - ChatGPT (chat)

final class ChatGPTSource {
    func read() -> Provider {
        var p = Provider(id: "chatgpt", name: "ChatGPT")
        p.appOpen = appRunning(["ChatGPT"])
        p.notes.append("Conversations du chat ChatGPT : non suivies.")
        return p
    }
}

// MARK: - Gemini (Antigravity)

final class GeminiSource {
    func read() -> Provider {
        var p = Provider(id: "gemini", name: "Gemini")
        p.appOpen = appRunning(["Antigravity", "Antigravity IDE"])
        let now = Date()
        let base = home + "/.gemini/antigravity"
        let rows = sql(base + "/conversation_summaries.db", """
            select conversation_id as id, title, preview, status, not_fully_idle, killed, step_count,
                   workspace_uris, last_modified_time
            from conversation_summaries where coalesce(nesting_depth,0) = 0
            order by last_modified_time desc limit 8
            """)
        for r in rows {
            let id = r["id"] ?? ""
            let stamp = (r["last_modified_time"] ?? "").replacingOccurrences(of: " ", with: "T")
                .replacingOccurrences(of: #"\.\d+"#, with: "", options: .regularExpression)
            let written = max(mtime(base + "/conversations/\(id).db-wal"), mtime(base + "/conversations/\(id).db"))
            let date = isoDate(stamp) ?? written
            let flagged = (r["status"] ?? "").hasSuffix("RUNNING") || r["not_fully_idle"] == "1"
            // Une base ouverte mais vide (WAL de 0 octet) ne compte pas comme une écriture.
            let walSize = (try? FileManager.default.attributesOfItem(atPath: base + "/conversations/\(id).db-wal")[.size] as? Int) ?? 0
            let writing = walSize > 0 && now.timeIntervalSince(mtime(base + "/conversations/\(id).db-wal")) < 45
            var status: Status = now.timeIntervalSince(date) < recentWindow ? .done : .inactive
            if p.appOpen && (flagged || writing) { status = .running }
            else if r["killed"] == "1" { status = .inactive }
            let title = [r["title"], r["preview"]].compactMap { $0 }.first { !$0.isEmpty } ?? "Conversation sans titre"
            let folder = (r["workspace_uris"] ?? "").split(separator: "\"").first { $0.hasPrefix("file://") }
                .map { (String($0) as NSString).lastPathComponent } ?? ""
            p.tasks.append(Task_(id: id, title: title,
                                 detail: [folder.hasPrefix("file:") ? "" : folder, "\(r["step_count"] ?? "0") étapes"]
                                    .filter { !$0.isEmpty }.joined(separator: " · "),
                                 status: status, date: status == .running ? written : date))
        }
        p.notes.append("Antigravity : jetons et quotas non lisibles localement.")
        p.notes.append("Gemini web et mobile : non suivis.")
        return p
    }
}

final class Collector {
    private let claude = ClaudeSource(), codex = CodexSource(), chatgpt = ChatGPTSource(), gemini = GeminiSource()
    func read() -> [Provider] {
        // Codex et ChatGPT forment un seul segment « GPT ».
        var gpt = codex.read()
        let chat = chatgpt.read()
        gpt.id = "gpt"; gpt.name = "GPT"
        gpt.appOpen = gpt.appOpen || chat.appOpen
        gpt.notes += chat.notes
        var all = [claude.read(), gpt, gemini.read()]
        for i in all.indices { all[i].tasks.sort { ($0.status, $0.date) > ($1.status, $1.date) } }
        return all
    }
}

enum Fmt {
    static func tokens(_ n: Int) -> String {
        let f = { (v: Double, s: String) in String(format: v < 10 ? "%.1f %@" : "%.0f %@", v, s).replacingOccurrences(of: ".", with: ",") }
        if n >= 1_000_000 { return f(Double(n) / 1e6, "M") }
        if n >= 1_000 { return f(Double(n) / 1e3, "k") }
        return "\(n)"
    }
    static func day(_ d: Date) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "fr_FR"); f.setLocalizedDateFormatFromTemplate("dMMM HH:mm")
        return f.string(from: d)
    }
    static func ago(_ d: Date) -> String {
        let s = Int(Date().timeIntervalSince(d))
        if s < 60 { return "à l’instant" }
        if s < 3600 { return "\(s / 60) min" }
        if s < 86400 { return "\(s / 3600) h" }
        return "\(s / 86400) j"
    }
    static func until(_ d: Date) -> String {
        let s = Int(d.timeIntervalSinceNow)
        if s < 3600 { return "\(max(1, s / 60)) min" }
        if s < 86400 { return "\(s / 3600) h \(s % 3600 / 60) min" }
        return "\(s / 86400) j \(s % 86400 / 3600) h"
    }
}

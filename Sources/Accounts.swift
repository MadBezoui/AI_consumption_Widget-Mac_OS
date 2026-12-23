// Liaison facultative des comptes, par les outils officiels de chaque fournisseur :
// `codex app-server` (OpenAI) et `agy usage` (Google Antigravity).
// Ces outils gèrent eux-mêmes la connexion : Vigie ne lit ni mot de passe ni jeton d'accès.
import AppKit

struct LinkState {
    var linked = false
    var busy = false
    var message = "Non lié"
    var ok = false
    var quotas: [Quota] = []
    var asOf: Date?
    var notes: [String] = []
}

private struct LinkError: Error { let text: String }

private let userHome = FileManager.default.homeDirectoryForCurrentUser.path

private func firstExecutable(_ paths: [String]) -> String? {
    paths.first { FileManager.default.isExecutableFile(atPath: $0) }
}

/// Dialogue JSON ligne par ligne avec `codex app-server`.
private final class CodexRPC {
    private let process = Process()
    private let input = Pipe(), output = Pipe()
    private var buffer = Data()
    private var nextID = 0
    private var watchdog: DispatchWorkItem?

    init(timeout: TimeInterval) throws {
        guard let bin = firstExecutable(["/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex",
                                         "/Applications/Codex.app/Contents/Resources/codex",
                                         "/opt/homebrew/bin/codex", "/usr/local/bin/codex", userHome + "/.local/bin/codex"])
        else { throw LinkError(text: "Codex est introuvable sur ce Mac.") }
        process.executableURL = URL(fileURLWithPath: bin)
        process.arguments = ["app-server"]
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        let w = DispatchWorkItem { [process] in process.terminate() }
        watchdog = w
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: w)
        _ = try call("initialize", ["clientInfo": ["name": "vigie-ia", "version": "1.1"]])
        try send(["method": "initialized"])
    }
    deinit { watchdog?.cancel(); if process.isRunning { process.terminate() } }

    private func send(_ object: [String: Any]) throws {
        var data = try JSONSerialization.data(withJSONObject: object)
        data.append(10)
        try input.fileHandleForWriting.write(contentsOf: data)
    }
    private func next() throws -> [String: Any] {
        while true {
            if let nl = buffer.firstIndex(of: 10) {
                let line = buffer.subdata(in: buffer.startIndex..<nl)
                buffer = buffer.subdata(in: (nl + 1)..<buffer.endIndex)
                if let d = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] { return d }
                continue
            }
            let chunk = output.fileHandleForReading.availableData
            if chunk.isEmpty { throw LinkError(text: "Codex n’a pas répondu à temps.") }
            buffer.append(chunk)
        }
    }
    func call(_ method: String, _ params: [String: Any] = [:]) throws -> [String: Any] {
        nextID += 1
        let id = nextID
        try send(["id": id, "method": method, "params": params])
        while true {
            let d = try next()
            guard (d["id"] as? Int) == id, d["method"] == nil else { continue }
            if let e = d["error"] as? [String: Any] { throw LinkError(text: e["message"] as? String ?? "Erreur Codex") }
            return d["result"] as? [String: Any] ?? [:]
        }
    }
    func wait(for method: String) throws -> [String: Any] {
        while true {
            let d = try next()
            if d["method"] as? String == method { return d["params"] as? [String: Any] ?? [:] }
        }
    }
}

private func readGPT(signIn: Bool) throws -> LinkState {
    let rpc = try CodexRPC(timeout: signIn ? 300 : 40)
    var account = try rpc.call("account/read")["account"] as? [String: Any]
    if account == nil {
        guard signIn else { throw LinkError(text: "Session expirée. Cliquez sur « Se connecter ».") }
        let login = try rpc.call("account/login/start", ["type": "chatgpt"])
        guard let s = login["authUrl"] as? String, let url = URL(string: s), url.scheme == "https",
              let host = url.host, host == "openai.com" || host.hasSuffix(".openai.com")
        else { throw LinkError(text: "Codex n’a pas fourni de page de connexion OpenAI.") }
        DispatchQueue.main.async { NSWorkspace.shared.open(url) }
        let done = try rpc.wait(for: "account/login/completed")
        guard done["success"] as? Bool == true else { throw LinkError(text: done["error"] as? String ?? "Connexion annulée.") }
        account = try rpc.call("account/read")["account"] as? [String: Any]
    }
    var state = LinkState(linked: true, ok: true, asOf: Date())
    state.message = [account?["email"] as? String, (account?["planType"] as? String).map { "offre \($0)" }]
        .compactMap { $0 }.joined(separator: " · ")
    if state.message.isEmpty { state.message = "Compte lié" }

    let limits = try rpc.call("account/rateLimits/read")
    let snapshot = limits["rateLimits"] as? [String: Any] ?? [:]
    for key in ["primary", "secondary"] {
        guard let w = snapshot[key] as? [String: Any], let used = (w["usedPercent"] as? NSNumber)?.doubleValue else { continue }
        let minutes = (w["windowDurationMins"] as? NSNumber)?.intValue ?? 0
        let label = minutes >= 40000 ? "Mois" : minutes >= 10000 ? "Semaine" : minutes >= 1440 ? "\(minutes / 1440) jours" : minutes > 0 ? "\(minutes / 60) heures" : key
        state.quotas.append(Quota(id: "gpt-" + key, label: label, percent: used,
                                  resets: Date(timeIntervalSince1970: (w["resetsAt"] as? NSNumber)?.doubleValue ?? 0)))
    }
    if let plan = account?["planType"] as? String { state.notes.append("Abonnement ChatGPT : \(plan.capitalized)") }
    return state
}

private func readGemini() throws -> LinkState {
    guard let bin = firstExecutable([userHome + "/.gemini/bin/agy", "/opt/homebrew/bin/agy", "/usr/local/bin/agy"])
    else { throw LinkError(text: "L’outil « agy » d’Antigravity est introuvable.") }
    let process = Process()
    let pipe = Pipe()
    process.executableURL = URL(fileURLWithPath: bin)
    process.arguments = ["usage", "--json"]
    process.currentDirectoryURL = FileManager.default.temporaryDirectory
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    try process.run()
    let watchdog = DispatchWorkItem { process.terminate() }
    DispatchQueue.global().asyncAfter(deadline: .now() + 40, execute: watchdog)
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    watchdog.cancel()

    guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
          let command = root["command"] as? [String: Any], let body = command["data"] as? [String: Any],
          let groups = body["groups"] as? [[String: Any]], !groups.isEmpty
    else { throw LinkError(text: "Pas de réponse. Cliquez sur « Se connecter ».") }

    var state = LinkState(linked: true, message: "Compte Antigravity lié", ok: true, asOf: Date())
    let iso = ISO8601DateFormatter()
    for group in groups {
        let gemini = (group["name"] as? String ?? "").hasPrefix("Gemini")
        for b in group["buckets"] as? [[String: Any]] ?? [] {
            guard let left = (b["remaining_fraction"] as? NSNumber)?.doubleValue else { continue }
            let window = (b["window"] as? String) == "weekly" ? "Semaine" : "5 heures"
            state.quotas.append(Quota(id: b["id"] as? String ?? UUID().uuidString,
                                      label: gemini ? window : "\(window) (Claude/GPT)",
                                      percent: (1 - left) * 100,
                                      resets: iso.date(from: b["reset_time"] as? String ?? "") ?? Date(timeIntervalSince1970: 0)))
        }
    }
    // La fenêtre de 5 h d'abord : c'est elle qu'affiche la jauge de la barre.
    state.quotas.sort { ($0.label.contains("(") ? 1 : 0, $0.label) < ($1.label.contains("(") ? 1 : 0, $1.label) }
    if state.quotas.contains(where: { $0.label.contains("(") }) {
        state.notes.append("(Claude/GPT) : ces modèles servis par Antigravity.")
    }
    return state
}

final class Accounts: ObservableObject {
    static let ids = ["gpt", "gemini"]
    @Published var states: [String: LinkState] = [:]
    private var lastRead: [String: Date] = [:]
    private let queue = [ "gpt": DispatchQueue(label: "vigie.gpt"), "gemini": DispatchQueue(label: "vigie.gemini") ]

    init() {
        for id in Self.ids {
            let linked = UserDefaults.standard.bool(forKey: "link." + id)
            states[id] = LinkState(linked: linked, message: linked ? "Lecture du compte…" : "Non lié")
        }
    }

    func link(_ id: String) {
        UserDefaults.standard.set(true, forKey: "link." + id)
        states[id]?.linked = true
        fetch(id, signIn: true)
    }

    /// Arrête la lecture par Vigie sans déconnecter Codex ni Antigravity.
    func unlink(_ id: String) {
        UserDefaults.standard.set(false, forKey: "link." + id)
        states[id] = LinkState()
        lastRead[id] = nil
    }

    func refreshIfStale(maxAge: TimeInterval = 300) {
        for id in Self.ids where states[id]?.linked == true && states[id]?.busy != true {
            if Date().timeIntervalSince(lastRead[id] ?? .distantPast) > maxAge { fetch(id, signIn: false) }
        }
    }

    /// Google ne permet la connexion que depuis l'outil lui-même : on l'ouvre dans le Terminal.
    func openGeminiSignIn() {
        let script = FileManager.default.temporaryDirectory.appendingPathComponent("vigie-connexion-gemini.command")
        try? "#!/bin/sh\nexec \"$HOME/.gemini/bin/agy\"\n".write(to: script, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
        NSWorkspace.shared.open(script)
    }

    private func fetch(_ id: String, signIn: Bool) {
        states[id]?.busy = true
        states[id]?.message = signIn && id == "gpt" ? "Connexion… terminez dans le navigateur si une page s’ouvre." : "Lecture du compte…"
        lastRead[id] = Date()
        queue[id]?.async {
            var result: LinkState
            do { result = try id == "gpt" ? readGPT(signIn: signIn) : readGemini() }
            catch {
                result = LinkState(linked: true, message: (error as? LinkError)?.text ?? error.localizedDescription)
            }
            DispatchQueue.main.async {
                guard self.states[id]?.linked == true else { return }
                self.states[id] = result
            }
        }
    }

    /// Ajoute les quotas en direct au relevé local.
    func apply(to providers: inout [Provider]) {
        for i in providers.indices {
            guard let s = states[providers[i].id], s.linked, s.ok, !s.quotas.isEmpty else { continue }
            providers[i].quotas = s.quotas
            providers[i].quotaAsOf = s.asOf
            providers[i].notes.removeAll { $0.contains("quotas non lisibles") }
            providers[i].notes = s.notes + providers[i].notes
        }
    }
}

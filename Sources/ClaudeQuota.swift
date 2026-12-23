// Quota Claude : l'application Claude garde en cache la réponse de sa page « Utilisation ».
// On ne lit que cette réponse-là (des pourcentages et des dates), aucun cookie ni jeton.
// Le format n'est pas documenté : en cas de doute, rien n'est affiché.
import Foundation

final class ClaudeQuota {
    private let dir = FileManager.default.homeDirectoryForCurrentUser.path
        + "/Library/Application Support/Claude/Cache.noindex/Cache_Data"
    private var candidates: [String: Date] = [:]
    private var lastScan = Date.distantPast
    private var cached: (file: String, date: Date, quotas: [Quota])?

    func read() -> (date: Date, quotas: [Quota])? {
        if Date().timeIntervalSince(lastScan) > 20 { scan() }
        for (file, date) in candidates.sorted(by: { $0.value > $1.value }).prefix(3) {
            if let c = cached, c.file == file, c.date == date { return (c.date, c.quotas) }
            if let quotas = parse(file) {
                cached = (file, date, quotas)
                return (date, quotas)
            }
        }
        return nil
    }

    private func scan() {
        let since = lastScan.addingTimeInterval(-5)
        lastScan = Date()
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: URL(fileURLWithPath: dir), includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
        for url in items where url.lastPathComponent.hasSuffix("_0") {
            guard let date = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                  date > since || candidates[url.path] != nil,
                  let handle = try? FileHandle(forReadingFrom: url) else { continue }
            let head = (try? handle.read(upToCount: 400)) ?? Data()
            try? handle.close()
            let text = String(decoding: head, as: UTF8.self)
            if text.contains("https://claude.ai/api/organizations/") && text.contains("/usage?") {
                candidates[url.path] = date
            } else {
                candidates[url.path] = nil
            }
        }
        candidates = candidates.filter { FileManager.default.fileExists(atPath: $0.key) }
    }

    private func parse(_ file: String) -> [Quota]? {
        guard let data = FileManager.default.contents(atPath: file), data.count > 24 else { return nil }
        // Entrée de cache Chromium : en-tête de 24 octets, clé, corps, marque de fin.
        let keyLength = data.subdata(in: 12..<16).withUnsafeBytes { Int($0.loadUnaligned(as: UInt32.self)) }
        let start = 24 + keyLength
        let endMark = Data([0xd8, 0x41, 0x0d, 0x97, 0x45, 0x6f, 0xfa, 0xf4])
        guard keyLength >= 0, start < data.count,
              let end = data.range(of: endMark, in: start..<data.count)?.lowerBound else { return nil }
        var body = data.subdata(in: start..<end)
        if body.starts(with: [0x28, 0xb5, 0x2f, 0xfd]) {
            guard let plain = unzstd(body) else { return nil }
            body = plain
        }
        guard let root = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] else { return nil }
        let iso = ISO8601DateFormatter()
        var quotas: [Quota] = []
        for (key, label) in [("five_hour", "5 heures"), ("seven_day", "Semaine"),
                             ("seven_day_opus", "Semaine Opus"), ("seven_day_sonnet", "Semaine Sonnet")] {
            guard let w = root[key] as? [String: Any], let used = (w["utilization"] as? NSNumber)?.doubleValue else { continue }
            let text = (w["resets_at"] as? String ?? "").replacingOccurrences(of: #"\.\d+"#, with: "", options: .regularExpression)
            quotas.append(Quota(id: "claude-" + key, label: label, percent: used,
                                resets: iso.date(from: text) ?? Date(timeIntervalSince1970: 0)))
        }
        return quotas.isEmpty ? nil : quotas
    }

    private func unzstd(_ input: Data) -> Data? {
        guard let tool = ["/opt/homebrew/bin/zstd", "/usr/local/bin/zstd"].first(where: { FileManager.default.isExecutableFile(atPath: $0) })
        else { return nil }
        let process = Process(), stdin = Pipe(), stdout = Pipe()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = ["-d", "-c", "-q"]
        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        // La réponse fait quelques kilo-octets : elle tient dans le tampon du tube.
        try? stdin.fileHandleForWriting.write(contentsOf: input)
        try? stdin.fileHandleForWriting.close()
        let output = stdout.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return process.terminationStatus == 0 ? output : nil
    }
}

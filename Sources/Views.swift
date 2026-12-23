import SwiftUI

extension Status {
    var color: Color {
        switch self {
        case .inactive: return Color(nsColor: .systemGray)
        case .done: return Color(nsColor: .systemGreen)
        case .running: return Color(nsColor: .systemBlue)
        case .problem: return Color(nsColor: .systemRed)
        case .waiting: return Color(nsColor: .systemOrange)
        }
    }
    // Chaque état a aussi sa forme : la couleur n'est jamais le seul repère.
    var symbol: String {
        switch self {
        case .inactive: return "moon.circle.fill"
        case .done: return "checkmark.circle.fill"
        case .running: return "arrow.triangle.2.circlepath.circle.fill"
        case .problem: return "exclamationmark.triangle.fill"
        case .waiting: return "hand.raised.circle.fill"
        }
    }
}

final class Store: ObservableObject {
    @Published var providers: [Provider] = []
    @Published var refreshing = false
    var refresh: () -> Void = {}
    @Published var expanded = UserDefaults.standard.bool(forKey: "expanded") { didSet { UserDefaults.standard.set(expanded, forKey: "expanded") } }
    @Published var collapsed = UserDefaults.standard.bool(forKey: "collapsed") { didSet { UserDefaults.standard.set(collapsed, forKey: "collapsed") } }
    @Published var selected = { let s = UserDefaults.standard.string(forKey: "selected") ?? "claude"; return ["codex", "chatgpt"].contains(s) ? "gpt" : s }() { didSet { UserDefaults.standard.set(selected, forKey: "selected") } }
}

private struct StatusIcon: View {
    let status: Status
    var size: CGFloat = 13
    var body: some View {
        Image(systemName: status.symbol)
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(status.color)
            .accessibilityLabel(status.label)
    }
}

private struct BarButton: View {
    let symbol: String, label: String
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 11, weight: .bold))
                .frame(width: 22, height: 26)
                .background(Color.primary.opacity(hover ? 0.1 : 0), in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { hover = $0 }.help(label).accessibilityLabel(label)
    }
}

private func summary(_ p: Provider) -> String {
    for s in [Status.waiting, .running, .problem] where p.count(s) > 0 {
        return p.count(s) > 1 ? "\(p.count(s)) \(s.label.lowercased())" : s.label
    }
    if p.status == .done { return "Terminé" }
    return p.appOpen ? "Au repos" : "Fermé"
}

private func expired(_ q: Quota) -> Bool { q.resets.timeIntervalSince1970 > 0 && q.resets < Date() }
private func remaining(_ q: Quota) -> Int { max(0, 100 - Int(q.percent.rounded())) }
/// La fenêtre la plus entamée, hors modèles tiers d'Antigravity.
private func tightest(_ p: Provider) -> Quota? {
    p.quotas.filter { !expired($0) && !$0.label.contains("(") }.max { $0.percent < $1.percent }
}
private func metric(_ p: Provider) -> String? {
    tightest(p).map { "\($0.label) : \(remaining($0)) % restant" }
}

private func quotaColor(_ percent: Double) -> Color {
    percent >= 90 ? Status.problem.color : percent >= 75 ? Status.waiting.color : Color.accentColor
}

private final class DragView: NSView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
}
private struct DragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { DragView() }
    func updateNSView(_ view: NSView, context: Context) {}
}
private struct Grip: View {
    var height: CGFloat = 28
    var body: some View {
        VStack(spacing: 3) {
            ForEach(0..<3, id: \.self) { _ in
                HStack(spacing: 3) { ForEach(0..<2, id: \.self) { _ in Circle().frame(width: 2.5, height: 2.5) } }
            }
        }
        .foregroundStyle(.secondary)
        .frame(width: 16, height: height)
        .overlay(DragArea())
        .help("Faire glisser pour déplacer")
        .accessibilityLabel("Poignée de déplacement")
    }
}

private struct AccountRow: View {
    let id: String, name: String, via: String
    @ObservedObject var accounts: Accounts
    var body: some View {
        let s = accounts.states[id] ?? LinkState()
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Image(systemName: s.ok ? "checkmark.circle.fill" : s.linked ? "exclamationmark.triangle.fill" : "circle.dashed")
                    .foregroundStyle(s.ok ? Status.done.color : s.linked ? Status.waiting.color : Color.secondary)
                Text(name).font(.system(size: 12, weight: .semibold))
                Spacer()
                if s.busy { ProgressView().controlSize(.small) }
                if !s.linked {
                    Button("Lier") { accounts.link(id) }
                } else {
                    if !s.ok && !s.busy {
                        Button("Se connecter") { if id == "gemini" { accounts.openGeminiSignIn() } else { accounts.link(id) } }
                        if id == "gemini" { Button("Réessayer") { accounts.link(id) } }
                    }
                    Button("Délier") { accounts.unlink(id) }
                }
            }
            .controlSize(.small)
            Text(s.message).font(.system(size: 11)).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            Text(via).font(.system(size: 10)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct Settings: View {
    @ObservedObject var accounts: Accounts
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Comptes liés").font(.system(size: 13, weight: .semibold))
            AccountRow(id: "gpt", name: "GPT", via: "Quotas en direct via Codex, qui interroge OpenAI. La connexion se fait dans votre navigateur.", accounts: accounts)
            Divider()
            AccountRow(id: "gemini", name: "Gemini", via: "Quotas en direct via l’outil Antigravity, qui interroge Google.", accounts: accounts)
            Divider()
            Text("Vigie ne voit ni votre mot de passe ni vos jetons d’accès. « Délier » arrête la lecture sans vous déconnecter ailleurs.")
                .font(.system(size: 10)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 8).padding(.bottom, 6)
    }
}

private struct Segment: View {
    let p: Provider
    let active: Bool
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                StatusIcon(status: p.status, size: 14)
                Text(p.name).font(.system(size: 12, weight: .semibold)).lineLimit(1).fixedSize()
                    // Jauge de quota encore valide : un trait coloré sous le nom.
                    .overlay(alignment: .bottomLeading) {
                        if let q = tightest(p) {
                            GeometryReader { g in
                                Capsule().fill(quotaColor(q.percent)).frame(width: max(3, g.size.width * CGFloat(remaining(q)) / 100))
                            }
                            .frame(height: 2).offset(y: 4)
                        }
                    }
            }
            .padding(.horizontal, 7).frame(height: 28)
            .background(Color.primary.opacity(active ? 0.12 : hover ? 0.07 : 0), in: RoundedRectangle(cornerRadius: 9))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { hover = $0 }
        .help([p.name, summary(p), metric(p)].compactMap { $0 }.joined(separator: " · "))
        .accessibilityLabel("\(p.name), \(summary(p)). Afficher le détail")
    }
}

private struct TaskRow: View {
    let task: Task_
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            StatusIcon(status: task.status)
            VStack(alignment: .leading, spacing: 1) {
                Text(task.title).font(.system(size: 12, weight: .medium)).lineLimit(1).truncationMode(.tail)
                Text("\(task.status.label) · \(task.detail)").font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            Text(Fmt.ago(task.date)).font(.system(size: 10)).monospacedDigit().foregroundStyle(.secondary)
        }
        .padding(.vertical, 3)
        .help(task.title)
        .accessibilityElement(children: .combine)
    }
}

private struct QuotaRow: View {
    let q: Quota
    var body: some View {
        let gone = expired(q)
        let unused = q.percent < 0.5 && q.label.hasPrefix("5")
        HStack(spacing: 8) {
            Text(q.label).lineLimit(1).minimumScaleFactor(0.8).frame(width: 112, alignment: .leading)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.1))
                    Capsule().fill(quotaColor(q.percent)).frame(width: gone ? 0 : g.size.width * CGFloat(remaining(q)) / 100)
                }
            }.frame(height: 6)
            VStack(alignment: .trailing, spacing: 0) {
                Text(gone ? "à actualiser" : "\(remaining(q)) % restant").fontWeight(.semibold)
                if !gone && !unused && q.resets.timeIntervalSinceNow > 0 {
                    Text(q.resets.timeIntervalSinceNow < 86400 ? "dans \(Fmt.until(q.resets))" : "le \(Fmt.day(q.resets))")
                        .font(.system(size: 9)).foregroundStyle(.secondary)
                }
            }
            .monospacedDigit().frame(width: 110, alignment: .trailing)
        }
        .font(.system(size: 11))
        .accessibilityElement(children: .combine)
    }
}

private struct UsageBlock: View {
    let p: Provider
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Jetons consommés par les agents sur ce Mac").font(.system(size: 10)).foregroundStyle(.secondary)
            HStack(alignment: .bottom, spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    line("Aujourd’hui", p.today)
                    line("7 derniers jours", p.week)
                }
                Spacer(minLength: 0)
                let top = max(1, p.daily.max() ?? 1)
                HStack(alignment: .bottom, spacing: 3) {
                    ForEach(Array(p.daily.enumerated()), id: \.offset) { i, v in
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(i == 6 ? Color.accentColor : Color.primary.opacity(0.28))
                            .frame(width: 8, height: max(2, 28 * CGFloat(v) / CGFloat(top)))
                            .help("\(i == 6 ? "Aujourd’hui" : "Il y a \(6 - i) j") : \(Fmt.tokens(v)) jetons hors cache")
                    }
                }
                .frame(height: 28, alignment: .bottom)
                .accessibilityLabel("Jetons par jour sur 7 jours")
            }
            if !p.models.isEmpty {
                Text(p.models.sorted { $0.value > $1.value }.prefix(4).map { "\($0.key) \(Fmt.tokens($0.value))" }.joined(separator: "  ·  "))
                    .font(.system(size: 10)).monospacedDigit().foregroundStyle(.secondary).lineLimit(2)
            }
        }
    }
    private func line(_ label: String, _ u: Usage) -> some View {
        HStack(spacing: 6) {
            Text(label).frame(width: 96, alignment: .leading)
            Text(Fmt.tokens(u.fresh)).fontWeight(.semibold).frame(width: 46, alignment: .trailing)
            Text("+ \(Fmt.tokens(u.cached)) en cache").foregroundStyle(.secondary)
        }
        .font(.system(size: 11)).monospacedDigit()
    }
}

private struct Detail: View {
    let p: Provider
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if p.tasks.isEmpty {
                Text("Aucune tâche récente.")
                    .font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(spacing: 0) { ForEach(p.tasks.prefix(6)) { TaskRow(task: $0) } }
            }
            if !p.quotas.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(p.quotas) { QuotaRow(q: $0) }
                    if let d = p.quotaAsOf {
                        Text("Relevé du \(Fmt.day(d))").font(.system(size: 10)).foregroundStyle(.secondary)
                    }
                }
            }
            if p.week.fresh > 0 { Divider(); UsageBlock(p: p) }
            if !p.notes.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(p.notes, id: \.self) { Text($0).fixedSize(horizontal: false, vertical: true) }
                }
                .font(.system(size: 10)).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 8).padding(.bottom, 6)
    }
}

private struct Legend: View {
    var body: some View {
        HStack(spacing: 10) {
            ForEach([Status.running, .waiting, .done, .problem, .inactive], id: \.self) { s in
                HStack(spacing: 3) { StatusIcon(status: s, size: 10); Text(s.label) }
            }
        }
        .font(.system(size: 10)).foregroundStyle(.secondary)
        .frame(maxWidth: .infinity)
    }
}

struct RootView: View {
    @ObservedObject var store: Store
    @ObservedObject var accounts: Accounts
    var onSize: (CGSize) -> Void
    @Environment(\.accessibilityReduceTransparency) private var opaque

    var body: some View {
        content
            .background {
                let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
                ZStack {
                    if opaque { shape.fill(Color(nsColor: .windowBackgroundColor)) }
                    else { shape.fill(.regularMaterial) }
                    shape.strokeBorder(Color.primary.opacity(0.12))
                }
            }
            .fixedSize()
            .background(GeometryReader { g in
                Color.clear
                    .onAppear { onSize(g.size) }
                    .onChange(of: g.size) { _, s in onSize(s) }
            })
    }

    @ViewBuilder private var content: some View {
        if store.collapsed {
            HStack(spacing: 0) {
            Grip(height: 24).padding(.leading, 2)
            Button { store.collapsed = false } label: {
                HStack(spacing: 5) {
                    ForEach(store.providers) { StatusIcon(status: $0.status, size: 14).help("\($0.name) : \(summary($0))") }
                }
                .padding(.horizontal, 8).frame(height: 24).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Rouvrir la barre. " + store.providers.map { "\($0.name) \(summary($0))" }.joined(separator: ", "))
            }
        } else {
            VStack(spacing: 6) {
                HStack(spacing: 2) {
                    Grip()
                    ForEach(store.providers) { p in
                        Segment(p: p, active: store.expanded && store.selected == p.id) {
                            if store.expanded && store.selected == p.id { store.expanded = false }
                            else { store.selected = p.id; store.expanded = true }
                        }
                    }
                    if store.providers.isEmpty { Text("Lecture des journaux…").font(.system(size: 12)).padding(.horizontal, 12).frame(height: 28) }
                    if store.expanded { Spacer(minLength: 4) }
                    if store.refreshing || accounts.states.values.contains(where: \.busy) {
                        ProgressView().controlSize(.small).scaleEffect(0.8).frame(width: 22, height: 26)
                            .help("Rafraîchissement en cours").accessibilityLabel("Rafraîchissement en cours")
                    } else {
                        BarButton(symbol: "arrow.clockwise", label: "Rafraîchir") { store.refresh() }
                    }
                    BarButton(symbol: "gearshape", label: "Configurer les comptes") {
                        if store.expanded && store.selected == "config" { store.expanded = false }
                        else { store.selected = "config"; store.expanded = true; accounts.refreshIfStale(maxAge: 30) }
                    }
                    BarButton(symbol: store.expanded ? "chevron.up" : "chevron.down", label: store.expanded ? "Masquer le détail" : "Afficher le détail") {
                        if !store.expanded && store.selected == "config" { store.selected = "claude" }
                        store.expanded.toggle()
                    }
                    BarButton(symbol: "minus", label: "Réduire la barre") { store.collapsed = true }
                }
                if store.expanded && store.selected == "config" {
                    Divider()
                    Settings(accounts: accounts)
                } else if store.expanded, let p = store.providers.first(where: { $0.id == store.selected }) {
                    Divider()
                    Detail(p: p)
                    Divider()
                    Legend().padding(.bottom, 2)
                }
            }
            .padding(4)
            .frame(width: store.expanded ? 420 : nil)
        }
    }
}

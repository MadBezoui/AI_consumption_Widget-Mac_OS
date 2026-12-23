// Données entièrement fictives pour le mode `--demo` (captures d'écran, essais de l'interface).
import Foundation

enum Demo {
    static func providers() -> [Provider] {
        let now = Date()
        func ago(_ minutes: Double) -> Date { now.addingTimeInterval(-minutes * 60) }
        func inHours(_ h: Double) -> Date { now.addingTimeInterval(h * 3600 + 30) }
        func task(_ title: String, _ detail: String, _ status: Status, _ minutes: Double) -> Task_ {
            Task_(id: title, title: title, detail: detail, status: status, date: ago(minutes))
        }
        var claude = Provider(id: "claude", name: "Claude", appOpen: true)
        claude.tasks = [
            task("Ajouter les tests du module de paiement", "boutique-demo", .waiting, 1),
            task("Refactoriser l’API des commandes", "boutique-demo", .running, 0),
            task("Corriger le calcul des taxes", "facturation-demo", .done, 12),
            task("Rédiger la documentation", "docs-demo", .inactive, 190),
        ]
        claude.quotas = [Quota(id: "a", label: "5 heures", percent: 38, resets: inHours(2.6)),
                         Quota(id: "b", label: "Semaine", percent: 81, resets: inHours(52))]
        claude.quotaAsOf = now
        claude.today = Usage(fresh: 412_000, cached: 6_300_000)
        claude.week = Usage(fresh: 2_150_000, cached: 31_000_000)
        claude.daily = [180_000, 340_000, 95_000, 510_000, 260_000, 353_000, 412_000]
        claude.models = ["sonnet": 1_480_000, "opus": 670_000]
        claude.notes = ["Conversations claude.ai (chat) : non suivies."]

        var gpt = Provider(id: "gpt", name: "GPT", appOpen: true)
        gpt.tasks = [
            task("Analyser le jeu de données d’exemple", "analyse-demo", .running, 0),
            task("Préparer la présentation", "slides-demo", .done, 22),
        ]
        gpt.quotas = [Quota(id: "c", label: "5 heures", percent: 54, resets: inHours(3.2)),
                      Quota(id: "d", label: "Semaine", percent: 27, resets: inHours(110))]
        gpt.quotaAsOf = now
        gpt.notes = ["Conversations du chat ChatGPT : non suivies."]

        var gemini = Provider(id: "gemini", name: "Gemini", appOpen: true)
        gemini.tasks = [
            task("Générer les icônes du site", "site-demo · 42 étapes", .done, 8),
            task("Explorer une bibliothèque", "essais-demo · 17 étapes", .inactive, 1500),
        ]
        gemini.quotas = [Quota(id: "e", label: "5 heures", percent: 9, resets: inHours(4.1)),
                         Quota(id: "f", label: "Semaine", percent: 93, resets: inHours(30))]
        gemini.quotaAsOf = now
        gemini.notes = ["Gemini web et mobile : non suivis."]
        return [claude, gpt, gemini]
    }
}

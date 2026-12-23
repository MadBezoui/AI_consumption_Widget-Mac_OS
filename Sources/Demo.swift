// Entirely fictional data for `--demo` mode (screenshots, UI trials).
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
            task("Add tests for the payment module", "shop-demo", .waiting, 1),
            task("Refactor the orders API", "shop-demo", .running, 0),
            task("Fix the tax calculation", "billing-demo", .done, 12),
            task("Write the documentation", "docs-demo", .inactive, 190),
        ]
        claude.quotas = [Quota(id: "a", label: "5 hours", percent: 38, resets: inHours(2.6)),
                         Quota(id: "b", label: "Week", percent: 81, resets: inHours(52))]
        claude.quotaAsOf = now
        claude.today = Usage(fresh: 412_000, cached: 6_300_000)
        claude.week = Usage(fresh: 2_150_000, cached: 31_000_000)
        claude.daily = [180_000, 340_000, 95_000, 510_000, 260_000, 353_000, 412_000]
        claude.models = ["sonnet": 1_480_000, "opus": 670_000]
        claude.notes = ["claude.ai chat conversations are not tracked."]

        var gpt = Provider(id: "gpt", name: "GPT", appOpen: true)
        gpt.tasks = [
            task("Analyse the sample dataset", "analysis-demo", .running, 0),
            task("Prepare the slide deck", "slides-demo", .done, 22),
        ]
        gpt.quotas = [Quota(id: "c", label: "5 hours", percent: 54, resets: inHours(3.2)),
                      Quota(id: "d", label: "Week", percent: 27, resets: inHours(110))]
        gpt.quotaAsOf = now
        gpt.notes = ["ChatGPT chat conversations are not tracked."]

        var gemini = Provider(id: "gemini", name: "Gemini", appOpen: true)
        gemini.tasks = [
            task("Generate the site icons", "site-demo · 42 steps", .done, 8),
            task("Explore a library", "sandbox-demo · 17 steps", .inactive, 1500),
        ]
        gemini.quotas = [Quota(id: "e", label: "5 hours", percent: 9, resets: inHours(4.1)),
                         Quota(id: "f", label: "Week", percent: 93, resets: inHours(30))]
        gemini.quotaAsOf = now
        gemini.notes = ["Gemini on the web and mobile is not tracked."]
        return [claude, gpt, gemini]
    }
}

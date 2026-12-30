import os
import SwiftUI

private let backgroundSpendLogger = Logger(subsystem: "com.foreverlm", category: "BackgroundAISpend")

/// AI Usage › Spending: the daily cap on background AI, as a row
/// in the Spending card. Off unless the learner sets an amount; covers calls paid
/// by their own OpenRouter key as well as the balance.
/// `set_app_setting` `billing.background_daily_cap_usd` writes the same
/// preference.
struct BackgroundAIDailyCapRow: View {
    @State private var capUSD: Double? = BackgroundAIDailyCap.capUSD()
    @State private var spentTodayUSD: Double?

    var body: some View {
        HStack(alignment: .center, spacing: 20) {
            VStack(alignment: .leading, spacing: 3) {
                Text(isReached ? "Daily background limit reached" : "Daily background limit")
                    .font(.subheadline.weight(.medium))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            TextField(
                "Off",
                value: $capUSD,
                format: .currency(code: "USD").precision(.fractionLength(2))
            )
            .multilineTextAlignment(.trailing)
            .frame(width: 96)
            .onSubmit { save() }
            .onChange(of: capUSD) { _, _ in save() }
        }
        .task { await loadSpentToday() }
        .onReceive(NotificationCenter.default.publisher(for: BackgroundAIDailyCap.didChange)) { _ in
            let stored = BackgroundAIDailyCap.capUSD()
            if stored != capUSD { capUSD = stored }
        }
    }

    private var isReached: Bool {
        guard let capUSD, let spentTodayUSD else { return false }
        return spentTodayUSD >= capUSD
    }

    private var detail: String {
        let spent = spentTodayUSD.map {
            $0.formatted(.currency(code: "USD").precision(.fractionLength(2)))
        } ?? "—"
        return "Clean-up, Listen preparation and other background work, API key included · \(spent) today"
    }

    private func save() {
        let current = BackgroundAIDailyCap.capUSD()
        let next = capUSD.flatMap { $0 > 0 ? min($0, BackgroundAIDailyCap.maximumUSD) : nil }
        guard current != next else { return }
        BackgroundAIDailyCap.setCapUSD(next)
        if capUSD != next { capUSD = next }
    }

    private func loadSpentToday() async {
        let day = BackgroundAIDailyCap.localDay(containing: Date())
        do {
            spentTodayUSD = try await StorageService().backgroundAISpendUSD(from: day.start, to: day.end)
        } catch {
            backgroundSpendLogger.error("Reading today's background spend failed: \(error.localizedDescription, privacy: .public)")
            spentTodayUSD = nil
        }
    }
}

/// AI Usage › Spending: the monthly limits on Claude, one row each.
/// `set_app_setting` `billing.claude_limits` writes the same preference.
struct ClaudeSpendLimitRows: View {
    @State private var limits = ClaudeSpendGuard.shared.settings.limits
    @State private var isPaused = ClaudeSpendGuard.shared.settings.isPaused
    @State private var statuses: [ClaudeSpendGuard.Status]?
    @State private var hasRead = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            BillingRow(title: isPaused && !limits.isEmpty ? "Claude is paused" : "Claude limits", detail: detail, isWarning: isPaused && !limits.isEmpty) {
                if isPaused, !limits.isEmpty {
                    Button("Use Claude Again") { ClaudeSpendGuard.setPaused(false) }
                }
                Button("Add Limit") { save(limits + [ClaudeSpendLimit(usd: 40, renewalDay: 1)].compactMap { $0 }) }
                    .accessibilityIdentifier("aiUsage.addClaudeLimit")
            }
            ForEach(limits.indices, id: \.self) { index in
                BillingRowDivider()
                row(index)
            }
        }
        .task(id: limits) {
            await ClaudeSpendGuard.shared.refresh()
            statuses = ClaudeSpendGuard.shared.status()
            hasRead = true
        }
        .onReceive(NotificationCenter.default.publisher(for: ClaudeSpendGuard.didChange).receive(on: DispatchQueue.main)) { _ in
            let stored = ClaudeSpendGuard.shared.settings
            if stored.limits != limits { limits = stored.limits }
            isPaused = stored.isPaused
        }
    }

    private var detail: String {
        if isPaused, !limits.isEmpty {
            return "OpenRouter charged its own credits for a Claude answer. Set your Anthropic key's shared capacity fallback there to never, then use Claude again."
        }
        return limits.isEmpty
            ? "Off. A monthly limit on what Claude may cost on your Anthropic keys"
            : "Every Claude answer counts against each limit, since OpenRouter doesn't say which key paid. Use of your keys outside ForeverLM isn't counted unless it goes through the same OpenRouter key."
    }

    private func row(_ index: Int) -> some View {
        let status = statuses?.first { $0.limit == limits[index] }
        let isReached = status.map { $0.spentUSD >= $0.limit.usd } ?? false
        return BillingRow(
            title: isReached ? "Monthly limit reached" : "Monthly limit",
            detail: status.map { "\(ClaudeSpendGuard.dollars($0.spentUSD)) used · renews \(ClaudeSpendGuard.day($0.period.end))" }
                ?? (hasRead ? "OpenRouter couldn't say what Claude has cost, so Claude waits" : "Checking what Claude has cost"),
            isWarning: isReached || (hasRead && status == nil)
        ) {
            TextField("Amount", value: Binding(
                get: { limits[index].usd },
                set: { replace(index, ClaudeSpendLimit(usd: $0, renewalDay: limits[index].renewalDay)) }
            ), format: .currency(code: "USD").precision(.fractionLength(0...2)))
                .multilineTextAlignment(.trailing)
                .frame(width: 80)
            Picker("Renews on day", selection: Binding(
                get: { limits[index].renewalDay },
                set: { replace(index, ClaudeSpendLimit(usd: limits[index].usd, renewalDay: $0)) }
            )) {
                ForEach(1...31, id: \.self) { Text("Day \($0)").tag($0) }
            }
            .labelsHidden()
            .fixedSize()
            Button("Remove Limit", systemImage: "minus.circle") {
                var kept = limits
                kept.remove(at: index)
                save(kept)
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .help("Remove this limit")
        }
    }

    private func replace(_ index: Int, _ limit: ClaudeSpendLimit?) {
        guard let limit, limits.indices.contains(index), limits[index] != limit else { return }
        var changed = limits
        changed[index] = limit
        save(changed)
    }

    private func save(_ next: [ClaudeSpendLimit]) {
        limits = next
        ClaudeSpendGuard.setLimits(next)
    }
}

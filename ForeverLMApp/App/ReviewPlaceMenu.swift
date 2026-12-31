import AppKit
import SwiftUI

extension ReviewPlace {
    /// Opens a new chat there with `prompt` typed in: in the app when this Mac has it, else on its
    /// website. Only ever on the learner's click.
    @MainActor
    func open(prompt: String) {
        let links = self.addresses(prompt: prompt)
        let installed = links.first { $0.scheme != "https" && NSWorkspace.shared.urlForApplication(toOpen: $0) != nil }
        guard let address = installed ?? links.last else { return }
        NSWorkspace.shared.open(address)
    }
}

/// "Review in ForeverLM": where a review is done, chosen beside the button that starts one. The
/// choice is one for every review on this Mac.
struct ReviewPlaceMenu: View {
    let identifier: String

    @AppStorage(Prefs.Planner.reviewPlace) private var stored: String?

    var body: some View {
        let place = stored.flatMap(ReviewPlace.init(rawValue:)) ?? .foreverlm
        Menu {
            Picker("Review in", selection: Binding(get: { place }, set: { stored = $0.rawValue })) {
                ForEach(ReviewPlace.allCases) { place in
                    Text(place.title).tag(place)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            Text("in \(place.title)")
                .zoomedSystemFont(size: 11, weight: .medium)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .foregroundStyle(.secondary)
        .help("Review in ForeverLM, or in a new chat of Claude or ChatGPT with the prompt filled in. Answers count in ForeverLM wherever you give them.")
        .accessibilityLabel("Review in \(place.title)")
        .accessibilityIdentifier(identifier)
    }
}

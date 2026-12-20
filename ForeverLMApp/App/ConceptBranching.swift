#if os(macOS)
import AppKit
import Foundation
import SwiftUI

// MARK: - A new concept card from part of another
//
// The product owner, 2026-12-19: "i should be able to dynamically click to
// generate new explanation visuals based on an existing one; let me maybe
// circle some stuff and then type". On an open concept card the header's
// Circle turns the page into a sheet to draw on: the learner loops what they
// mean (or nothing, for the whole card) and types what the new picture should
// show. The new card is drawn on the learner's chat model — they asked for
// it (`chat-requested-work-uses-chat-model`) — from the card as they saw it
// with their loops on it, its words, and the sources it explains; it is saved
// under Concepts as a close-up of the card it came from, so each shows the
// other under its picture (`ConceptLinkGraph`).
//
// What the iPhone shares with it — what was circled, the writing call, the
// new card's page and the script that draws the loops — is in
// `Shared/Models/ConceptBranchWriting.swift`; this file is the Mac's drawing,
// its composer and its strip of linked cards.

extension StorageService {
    /// The links each card keeps, by card id: only the cards that keep a
    /// concept.json with something in it.
    func conceptManifests(of artifactIDs: [String]) -> [String: ConceptCardManifest] {
        var manifests: [String: ConceptCardManifest] = [:]
        for id in artifactIDs {
            guard let data = try? readLocalSiteFile(artifactID: id, path: ConceptCardManifest.fileName),
                  let manifest = ConceptCardManifest.decoded(data), !manifest.isEmpty else { continue }
            manifests[id] = manifest
        }
        return manifests
    }
}

// MARK: - Drawing in the background

/// The new cards being drawn, listed in the strip's work icon with a Cancel,
/// as an explainer being drawn is.
@MainActor
final class ConceptBranchCoordinator: ObservableObject {
    static let shared = ConceptBranchCoordinator()

    struct Drawing: Identifiable, Equatable {
        let id: String
        /// What was asked, cut short: the work list's line.
        let title: String
    }

    @Published private(set) var drawings: [Drawing] = []
    private var tasks: [String: Task<Void, Never>] = [:]

    func cancel(_ id: String) {
        tasks[id]?.cancel()
    }

    /// Draw a new card from `card`: what the learner asked, with what they
    /// circled. Returns at once; the card opens beside the learner when it
    /// is ready, if they are still on the card it came from.
    func draw(
        from card: ArtifactRecord,
        ask rawAsk: String,
        circle: ConceptCircle?,
        in vm: StudioViewModel,
        windowState: StudioWindowState
    ) {
        let ask = rawAsk.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !ask.isEmpty else { return }
        let id = UUID().uuidString
        let short = ask.count > 60 ? String(ask.prefix(57)) + "…" : ask
        drawings.append(Drawing(id: id, title: short))
        tasks[id] = Task {
            await self.run(id: id, card: card, ask: ask, circle: circle, vm: vm, windowState: windowState)
        }
    }

    private func run(
        id: String,
        card: ArtifactRecord,
        ask: String,
        circle: ConceptCircle?,
        vm: StudioViewModel,
        windowState: StudioWindowState
    ) async {
        defer {
            tasks[id] = nil
            drawings.removeAll { $0.id == id }
        }
        do {
            guard let config = KeychainService.resolveConfig(for: .chat) else {
                throw ExplainLaterError.noModel
            }
            let cardText = (try? await vm.storage.artifactMarkdown(card.id).markdown) ?? ""
            let query = ([ask, circle?.text ?? ""] + (circle?.parts.flatMap { [$0.question, $0.text] } ?? [])).joined(separator: " ")
            let sources = await Self.sourceExcerpts(card.sourceIDs, about: query, storage: vm.storage)
            // The card as the learner saw it goes along to a model that reads
            // pictures; one known not to gets the words alone.
            let picture = KeychainService.modelSupportsVision(provider: config.provider, model: config.model) == false
                ? nil : circle?.picture
            let user = ConceptBranchWriting.userMessage(
                cardTitle: card.title,
                cardText: cardText,
                ask: ask,
                circle: circle,
                hasPicture: picture != nil,
                sources: sources
            )
            let response = try await AIUsageAttribution.withWorkflow {
                try await AIService().call(
                    config: config,
                    system: ConceptBranchWriting.systemPrompt,
                    user: user,
                    maxTokens: ConceptBranchWriting.maxTokens,
                    temperature: ConceptBranchWriting.temperature,
                    imageJPEGData: picture,
                    allowsResponseCache: false,
                    validateResponse: { response in _ = try ConceptBranchWriting.card(in: response, fallbackTitle: ask) },
                    sourceTitle: card.title,
                    subjectID: card.id,
                    subjectType: "concept_card"
                )
            }
            try Task.checkCancellation()
            let drawn = try ConceptBranchWriting.card(in: response, fallbackTitle: ask)
            let circledParts = (circle?.parts ?? []).map(\.id).filter { !$0.isEmpty }
            let answer = try await MCPDataStore().saveAnimation(
                animation: nil,
                title: drawn.title,
                description: ConceptBranchWriting.description(of: drawn, from: card.title, ask: ask),
                html: ConceptBranchWriting.page(for: drawn),
                files: nil,
                sources: card.sourceIDs,
                homeNotebookID: nil,
                notebookIDs: [],
                quizIntro: drawn.quizIntro.isEmpty ? nil : drawn.quizIntro,
                links: [["to": card.id, "relation": ConceptLink.Relation.closeUpOf.rawValue]],
                branch: ConceptCardManifest.Branch(card: card.id, ask: ask, parts: circledParts.isEmpty ? nil : circledParts)
            )
            guard let newID = ExplainLaterCoordinator.animationID(inSaveAnswer: answer) else {
                throw ExplainLaterError.notSaved
            }
            await vm.loadArtifacts()
            if windowState.linkedArtifactIDsOnScreen.contains(card.id) {
                vm.revealArtifact(newID, in: windowState)
                vm.showToast("Drew \u{201C}\(drawn.title)\u{201D}, a close-up of \u{201C}\(card.title)\u{201D}")
            } else {
                vm.showToast(
                    "Drew \u{201C}\(drawn.title)\u{201D} from \u{201C}\(card.title)\u{201D}",
                    action: StudioToastAction(title: "Open") { window in
                        vm.revealArtifact(newID, in: window ?? windowState)
                    }
                )
            }
        } catch {
            let stopped = error is CancellationError || Task.isCancelled
            vm.showToast(stopped
                ? "Stopped drawing the new card"
                : "Could not draw the new card: \(error.localizedDescription)")
        }
    }

    static func sourceExcerpts(_ sourceIDs: [String], about query: String, storage: StorageService) async -> [ConceptBranchWriting.SourceExcerpt] {
        var excerpts: [ConceptBranchWriting.SourceExcerpt] = []
        for id in sourceIDs.prefix(ConceptBranchWriting.sourceLimit) {
            guard let source = try? await storage.loadSourceWithoutContent(id),
                  let text = await storage.loadSourceContent(id),
                  !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            excerpts.append(ConceptBranchWriting.SourceExcerpt(
                title: source.title,
                text: ConceptBranchWriting.excerpt(of: text, about: query)
            ))
        }
        return excerpts
    }
}

// MARK: - The views

/// What the learner types while circling: a quiet composer over the bottom
/// of the card, as the chat's is.
struct ConceptBranchComposer: View {
    @Binding var ask: String
    let circle: ConceptCircle?
    let onClear: () -> Void
    let onSubmit: () -> Void
    let onCancel: () -> Void
    @FocusState private var isFocused: Bool

    private var hasLoops: Bool { (circle?.loopCount ?? 0) > 0 }
    private var canSubmit: Bool { !ask.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "lasso")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(hasLoops ? Color.orange : Color.secondary)
            TextField(hasLoops ? "What should the new card show?" : "Circle a part of the card, or just say what to draw", text: $ask)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .focused($isFocused)
                .onSubmit { if canSubmit { onSubmit() } }
                .onExitCommand(perform: onCancel)
                .accessibilityIdentifier("concept.circle.ask")
            if hasLoops {
                Button("Clear", action: onClear)
                    .font(.system(size: 12))
                    .buttonStyle(.hoverWash)
                    .help("Take away the loops")
            }
            Button(action: onSubmit) {
                Image(systemName: "arrow.up")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Color(nsColor: .textBackgroundColor))
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(canSubmit ? Color.primary : Color.secondary.opacity(0.35)))
            }
            .buttonStyle(.plain)
            .disabled(!canSubmit)
            .help("Draw the new card")
            .accessibilityLabel("Draw the new card")
            .accessibilityIdentifier("concept.circle.draw")
        }
        .padding(.leading, 14)
        .padding(.trailing, 7)
        .frame(height: 42)
        .frame(maxWidth: 580)
        .background(RoundedRectangle(cornerRadius: 21, style: .continuous).fill(.regularMaterial))
        .overlay(RoundedRectangle(cornerRadius: 21, style: .continuous).strokeBorder(Color.primary.opacity(0.1)))
        .shadow(color: .black.opacity(0.14), radius: 14, y: 5)
        .padding(.horizontal, 24)
        .padding(.bottom, 18)
        .onAppear { isFocused = true }
        // Drawing on the page takes the keyboard into it; each loop hands it
        // back, so the learner circles and types without a click between.
        .onChange(of: circle?.loopCount) { _, _ in isFocused = true }
    }
}

/// What an open card shows under its picture: its place among the cards
/// about the same source, with the card before and the card after one click
/// away, then the cards it is linked to, each with how it stands to this one.
struct ConceptLinkStrip: View {
    let neighbours: [ConceptNeighbour]
    /// Where the card stands in its source's cards; nil for a card that is
    /// the only one about its source.
    var place: ConceptOrder.Place? = nil
    /// The source those cards explain, by name.
    var sourceTitle: String? = nil
    let open: (String) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                if let place {
                    stepper(place)
                        .padding(.trailing, neighbours.isEmpty ? 0 : 8)
                }
                if !neighbours.isEmpty {
                    Text("Linked")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.tertiary)
                        .padding(.trailing, 2)
                }
                ForEach(neighbours) { neighbour in
                    Button {
                        open(neighbour.id)
                    } label: {
                        HStack(spacing: 5) {
                            Text(neighbour.label)
                                .foregroundStyle(.secondary)
                            Text(neighbour.title)
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                        }
                        .font(.system(size: 12))
                        .padding(.horizontal, 10)
                        .frame(height: 24)
                        .background(Capsule().fill(Color.primary.opacity(0.05)))
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.hoverWash(cornerRadius: 12, inset: 0))
                    .help(neighbour.why ?? "Open \u{201C}\(neighbour.title)\u{201D}")
                    .accessibilityIdentifier("concept.link.\(neighbour.id)")
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) { Divider().opacity(0.6) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Linked concept cards")
    }

    /// ‹ 2 of 4 ›: the card before, where this one stands, the card after.
    private func stepper(_ place: ConceptOrder.Place) -> some View {
        let about = sourceTitle.map { " about \u{201C}\($0)\u{201D}" } ?? ""
        return HStack(spacing: 2) {
            stepButton("chevron.left", to: place.previous, help: "Previous card\(about)", id: "concept.step.previous")
            Text("\(place.index + 1) of \(place.count)")
                .font(.system(size: 12))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .textSelection(.disabled)
                .padding(.horizontal, 4)
                .help(sourceTitle.map { "Card \(place.index + 1) of \(place.count) about \u{201C}\($0)\u{201D}" } ?? "")
            stepButton("chevron.right", to: place.next, help: "Next card\(about)", id: "concept.step.next")
        }
    }

    private func stepButton(_ systemImage: String, to cardID: String?, help: String, id: String) -> some View {
        Button {
            if let cardID { open(cardID) }
        } label: {
            Image(systemName: systemImage)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(cardID == nil ? Color.secondary.opacity(0.4) : Color.secondary)
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.hoverWash(cornerRadius: 7, inset: 0))
        .disabled(cardID == nil)
        .help(help)
        .accessibilityLabel(help)
        .accessibilityIdentifier(id)
    }
}

// MARK: - The words beside a card

extension StudioViewModel {
    /// A source's name, for the cards that explain it; nil for a source that
    /// is no longer in the library.
    func conceptSourceTitle(_ sourceID: String) -> String? {
        let title = articlesById[canonicalSourceID(sourceID)]?.title.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return title.isEmpty ? nil : title
    }
}

extension StorageService {
    /// The description a card was saved with (`ConceptCardPoint`), read back
    /// out of its text copy and its page. Nil for a card saved with none and
    /// for one whose page cannot be read.
    func conceptDescription(of artifactID: String) -> String? {
        guard let (description, _) = conceptDescriptionAndPageText(of: artifactID) else { return nil }
        return description
    }

    /// The same, unless the card's page already says it itself: what is
    /// shown beside the picture.
    func conceptPoint(of artifactID: String) -> String? {
        guard let (point, pageText) = conceptDescriptionAndPageText(of: artifactID),
              !ConceptCardPoint.isSaid(point, byPageText: pageText) else { return nil }
        return point
    }

    private func conceptDescriptionAndPageText(of artifactID: String) -> (String, String)? {
        guard let copy = try? artifactMarkdown(artifactID).markdown,
              let data = try? readLocalSiteFile(artifactID: artifactID, path: LocalSite.entryFile),
              let html = String(data: data, encoding: .utf8) else { return nil }
        let pageText = LocalSite.visibleText(ofHTML: html)
        return ConceptCardPoint.point(inTextCopy: copy, pageText: pageText).map { ($0, pageText) }
    }
}

/// The sentence or two a card was saved with, beside its picture: what the
/// picture shows, in words, so a card drawn with labels alone still makes its
/// point. Never more than a few lines; nothing is drawn for a card that has
/// none.
struct ConceptPointLine: View {
    @Environment(StudioViewModel.self) private var vm
    let artifactID: String
    /// When the card last changed: the words are read again after a save.
    var changedAt: Date? = nil
    @State private var point: String?

    var body: some View {
        Group {
            if let point {
                Text(point)
                    .font(.system(size: 14))
                    .foregroundStyle(.primary.opacity(0.85))
                    .lineSpacing(2)
                    .lineLimit(5)
                    .multilineTextAlignment(.center)
                    .frame(minWidth: 0, maxWidth: 760)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                    .help(point)
                    .accessibilityIdentifier("concept.point")
            }
        }
        .task(id: "\(artifactID)|\(changedAt?.timeIntervalSinceReferenceDate ?? 0)") {
            let found = await vm.storage.conceptPoint(of: artifactID)
            guard !Task.isCancelled else { return }
            point = found
        }
    }
}

// MARK: - Choosing a source

/// A source the Concepts filter offers: its name and how many cards explain it.
struct ConceptSourceChoice: Identifiable, Equatable {
    let id: String
    let title: String
    let count: Int
}

/// The sources that have concept cards, to narrow Concepts to one: a search
/// field over a short list, the source explained most recently first, as
/// notebooks are picked (`NotebookPickerPopover`), never a menu of every one.
/// Type to filter; ↑ ↓ move and Return picks; Escape closes.
struct ConceptSourcePicker: View {
    let sources: [ConceptSourceChoice]
    let chosenID: String?
    /// The source picked; nil for All Sources.
    let pick: (String?) -> Void
    let close: () -> Void

    @State private var query = ""
    @State private var highlightedID: String?
    @FocusState private var searchFocused: Bool

    private static let rowHeight: CGFloat = 28
    private static let visibleRows = 10
    private static let allID = "concept.source.all"

    private var needle: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var shown: [ConceptSourceChoice] {
        needle.isEmpty ? sources : sources.filter { $0.title.localizedStandardContains(needle) }
    }

    private func walkable(_ rows: [ConceptSourceChoice]) -> [String] {
        (needle.isEmpty ? [Self.allID] : []) + rows.map(\.id)
    }

    var body: some View {
        let rows = shown
        ScrollViewReader { proxy in
            VStack(spacing: 0) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .zoomedSystemFont(size: 12)
                        .foregroundStyle(.secondary)
                    TextField("Search sources", text: $query)
                        .textFieldStyle(.plain)
                        .focused($searchFocused)
                        .onSubmit { if let highlightedID { choose(highlightedID) } }
                        .onKeyPress(.upArrow) { move(-1, in: rows, proxy: proxy); return .handled }
                        .onKeyPress(.downArrow) { move(1, in: rows, proxy: proxy); return .handled }
                        .accessibilityIdentifier("concept.source.search")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                Divider()
                if walkable(rows).isEmpty {
                    Text("No sources match")
                        .zoomedSystemFont(size: 12)
                        .foregroundStyle(.secondary)
                        .textSelection(.disabled)
                        .frame(maxWidth: .infinity, minHeight: Self.rowHeight * 2)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            if needle.isEmpty {
                                row(id: Self.allID, title: "All Sources", count: nil, isChosen: chosenID == nil)
                            }
                            ForEach(rows) { source in
                                row(id: source.id, title: source.title, count: source.count, isChosen: chosenID == source.id)
                            }
                        }
                        .padding(6)
                    }
                    .frame(height: min(CGFloat(walkable(rows).count), CGFloat(Self.visibleRows)) * Self.rowHeight + 12)
                }
            }
        }
        .frame(width: 340)
        .onAppear {
            searchFocused = true
            highlightedID = chosenID ?? walkable(shown).first
        }
        .onChange(of: query) { _, _ in highlightedID = walkable(shown).first }
        .onExitCommand(perform: close)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("concept.source.picker")
    }

    private func row(id: String, title: String, count: Int?, isChosen: Bool) -> some View {
        Button { choose(id) } label: {
            HStack(spacing: 8) {
                Text(title)
                    .zoomedSystemFont(size: 13)
                    .foregroundStyle(id == Self.allID ? Color.secondary : Color.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 8)
                if isChosen {
                    Image(systemName: "checkmark")
                        .zoomedSystemFont(size: 11, weight: .semibold)
                        .foregroundStyle(.secondary)
                }
                if let count {
                    Text("\(count)")
                        .zoomedSystemFont(size: 11)
                        .monospacedDigit()
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 8)
            .frame(height: Self.rowHeight)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(StudioSelectionBackground(isSelected: highlightedID == id, isHovered: false))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { if $0 { highlightedID = id } }
        .id(id)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .accessibilityIdentifier("concept.source.row")
    }

    private func choose(_ id: String) {
        pick(id == Self.allID ? nil : id)
        close()
    }

    private func move(_ step: Int, in rows: [ConceptSourceChoice], proxy: ScrollViewProxy) {
        let ids = walkable(rows)
        guard !ids.isEmpty else { return }
        let current = highlightedID.flatMap { ids.firstIndex(of: $0) }
        let next = current.map { min(max($0 + step, 0), ids.count - 1) } ?? (step > 0 ? 0 : ids.count - 1)
        highlightedID = ids[next]
        proxy.scrollTo(ids[next])
    }
}
#endif

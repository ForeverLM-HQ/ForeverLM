#if os(macOS)
import AppKit
import Foundation
import SwiftUI
import WebKit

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
                branch: ConceptCardManifest.Branch(card: card.id, ask: ask, parts: circledParts.isEmpty ? nil : circledParts),
                importsLinkedPapers: true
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
        .conceptFloatingSurface(cornerRadius: 21)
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
    /// Whether the learner chose this order; false while the cards stand in
    /// the order they were made.
    var isChosenOrder = false
    /// Moves this card among its source's cards. With it, the count is a
    /// menu: Move Earlier, Move Later, to the start, to the end.
    var move: ((ConceptOrder.Move) -> Void)? = nil
    /// Puts the source's cards back in the order they were made.
    var useMadeOrder: (() -> Void)? = nil
    /// The sources the card explains, each one click from the Reader
    /// (product owner, 2026-12-20: "and perhaps the link to the source(s) it
    /// came from too").
    var sources: [ConceptCardSource] = []
    var openSource: (String) -> Void = { _ in }
    /// False where the arrows that step through the cards are drawn already
    /// (`ConceptViewer`'s line over the card): the count, and its Move menu,
    /// then stand alone.
    var showsStepButtons = true
    let open: (String) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                if let place {
                    stepper(place)
                        .padding(.trailing, sources.isEmpty && neighbours.isEmpty ? 0 : 2)
                }
                ForEach(sources) { source in
                    sourceChip(source)
                }
                if !neighbours.isEmpty {
                    Text("Linked")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(.leading, place == nil && sources.isEmpty ? 0 : 8)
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
        .accessibilityLabel("This card\u{2019}s place, sources and linked cards")
    }

    /// A source the card explains, by name: a click opens it in the Reader
    /// beside the card.
    private func sourceChip(_ source: ConceptCardSource) -> some View {
        Button {
            openSource(source.id)
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "book")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
                Text(source.title)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: 340, alignment: .leading)
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .font(.system(size: 12))
            .padding(.horizontal, 10)
            .frame(height: 24)
            .contentShape(Capsule())
        }
        .buttonStyle(.hoverWash(cornerRadius: 12, inset: 0))
        .help("Open \u{201C}\(source.title)\u{201D} in the Reader")
        .accessibilityLabel("Source: \(source.title)")
        .accessibilityIdentifier("concept.cardSource.\(source.id)")
    }

    /// ‹ 2 of 4 ›: the card before, where this one stands, the card after.
    private func stepper(_ place: ConceptOrder.Place) -> some View {
        let about = sourceTitle.map { " about \u{201C}\($0)\u{201D}" } ?? ""
        return HStack(spacing: 2) {
            if showsStepButtons {
                stepButton("chevron.left", to: place.previous, help: "Previous card\(about)", id: "concept.step.previous")
            }
            if let move {
                // The count is where the card stands, so it is also where
                // the card is moved from (product owner, 2026-12-20: "i
                // don't like the order of the concept cards related to this
                // source").
                Menu {
                    Button("Move Earlier") { move(.earlier) }
                        .disabled(place.previous == nil)
                    Button("Move Later") { move(.later) }
                        .disabled(place.next == nil)
                    Divider()
                    Button("Move to Start") { move(.first) }
                        .disabled(place.previous == nil)
                    Button("Move to End") { move(.last) }
                        .disabled(place.next == nil)
                    if isChosenOrder, let useMadeOrder {
                        Divider()
                        Button("Use the Order They Were Made In", action: useMadeOrder)
                    }
                } label: {
                    count(place)
                        .frame(height: 24)
                        .contentShape(Rectangle())
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .buttonStyle(.hoverWash(cornerRadius: 7, inset: 0))
                .fixedSize()
                .help(sourceTitle.map { "Card \(place.index + 1) of \(place.count) about \u{201C}\($0)\u{201D}. Click to move it" } ?? "Click to move this card")
                .accessibilityLabel("Card \(place.index + 1) of \(place.count), move")
                .accessibilityIdentifier("concept.step.move")
            } else {
                count(place)
                    .help(sourceTitle.map { "Card \(place.index + 1) of \(place.count) about \u{201C}\($0)\u{201D}" } ?? "")
            }
            if showsStepButtons {
                stepButton("chevron.right", to: place.next, help: "Next card\(about)", id: "concept.step.next")
            }
        }
    }

    private func count(_ place: ConceptOrder.Place) -> some View {
        Text("\(place.index + 1) of \(place.count)")
            .font(.system(size: 12))
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .textSelection(.disabled)
            .padding(.horizontal, 4)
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

/// A source a concept card explains, as the card names it under its picture.
struct ConceptCardSource: Identifiable, Equatable {
    let id: String
    let title: String
}

extension StudioViewModel {
    /// A source's name, for the cards that explain it; nil for a source that
    /// is no longer in the library.
    func conceptSourceTitle(_ sourceID: String) -> String? {
        let title = articlesById[canonicalSourceID(sourceID)]?.title.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return title.isEmpty ? nil : title
    }

    /// The sources a card explains that the library still holds, each once,
    /// in the order the card names them.
    func conceptSources(of card: ArtifactRecord) -> [ConceptCardSource] {
        var seen = Set<String>()
        return card.sourceIDs.compactMap { sourceID in
            guard seen.insert(canonicalSourceID(sourceID)).inserted,
                  let title = conceptSourceTitle(sourceID) else { return nil }
            return ConceptCardSource(id: sourceID, title: title)
        }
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

// MARK: - A card's sources, shown

/// **Sources**, in the row at a concept card's foot: how many library sources
/// the card stands on, and a popover that shows each as the library's own
/// row (its picture, its title, who it is by and what kind it is), one click
/// from the Reader beside the card (product owner, 2026-12-21: "for all
/// concept cards there is a nice visualization of what the links are to
/// those sources; idk maybe it can be some popup thing"). First the sources
/// the card explains, then any other library source its page links: a paper
/// under "Studies", say. Nothing is drawn for a card with neither.
struct ConceptSourcesButton: View {
    @Environment(StudioViewModel.self) private var vm
    let card: ArtifactRecord
    /// The library sources the card's page links (`LinkedDocBridge.linkedSourceIDs`).
    var linkedSourceIDs: [String] = []
    /// Opens a source beside the card.
    let open: (String) -> Void

    @State private var isOpen = false

    var body: some View {
        let sources = ConceptCardSources.resolved(
            explained: card.sourceIDs,
            linked: linkedSourceIDs,
            canonicalID: { vm.canonicalSourceID($0) },
            article: { vm.articlesById[$0] }
        )
        if !sources.isEmpty {
            let count = sources.explained.count + sources.linked.count
            Button {
                isOpen = true
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "book")
                    Text("\(count)")
                        .monospacedDigit()
                }
                .zoomedSystemFont(size: ConceptControl.glyph, weight: .medium)
                .foregroundStyle(isOpen ? Color.primary : Color.secondary)
                .padding(.horizontal, 7)
                .frame(minWidth: ConceptControl.side, minHeight: ConceptControl.side)
            }
            .buttonStyle(ConceptControl.wash)
            .help(count == 1 ? "The source this card stands on" : "The \(count) sources this card stands on")
            .accessibilityLabel(count == 1 ? "Sources, 1" : "Sources, \(count)")
            .accessibilityIdentifier("space.concepts.viewer.sources")
            .popover(isPresented: $isOpen, arrowEdge: .top) {
                ConceptSourcesPanel(sources: sources) { sourceID in
                    isOpen = false
                    open(sourceID)
                }
            }
        }
    }
}

/// The library sources a concept card stands on, in two runs: the ones it
/// was saved as explaining, and the others its page links.
struct ConceptCardSources {
    var explained: [StudioArticle] = []
    var linked: [StudioArticle] = []

    var isEmpty: Bool { explained.isEmpty && linked.isEmpty }

    /// Each source once, under the id the library keeps it by, in the order
    /// the card names them; a source the card explains is not listed again
    /// as linked, and one the library no longer holds is left out.
    static func resolved(
        explained: [String],
        linked: [String],
        canonicalID: (String) -> String,
        article: (String) -> StudioArticle?
    ) -> ConceptCardSources {
        var seen = Set<String>()
        func articles(_ ids: [String]) -> [StudioArticle] {
            ids.compactMap { id in
                let canonical = canonicalID(id)
                guard !seen.contains(canonical), let found = article(canonical) else { return nil }
                seen.insert(canonical)
                return found
            }
        }
        let explainedArticles = articles(explained)
        return ConceptCardSources(explained: explainedArticles, linked: articles(linked))
    }
}

/// The popover: the sources as the rows a chat lists sources with
/// (`ReviewChatSourceBanner`), under a quiet line saying how the card stands
/// to them.
private struct ConceptSourcesPanel: View {
    let sources: ConceptCardSources
    let open: (String) -> Void

    private var count: Int { sources.explained.count + sources.linked.count }

    var body: some View {
        // A handful of rows stand as they are; a long run scrolls.
        if count > 5 {
            ScrollView { rows }
                .frame(width: 400, height: 420)
        } else {
            rows
                .frame(width: 400)
        }
    }

    private var rows: some View {
        VStack(alignment: .leading, spacing: 6) {
            run(sources.explained.count == 1 ? "This card explains" : "This card explains these", sources.explained)
            run("Also linked in the card", sources.linked)
        }
        .padding(12)
        .accessibilityIdentifier("space.concepts.viewer.sources.panel")
    }

    @ViewBuilder
    private func run(_ heading: String, _ articles: [StudioArticle]) -> some View {
        if !articles.isEmpty {
            Text(heading)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)
                .padding(.top, 2)
            ForEach(articles, id: \.id) { article in
                ReviewChatSourceBanner(source: article, onOpen: { open(article.id) })
            }
        }
    }
}

// MARK: - A source's cards as pictures

/// The cards about one source as small pictures under the open card, in the
/// order they explain it, the open one outlined: where the learner is in the
/// explanation, and any card of it one click away. The pictures are the ones
/// Concepts' grid already made (`ArtifactPreviewStore`), so no page is drawn
/// for them here.
struct ConceptCardStrip: View {
    let cards: [ArtifactRecord]
    let currentID: String
    /// What the cards are, for VoiceOver: a source's, or a set's.
    var label = "The cards about this source"
    let open: (String) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(cards.enumerated()), id: \.element.id) { index, card in
                        ConceptCardThumbnail(card: card, number: index + 1, isCurrent: card.id == currentID) {
                            open(card.id)
                        }
                        .id(card.id)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 2)
                .padding(.bottom, 10)
            }
            .onChange(of: currentID, initial: true) { _, id in
                proxy.scrollTo(id, anchor: .center)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}

private struct ConceptCardThumbnail: View {
    let card: ArtifactRecord
    /// Where the card stands in its source's cards.
    let number: Int
    let isCurrent: Bool
    let open: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        let title = card.title.isEmpty ? ArtifactKind.animation.label : card.title
        Button(action: open) {
            ConceptCardPicture(card: card, number: number)
                .frame(width: 72, height: 45)
                .clipShape(shape)
                .overlay {
                    shape.strokeBorder(
                        isCurrent ? Color.accentColor : Color.primary.opacity(0.10),
                        lineWidth: isCurrent ? 2 : 1
                    )
                }
                .contentShape(shape)
        }
        .buttonStyle(.hoverWash(cornerRadius: 8, inset: -3))
        .help(title)
        .accessibilityLabel("Card \(number): \(title)")
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
        .accessibilityIdentifier("concept.strip.\(card.id)")
    }
}

/// A card's page as the picture Concepts' grid made of it, filling the frame
/// it is given; its number until that picture is ready.
struct ConceptCardPicture: View {
    let card: ArtifactRecord
    let number: Int
    private let previews = ArtifactPreviewStore.shared

    private var previewKey: String { ArtifactPreviewStore.cacheKey(id: card.id, updatedAt: card.updatedAt) }

    var body: some View {
        Color.primary.opacity(0.05)
            .overlay {
                if let image = previews.image(for: previewKey) {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    Text("\(number)")
                        .font(.system(size: 11, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            .task(id: previewKey) {
                // An animation's page is photographed as a site's is.
                guard let request = ArtifactsHomePane.previewRequest(
                    kind: .site, linkedURL: card.linkedURL, linkedKind: card.linkedKind
                ) else { return }
                previews.request(request, for: previewKey, earlierKey: ArtifactPreviewStore.earlierKey(id: card.id))
            }
            .onDisappear { previews.withdraw(previewKey) }
    }
}

/// The rows over an open card of a web (`ConceptWebRows`), with the pictures
/// Concepts' grid made.
struct ConceptWebCardRows: View {
    @Environment(StudioViewModel.self) private var vm
    let strips: [ConceptWeb.Strip]
    let maxHeight: CGFloat
    var showWeb: (() -> Void)?
    let open: (String, ConceptWeb.Strip) -> Void

    var body: some View {
        if !strips.isEmpty {
            let cards = Dictionary(
                vm.artifacts.lazy.filter(\.isAnimation).map { ($0.id.lowercased(), $0) },
                uniquingKeysWith: { first, _ in first }
            )
            ConceptWebRows(
                strips: strips,
                maxHeight: maxHeight,
                titles: cards.compactMapValues { $0.title.isEmpty ? nil : $0.title },
                showWeb: showWeb,
                // The record's own id, whatever the case the set names it in.
                open: { id, strip in open(cards[id.lowercased()]?.id ?? id, strip) }
            ) { id, number in
                if let card = cards[id.lowercased()] { ConceptCardPicture(card: card, number: number) }
            }
            .overlay(alignment: .bottom) { Divider().opacity(0.6) }
        }
    }
}

// MARK: - Going through the cards, one at a time

/// Where a card stands: its number among the cards walked, and the set's
/// name when those are one set's cards.
struct ConceptPlace: Equatable {
    var setName: String?
    let number: Int
    let count: Int
}

/// "Daily visual review  1 of 6": the set's name quiet and the count in ink,
/// since the count is what changes as the cards go by.
private struct ConceptPlaceLabel: View {
    let place: ConceptPlace
    let size: CGFloat

    var body: some View {
        HStack(spacing: 6) {
            if let name = place.setName {
                Text(name)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: 220)
            }
            Text("\(place.number) of \(place.count)")
                .monospacedDigit()
                .foregroundStyle(.primary)
        }
        .zoomedSystemFont(size: size, weight: .medium)
        .fixedSize()
        .textSelection(.disabled)
        .accessibilityElement(children: .combine)
    }
}

/// The buttons in the row at a concept card's foot: one box, one glyph size
/// and one round wash (which is also what a click lands on), so they stand
/// evenly whatever each one draws.
enum ConceptControl {
    static let side: CGFloat = 28
    static let glyph: CGFloat = 12
    /// The pill's margin around the buttons.
    static let inset: CGFloat = 4
    static var wash: HoverWashButtonStyle { .hoverWash(in: Capsule(style: .continuous), inset: 0) }
}

extension View {
    /// A glyph in the row's box.
    func conceptControlGlyph(_ colour: Color) -> some View {
        zoomedSystemFont(size: ConceptControl.glyph, weight: .medium)
            .foregroundStyle(colour)
            .frame(width: ConceptControl.side, height: ConceptControl.side)
    }

    /// What floats over a concept card at its foot: the chat composer's solid
    /// surface and hairline, so the card's own text does not show through
    /// it, and a shadow that lifts it off the page when it carries controls.
    func conceptFloatingSurface(cornerRadius: CGFloat, isRaised: Bool = true) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return background {
            shape
                .fill(StudioDesign.Chat.composerFill)
                .shadow(color: .black.opacity(isRaised ? 0.05 : 0), radius: 1.5, y: 1)
                .shadow(color: .black.opacity(isRaised ? 0.12 : 0.06), radius: isRaised ? 12 : 4, y: isRaised ? 5 : 1)
        }
        .overlay {
            shape
                .strokeBorder(StudioDesign.Chat.composerHairline, lineWidth: 1)
                .allowsHitTesting(false)
        }
    }
}

/// Concepts with one card on screen instead of the grid, and nothing else:
/// the card's own page takes the whole pane, as a page does in Codex, with no
/// head, no filters and no title over it but, for a card in a web, the rows of
/// cards that lead to it and on from it (product owner, 2026-12-21: "i want
/// more full screen like experience; and fewer buttons or the buttons kind of
/// hidden away somewhere", then "see how the codex app would do it"). At rest
/// the only chrome is where the card stands, small, at the pane's foot; under
/// the pointer that becomes one row: the arrows, the thumbs, Circle, Request,
/// Sources, Move to Trash, and ⋯ for everything else (which cards are walked,
/// the card's links to other cards, and its own menu). The page is the one an open
/// card has (`LinkedDocView`), so Circle, Request and the thumbs work here as
/// they do there.
struct ConceptViewer<CardMenu: View, ListMenu: View>: View {
    @Environment(StudioViewModel.self) private var vm
    /// The tab of the pane the viewer is in: what a source opened from ⋯
    /// opens beside.
    @Environment(\.studioPaneTab) private var paneTab
    let card: ArtifactRecord
    /// The cards Concepts lists now, in its order: what ← and → step through.
    let listed: [String]
    /// Where the card stands in its set, with the set's name, while the list
    /// is under the sets' headings: shown in place of its number in the list.
    var setPlace: ConceptPlace?
    /// The sets as a web: the rows of cards over the page.
    var web = ConceptWeb([])
    /// Shows the whole web the card is in.
    var showWeb: ((ConceptWebRequest) -> Void)?
    /// Puts another card on screen.
    let show: (String) -> Void
    /// Back to every card, the grid.
    let showAll: () -> Void
    /// Moves the card to Trash and shows the one after it; nil for a card
    /// that is not the learner's to trash.
    var trash: (() -> Void)? = nil
    /// The card's own menu, under ⋯ ▸ This Card.
    @ViewBuilder let cardMenu: () -> CardMenu
    /// Which cards are walked, and the way back to all of them: ⋯'s first rows.
    @ViewBuilder let listMenu: () -> ListMenu
    @State private var bridge = LinkedDocBridge()
    /// The cards gone deeper from, the last one last (`ConceptWeb.back`).
    @State private var trail: [String] = []
    /// The pointer is over the foot of the pane, or over the controls.
    @State private var pointerIsNearFoot = false
    @State private var pointerIsOnControls = false

    /// How much of the pane's foot brings the controls up.
    private static var revealHeight: CGFloat { 96 }

    private var index: Int? { listed.firstIndex(of: card.id) }
    private var isRevealed: Bool { pointerIsNearFoot || pointerIsOnControls }

    var body: some View {
        GeometryReader { geometry in
            VStack(spacing: 0) {
                // A story, and a deck that is a web page, bring rows of their own: one
                // navigation at a time, and a line that leads back out.
                if bridge.navigatesItself {
                    wayBack
                } else {
                    webRows(maxHeight: geometry.size.height * ConceptWebRowMetrics.share)
                }
                page
            }
        }
        // While loops are being drawn the keys stay with the card, so a
        // stray one does not leave it and lose them.
        .background {
            ConceptStepKeys(isEnabled: !bridge.isCircling, trash: trash) { arrow($0, isInPage: $1) }
        }
        .onChange(of: card.id) { _, _ in
            bridge.isCircling = false
            bridge.isPickingElement = false
            bridge.isDeck = false
            bridge.conceptNeighbours = []
            bridge.linkedSourceIDs = []
        }
    }

    /// The top row, a row for each step down to the card, and a row for each
    /// set under it (product owner, 2026-12-26, of the row at the top of the
    /// magnet walkthrough: "i am looking for this at the top").
    private func webRows(maxHeight: CGFloat) -> some View {
        ConceptWebCardRows(
            strips: web.strips(of: card.id, trail: trail),
            maxHeight: maxHeight,
            showWeb: outline
        ) { cardID, strip in
            trail = strip.openers
            show(cardID)
        }
    }

    /// Shows every set of the web the card is in; nil for a card in none, or in a web of one set.
    private var outline: (() -> Void)? {
        guard let showWeb, let home = web.home(of: card.id), let root = web.root(of: home.id),
              web.outline(of: root.id).count > 1 else { return nil }
        return { showWeb(ConceptWebRequest(root: root.id, current: home.id)) }
    }

    /// The line over a story or a deck: back to every card, and the web it is filed in.
    private var wayBack: some View {
        HStack(spacing: 0) {
            Button(action: showAll) {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                        .zoomedSystemFont(size: 11, weight: .semibold)
                    Text("All Cards")
                        .zoomedSystemFont(size: 12, weight: .medium)
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .frame(height: ConceptControl.side)
            }
            .buttonStyle(ConceptControl.wash)
            .help("Back to all concept cards")
            .accessibilityIdentifier("space.concepts.viewer.all")
            Spacer(minLength: 8)
            if let outline {
                iconButton("list.bullet.indent", help: "All sets in this web", label: "All Sets in This Web",
                           id: "space.concepts.viewer.outline", action: outline)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 2)
    }

    private var page: some View {
        GeometryReader { geometry in
            LinkedDocView(artifact: card, bridge: bridge, openConceptCard: show, showsConceptStrips: false)
                .id(card.id)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                // The composer that circling brings up stands where the
                // controls do, and Esc ends it.
                .overlay(alignment: .bottom) {
                    if !bridge.isCircling {
                        controls
                            .padding(.bottom, 14)
                    }
                }
                .onContinuousHover { phase in
                    let isNear: Bool
                    switch phase {
                    case .active(let point): isNear = point.y > geometry.size.height - Self.revealHeight
                    case .ended: isNear = false
                    }
                    if isNear != pointerIsNearFoot { pointerIsNearFoot = isNear }
                }
        }
    }

    /// An arrow key; false leaves it to what has the keyboard. A story goes through its own cards
    /// (`ConceptStoryView`) and so does a deck, which is handed the key where it does not have
    /// the keyboard; neither ever gives way to the next concept card (product owner,
    /// 2026-12-26: "when i do right arrow it goes to the next one").
    private func arrow(_ key: ConceptArrow, isInPage: Bool) -> Bool {
        if bridge.showsStory { return false }
        if bridge.isDeck {
            if !isInPage { bridge.press(key) }
            return !isInPage
        }
        switch key {
        case .left: step(-1)
        case .right: step(1)
        case .up, .down: return false
        }
        return true
    }

    /// The card before (-1) or after (1) in the list (`ConceptOrder.step`).
    private func step(_ direction: Int) {
        if let next = ConceptOrder.step(from: card.id, by: direction, in: listed) { show(next) }
    }

    private func canStep(_ direction: Int) -> Bool {
        ConceptOrder.step(from: card.id, by: direction, in: listed) != nil
    }

    /// The card's place in its set, or among the cards listed; nil for a
    /// card alone.
    private var place: ConceptPlace? {
        if let setPlace { return setPlace }
        guard let index, listed.count > 1 else { return nil }
        return ConceptPlace(number: index + 1, count: listed.count)
    }

    // MARK: The controls

    /// Where the card stands, until the pointer comes to the foot of the
    /// pane; then the row. Both stay in the view, one of them clear, so a
    /// popover a button opened is not taken away when the pointer goes into
    /// it and the row fades.
    private var controls: some View {
        ZStack {
            // Not over a story or a deck, whose own place and buttons are there.
            placeMark
                .opacity(isRevealed || bridge.navigatesItself ? 0 : 1)
                .allowsHitTesting(false)
            // The row comes up a few points as it fades in, so it reads as
            // arriving from the foot it stands on.
            controlRow
                .opacity(isRevealed ? 1 : 0)
                .offset(y: isRevealed ? 0 : 4)
                .allowsHitTesting(isRevealed)
        }
        .onHover { pointerIsOnControls = $0 }
        .animation(.easeOut(duration: 0.16), value: isRevealed)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("space.concepts.viewer.controls")
    }

    private var placeMark: some View {
        Group {
            if let place {
                ConceptPlaceLabel(place: place, size: 11)
            } else {
                Image(systemName: "ellipsis")
                    .zoomedSystemFont(size: 11, weight: .semibold)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 24)
        .conceptFloatingSurface(cornerRadius: 12, isRaised: false)
        .accessibilityHidden(true)
    }

    /// One row of round buttons of one size on a solid pill: the arrows
    /// around the card's place, a hairline, then what is done to the card.
    /// The pill is `ConceptControl.side` plus its inset on every side, so the
    /// end buttons' washes run concentric with its ends.
    private var controlRow: some View {
        HStack(spacing: 0) {
            stepButton("chevron.left", direction: -1, help: bridge.navigatesItself ? "Previous card" : "Previous card (\u{2190})", id: "space.concepts.viewer.previous")
            if let place {
                ConceptPlaceLabel(place: place, size: 12)
                    .padding(.horizontal, 4)
                    .accessibilityIdentifier("space.concepts.viewer.place")
            }
            stepButton("chevron.right", direction: 1, help: bridge.navigatesItself ? "Next card" : "Next card (\u{2192})", id: "space.concepts.viewer.next")
            Rectangle()
                .fill(StudioDesign.Chat.composerHairline)
                .frame(width: 1, height: 16)
                .padding(.horizontal, 6)
            // The thumbs that teach the next cards, a new card drawn from a
            // circled part, and a change asked for now and made later.
            ExplainerRatingButtons(artifact: card, boxSide: ConceptControl.side)
            circleButton
            ConceptRequestButton(cardID: card.id, style: .icon)
            ConceptSourcesButton(card: card, linkedSourceIDs: bridge.linkedSourceIDs) { openSource($0) }
            if let trash {
                iconButton(
                    "trash",
                    help: "Move this card to Trash (\u{2318}\u{232B})",
                    label: "Move to Trash",
                    id: "space.concepts.viewer.trash",
                    action: trash
                )
            }
            moreMenu
        }
        .padding(.horizontal, ConceptControl.inset)
        .frame(height: ConceptControl.side + 2 * ConceptControl.inset)
        .conceptFloatingSurface(cornerRadius: ConceptControl.side / 2 + ConceptControl.inset)
    }

    private func iconButton(
        _ systemImage: String,
        isOn: Bool = false,
        help: String,
        label: String,
        id: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .conceptControlGlyph(isOn ? Color.primary : Color.secondary)
        }
        .buttonStyle(ConceptControl.wash)
        .help(help)
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }

    private func stepButton(_ systemImage: String, direction: Int, help: String, id: String) -> some View {
        let isOn = canStep(direction)
        return Button {
            step(direction)
        } label: {
            Image(systemName: systemImage)
                .conceptControlGlyph(isOn ? Color.secondary : Color.secondary.opacity(0.35))
        }
        .buttonStyle(ConceptControl.wash)
        .disabled(!isOn)
        .help(help)
        .accessibilityLabel(direction < 0 ? "Previous Card" : "Next Card")
        .accessibilityIdentifier(id)
    }

    /// Circle, as on an open card's top line: loop a part of the card and
    /// say what to draw, and a new card is drawn from it.
    private var circleButton: some View {
        iconButton(
            "lasso",
            help: "Circle part of the card and say what to draw: a new card, linked to this one",
            label: "Circle and draw a new card",
            id: "space.concepts.viewer.circle"
        ) {
            bridge.isPickingElement = false
            bridge.isCircling = true
        }
    }

    // MARK: Everything else

    private var moreMenu: some View {
        Menu {
            listMenu()
            if !bridge.conceptNeighbours.isEmpty {
                Section("Linked Cards") {
                    ForEach(bridge.conceptNeighbours) { neighbour in
                        Button("\(neighbour.label): \(neighbour.title)") { show(neighbour.id) }
                    }
                }
            }
            Section {
                orderMenu
                Menu("This Card") { cardMenu() }
            }
        } label: {
            Image(systemName: "ellipsis")
                .conceptControlGlyph(.secondary)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(ConceptControl.wash)
        .fixedSize()
        .help("More")
        .accessibilityLabel("More")
        .accessibilityIdentifier("space.concepts.viewer.more")
    }

    /// A source the card explains, in the Reader beside the card.
    private func openSource(_ sourceID: String) {
        let beside = paneTab ?? card.section.centerTab
        Task { await vm.openLinkedSourceInReader(sourceID, beside: beside) }
    }

    /// Where the card stands among the cards about its source, to move it:
    /// only the learner's own cards are theirs to order.
    @ViewBuilder
    private var orderMenu: some View {
        let chosen = ConceptOrderStore.shared.chosen
        if card.teamID == nil,
           let place = ConceptOrder.place(of: card.id, in: ConceptReview.refs(in: vm.artifacts), chosen: chosen) {
            Menu("Card \(place.index + 1) of \(place.count) About Its Source") {
                Button("Move Earlier") { move(.earlier, about: place.sourceID) }
                    .disabled(place.previous == nil)
                Button("Move Later") { move(.later, about: place.sourceID) }
                    .disabled(place.next == nil)
                Divider()
                Button("Move to Start") { move(.first, about: place.sourceID) }
                    .disabled(place.previous == nil)
                Button("Move to End") { move(.last, about: place.sourceID) }
                    .disabled(place.next == nil)
                if chosen[ConceptOrder.key(for: place.sourceID)] != nil {
                    Divider()
                    Button("Use the Order They Were Made In") {
                        ConceptOrderStore.shared.set([], for: place.sourceID)
                    }
                }
            }
        }
    }

    private func move(_ step: ConceptOrder.Move, about sourceID: String) {
        ConceptOrderStore.shared.move(card.id, step, about: sourceID, in: ConceptReview.refs(in: vm.artifacts))
    }
}

/// An arrow key, by the name a web page knows it by.
enum ConceptArrow: String {
    case left = "ArrowLeft", right = "ArrowRight", up = "ArrowUp", down = "ArrowDown"

    init?(keyCode: UInt16) {
        switch keyCode {
        case 123: self = .left
        case 124: self = .right
        case 125: self = .down
        case 126: self = .up
        default: return nil
        }
    }
}

/// The arrow keys for `ConceptViewer`, where ← and → are the card before and the card after, and
/// for a story, which goes through its own cards; and ⌘⌫,
/// the Finder's Move to Trash, for the card on screen (product owner,
/// 2026-12-21: "i should have easy ability to delete these kinds of concept
/// cards as i go through them"). The keys are the viewer's only while the
/// keyboard is in it (its page, or one of its own controls) or nowhere in the
/// window; a field being typed in, and a pane beside this one that holds the
/// keyboard, keep them. A card's page that reads ← and → itself gets them only
/// when it is a deck (`ConceptDeck`): stepping through the cards is what they
/// are for in this view, as in the review sheet.
struct ConceptStepKeys: NSViewRepresentable {
    var isEnabled = true
    /// Moves the card on screen to Trash; nil where it is not the learner's.
    var trash: (() -> Void)? = nil
    /// Takes the key, told whether a web page has the keyboard; false leaves the key to it.
    let arrow: (ConceptArrow, Bool) -> Bool

    func makeNSView(context: Context) -> KeyView {
        let view = KeyView(frame: .zero)
        view.arrow = arrow
        view.trash = trash
        view.isEnabled = isEnabled
        return view
    }

    func updateNSView(_ view: KeyView, context: Context) {
        // Hidden with its pane tab when kept behind another (`StudioKeptPaneTabs`).
        StudioKeptPaneTabs.apply(isShown: context.environment.studioPaneTabIsShown, to: view, suspendsMedia: false)
        view.arrow = arrow
        view.trash = trash
        view.isEnabled = isEnabled
    }

    static func dismantleNSView(_ view: KeyView, coordinator: ()) {
        view.stopMonitoring()
    }

    final class KeyView: NSView {
        var arrow: (ConceptArrow, Bool) -> Bool = { _, _ in false }
        var trash: (() -> Void)?
        var isEnabled = true
        private var monitor: Any?

        private static let backspace: UInt16 = 51

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stopMonitoring()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                let consumed = MainActor.assumeIsolated { self?.consume(event) ?? false }
                return consumed ? nil : event
            }
        }

        /// Whether the keyboard is in a web page: WebKit's own view, or one inside it.
        private static func isInPage(_ responder: NSResponder?) -> Bool {
            var view = responder as? NSView
            while let held = view {
                if held is WKWebView { return true }
                view = held.superview
            }
            return false
        }

        // Never in the way of the pointer: the card over it takes every click.
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        func stopMonitoring() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }

        func consume(_ event: NSEvent) -> Bool {
            guard isEnabled, let window, event.window === window, window.attachedSheet == nil,
                  !isHiddenOrHasHiddenAncestor else { return false }
            let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
            let key = modifiers.isEmpty ? ConceptArrow(keyCode: event.keyCode) : nil
            let isTrash = event.keyCode == Self.backspace && modifiers == .command && trash != nil
            guard key != nil || isTrash else { return false }
            let responder = window.firstResponder
            // A field being typed in moves its own caret.
            if responder is NSText { return false }
            // The keyboard is in some view: the keys are the viewer's only
            // when that view is inside it.
            if let view = responder as? NSView, view !== window.contentView {
                let held = view.convert(view.bounds, to: nil)
                guard convert(bounds, to: nil).contains(CGPoint(x: held.midX, y: held.midY)) else { return false }
            }
            if let key { return arrow(key, Self.isInPage(responder)) }
            trash?()
            return true
        }
    }
}

// MARK: - Choosing sources

/// A row of Concepts' source table: a source that has cards, or a book whose
/// chapters do, as one row (product owner, 2026-12-21: "the sources in the
/// list should list the books; not just individual chapters").
struct ConceptSourceChoice: Identifiable, Equatable {
    /// The source's id; a book's is its group under `bookIDPrefix`.
    let id: String
    let title: String
    /// What it is, in a word: Paper, Book, Video.
    let kind: String
    /// How many cards explain it, a book's chapters counted together.
    let count: Int
    /// When the newest of them was made.
    let newest: Date
    /// The sources its cards name: itself, or the book's chapters.
    let sourceIDs: Set<String>

    static let bookIDPrefix = "book:"

    /// A source type as the table's Kind column says it. A web page not yet
    /// told apart from a paper is an article, as it is in search.
    static func kindWord(_ type: StudioSourceType) -> String {
        switch type {
        case .article, .manual, .unclassified: return "Article"
        case .paper: return "Paper"
        case .podcast: return "Podcast"
        case .book: return "Book"
        case .course: return "Course"
        case .meeting: return "Meeting"
        case .video: return "Video"
        case .xPost: return "Post"
        }
    }
}

extension StudioViewModel {
    /// The sources the concept cards explain, for Concepts' source table:
    /// those still in the library, a book's chapters under the book, the one
    /// explained most recently first.
    func conceptSourceChoices(of cards: [ConceptCardRef]) -> [ConceptSourceChoice] {
        struct Tally {
            let title: String
            let kind: String
            var cardIDs: Set<String> = []
            var newest = Date.distantPast
            var sourceIDs: Set<String> = []
        }
        var tallies: [String: Tally] = [:]
        for card in cards {
            for sourceID in Set(card.sourceIDs) {
                let canonical = canonicalSourceID(sourceID)
                guard let article = articlesById[canonical] else { continue }
                let key: String
                let title: String
                if article.sourceType == .book,
                   let group = article.parentGroup?.trimmingCharacters(in: .whitespacesAndNewlines), !group.isEmpty,
                   let bookTitle = sourceGroupTitle(for: article) {
                    key = ConceptSourceChoice.bookIDPrefix + group
                    title = bookTitle
                } else {
                    key = canonical
                    title = article.title.trimmingCharacters(in: .whitespacesAndNewlines)
                }
                guard !title.isEmpty else { continue }
                var tally = tallies[key] ?? Tally(title: title, kind: ConceptSourceChoice.kindWord(article.sourceType))
                tally.cardIDs.insert(card.id)
                tally.newest = max(tally.newest, card.createdAt)
                tally.sourceIDs.insert(sourceID)
                tallies[key] = tally
            }
        }
        return tallies
            .map { key, tally in
                ConceptSourceChoice(
                    id: key, title: tally.title, kind: tally.kind,
                    count: tally.cardIDs.count, newest: tally.newest, sourceIDs: tally.sourceIDs
                )
            }
            .sorted { lhs, rhs in lhs.newest != rhs.newest ? lhs.newest > rhs.newest : lhs.id < rhs.id }
    }
}

/// The order of the source table: a column, and which way.
struct ConceptSourceSort: Equatable {
    enum Column: String, CaseIterable {
        case title, kind, count, newest

        var heading: String {
            switch self {
            case .title: return "Source"
            case .kind: return "Kind"
            case .count: return "Cards"
            case .newest: return "Newest Card"
            }
        }

        /// The way a first click on the heading orders it: names from A,
        /// counts and dates from the top.
        var startsAscending: Bool { self == .title || self == .kind }
    }

    var column = Column.newest
    var ascending = false

    func ordered(_ rows: [ConceptSourceChoice]) -> [ConceptSourceChoice] {
        rows.sorted { lhs, rhs in
            let order: ComparisonResult
            switch column {
            case .title: order = lhs.title.localizedStandardCompare(rhs.title)
            case .kind: order = lhs.kind.localizedStandardCompare(rhs.kind)
            case .count: order = lhs.count == rhs.count ? .orderedSame : (lhs.count < rhs.count ? .orderedAscending : .orderedDescending)
            case .newest: order = lhs.newest.compare(rhs.newest)
            }
            if order == .orderedSame {
                // Ties by name, then by id, so the order never shifts.
                let byTitle = lhs.title.localizedStandardCompare(rhs.title)
                return byTitle == .orderedSame ? lhs.id < rhs.id : byTitle == .orderedAscending
            }
            return ascending ? order == .orderedAscending : order == .orderedDescending
        }
    }
}

/// The sources that have concept cards, as a table to choose in (product
/// owner, 2026-12-21, of the list in a popover it replaces: "i don't like
/// this kind of design. this should just go into a table or something where
/// i can nicely select things"). The rows chosen are the sources whose cards
/// Concepts shows: click one, ⌘- or ⇧-click for several, and the cards
/// behind the sheet follow at once. A heading sorts by its column; the field
/// narrows the rows and keeps what was chosen among the ones it hides.
/// Double-click shows that source alone and closes.
struct ConceptSourceSheet: View {
    @Environment(\.uiZoomScale) private var uiZoomScale
    let sources: [ConceptSourceChoice]
    @Binding var chosen: Set<String>
    let close: () -> Void

    @State private var query = ""
    @State private var sort = ConceptSourceSort()

    private var needle: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var summary: String {
        let held = sources.filter { chosen.contains($0.id) }
        guard !held.isEmpty else { return "Showing every source\u{2019}s cards" }
        let cards = held.reduce(0) { $0 + $1.count }
        return "\(held.count) of \(sources.count) sources chosen \u{00B7} \(cards) card\(cards == 1 ? "" : "s")"
    }

    var body: some View {
        let rows = sort.ordered(needle.isEmpty ? sources : sources.filter {
            $0.title.localizedStandardContains(needle) || $0.kind.localizedStandardContains(needle)
        })
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text("Sources")
                    .zoomedSystemFont(size: 15, weight: .semibold)
                    .textSelection(.disabled)
                Spacer(minLength: 12)
                SpaceSearchField(text: $query, prompt: "Search sources", focusRequest: 1, identifier: "concept.source.search")
                    .frame(width: 240)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            Divider()
            if rows.isEmpty {
                Text("No sources match")
                    .zoomedSystemFont(size: 12)
                    .foregroundStyle(.secondary)
                    .textSelection(.disabled)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ConceptSourceTableView(
                    rows: rows,
                    chosen: $chosen,
                    sort: $sort,
                    zoom: uiZoomScale,
                    showAlone: { id in
                        chosen = [id]
                        close()
                    }
                )
            }
            Divider()
            HStack(spacing: 10) {
                Text(summary)
                    .zoomedSystemFont(size: 12)
                    .foregroundStyle(.secondary)
                    .textSelection(.disabled)
                    .lineLimit(1)
                Spacer(minLength: 12)
                Button("Show Every Source") { chosen = [] }
                    .disabled(chosen.isEmpty)
                    .accessibilityIdentifier("concept.source.clear")
                Button("Done", action: close)
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("concept.source.done")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .frame(width: 660, height: 500)
        .onExitCommand(perform: close)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("concept.source.table")
    }
}

/// The table itself, drawn by AppKit at a fixed row height: SwiftUI's `Table`
/// measures every line it scrolls to (`ModelDirectoryTableView` says what
/// that cost). The selection is the choice; rows the search hides keep theirs.
struct ConceptSourceTableView: NSViewRepresentable {
    /// What the search lets through, in the order shown.
    let rows: [ConceptSourceChoice]
    @Binding var chosen: Set<String>
    @Binding var sort: ConceptSourceSort
    let zoom: CGFloat
    /// A double-click: that source alone.
    let showAlone: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView { context.coordinator.makeScrollView() }

    func updateNSView(_ scrollView: NSScrollView, context: Context) { context.coordinator.update(self) }

    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        private var view: ConceptSourceTableView
        private var lines: [ConceptSourceChoice] = []
        private var zoom: CGFloat
        private weak var tableView: NSTableView?
        /// True while the table's selection is being set from the choice, so
        /// that is not read back as the learner's click.
        private var isApplying = false

        private static let rowHeight: CGFloat = 26
        private static let widths: [ConceptSourceSort.Column: (minimum: CGFloat, width: CGFloat)] = [
            .title: (180, 330),
            .kind: (64, 84),
            .count: (48, 60),
            .newest: (92, 116),
        ]
        private static let dates: DateFormatter = {
            let formatter = DateFormatter()
            formatter.dateStyle = .medium
            formatter.timeStyle = .none
            return formatter
        }()

        init(_ view: ConceptSourceTableView) {
            self.view = view
            zoom = view.zoom
            super.init()
        }

        func makeScrollView() -> NSScrollView {
            let tableView = NSTableView()
            tableView.style = .inset
            tableView.usesAutomaticRowHeights = false
            tableView.rowHeight = Self.rowHeight * zoom
            tableView.allowsMultipleSelection = true
            tableView.allowsEmptySelection = true
            tableView.allowsColumnReordering = false
            tableView.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
            tableView.backgroundColor = .clear
            for column in ConceptSourceSort.Column.allCases {
                let tableColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(column.rawValue))
                tableColumn.title = column.heading
                let width = Self.widths[column] ?? (60, 80)
                tableColumn.minWidth = width.minimum * zoom
                tableColumn.width = width.width * zoom
                tableColumn.resizingMask = column == .title ? [.autoresizingMask, .userResizingMask] : .userResizingMask
                tableColumn.sortDescriptorPrototype = NSSortDescriptor(key: column.rawValue, ascending: column.startsAscending)
                if column == .count { tableColumn.headerCell.alignment = .right }
                tableView.addTableColumn(tableColumn)
            }
            tableView.sortDescriptors = [NSSortDescriptor(key: view.sort.column.rawValue, ascending: view.sort.ascending)]
            tableView.dataSource = self
            tableView.delegate = self
            tableView.target = self
            tableView.doubleAction = #selector(rowDoubleClicked(_:))
            tableView.setAccessibilityIdentifier("concept.source.rows")
            self.tableView = tableView

            let scrollView = ConceptSourceScrollView()
            scrollView.documentView = tableView
            scrollView.hasVerticalScroller = true
            scrollView.autohidesScrollers = true
            scrollView.drawsBackground = false
            update(view)
            return scrollView
        }

        func update(_ view: ConceptSourceTableView) {
            self.view = view
            guard let tableView else { return }
            if view.zoom != zoom {
                zoom = view.zoom
                tableView.rowHeight = Self.rowHeight * zoom
            }
            if view.rows != lines {
                lines = view.rows
                isApplying = true
                tableView.reloadData()
                isApplying = false
            }
            let wanted = IndexSet(lines.indices.filter { view.chosen.contains(lines[$0].id) })
            if wanted != tableView.selectedRowIndexes {
                isApplying = true
                tableView.selectRowIndexes(wanted, byExtendingSelection: false)
                isApplying = false
            }
        }

        // MARK: Data source and delegate

        func numberOfRows(in tableView: NSTableView) -> Int { lines.count }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row index: Int) -> NSView? {
            guard let tableColumn, index < lines.count,
                  let column = ConceptSourceSort.Column(rawValue: tableColumn.identifier.rawValue) else { return nil }
            let row = lines[index]
            let id = NSUserInterfaceItemIdentifier("concept.source.cell")
            let cell = tableView.makeView(withIdentifier: id, owner: nil) as? ConceptSourceTextCell ?? {
                let made = ConceptSourceTextCell()
                made.identifier = id
                return made
            }()
            switch column {
            case .title:
                cell.configure(row.title, color: .labelColor, alignment: .left, zoom: zoom, help: row.title)
            case .kind:
                cell.configure(row.kind, color: .secondaryLabelColor, alignment: .left, zoom: zoom, help: nil)
            case .count:
                cell.configure(
                    "\(row.count)", color: .secondaryLabelColor, alignment: .right, zoom: zoom,
                    help: "\(row.count) card\(row.count == 1 ? "" : "s")"
                )
            case .newest:
                cell.configure(Self.dates.string(from: row.newest), color: .secondaryLabelColor, alignment: .left, zoom: zoom, help: nil)
            }
            return cell
        }

        func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
            guard let descriptor = tableView.sortDescriptors.first, let key = descriptor.key,
                  let column = ConceptSourceSort.Column(rawValue: key) else { return }
            let sort = ConceptSourceSort(column: column, ascending: descriptor.ascending)
            if sort != view.sort { view.sort = sort }
        }

        func tableView(_ tableView: NSTableView, typeSelectStringFor tableColumn: NSTableColumn?, row: Int) -> String? {
            guard tableColumn?.identifier.rawValue == ConceptSourceSort.Column.title.rawValue, row < lines.count else { return nil }
            return lines[row].title
        }

        /// The learner's click: the rows in view take the table's selection,
        /// and the ones the search hides keep what they had.
        func tableViewSelectionDidChange(_ notification: Notification) {
            guard !isApplying, let tableView else { return }
            let inView = Set(lines.map(\.id))
            let selected = Set(tableView.selectedRowIndexes.compactMap { $0 < lines.count ? lines[$0].id : nil })
            let chosen = view.chosen.subtracting(inView).union(selected)
            if chosen != view.chosen { view.chosen = chosen }
        }

        @objc func rowDoubleClicked(_ sender: NSTableView) {
            let index = sender.clickedRow
            guard index >= 0, index < lines.count else { return }
            view.showAlone(lines[index].id)
        }
    }
}

/// Keeps the table as wide as the sheet: a table given its columns before it
/// has a frame does not fit its clip view by itself.
private final class ConceptSourceScrollView: NSScrollView {
    override func layout() {
        super.layout()
        guard let tableView = documentView as? NSTableView,
              abs(tableView.frame.width - contentView.bounds.width) > 0.5 else { return }
        tableView.sizeToFit()
    }
}

/// One line of text in the source table, ending in an ellipsis when the
/// column is too narrow for it.
private final class ConceptSourceTextCell: NSTableCellView {
    private let label = NSTextField(labelWithString: "")

    init() {
        super.init(frame: .zero)
        label.translatesAutoresizingMaskIntoConstraints = false
        label.lineBreakMode = .byTruncatingTail
        label.maximumNumberOfLines = 1
        label.usesSingleLineMode = true
        label.cell?.wraps = false
        label.cell?.truncatesLastVisibleLine = true
        addSubview(label)
        textField = label
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func configure(_ text: String, color: NSColor, alignment: NSTextAlignment, zoom: CGFloat, help: String?) {
        label.stringValue = text
        label.textColor = color
        label.alignment = alignment
        label.font = .monospacedDigitSystemFont(ofSize: 13 * zoom, weight: .regular)
        toolTip = help
    }
}

// MARK: - The order chosen for a source's cards

/// The Mac's reads and writes of the order the learner chose for each
/// source's cards (`ConceptOrder.Chosen`), one synced row per source. A write
/// lands in this Mac's own store and is queued for the account; an order set
/// on another device, or by an assistant through `reorder_concept_cards`,
/// arrives with the account's Settings and is read again here, and every
/// view that lists cards follows.
@MainActor @Observable
final class ConceptOrderStore {
    static let shared = ConceptOrderStore()

    private(set) var chosen: ConceptOrder.Chosen = [:]
    @ObservationIgnored private var tokens: [NSObjectProtocol] = []

    private init() {
        // Read after this turn of the run loop: the first view to list cards
        // must not walk the stored preferences while it draws.
        Task { @MainActor [weak self] in self?.reload() }
        let prefix = Prefs.Families.conceptOrder.prefix
        for name in [PreferenceStore.didChangeLocally, PreferenceStore.didChangeRemotely] {
            tokens.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                if let keys = note.userInfo?[PreferenceStore.changedKeysKey] as? Set<String>,
                   !keys.contains(where: { $0.hasPrefix(prefix) }) { return }
                MainActor.assumeIsolated { self?.reload() }
            })
        }
    }

    /// The chosen orders as stored now, for a reader that is not a view (a
    /// tool's handler): one scan of the stored preferences.
    nonisolated static func stored() -> ConceptOrder.Chosen {
        ConceptOrder.chosen(rows: Prefs.Families.conceptOrder.rows())
    }

    func reload() {
        let read = Self.stored()
        if read != chosen { chosen = read }
    }

    /// Keeps `cardIDs` as the order of the cards about a source. An empty
    /// list drops the chosen order, and the cards stand as they were made.
    func set(_ cardIDs: [String], for sourceID: String) {
        let key = Prefs.Families.conceptOrder.key(ConceptOrder.key(for: sourceID))
        if cardIDs.isEmpty {
            Preferences.reset(key)
        } else if let stored = ConceptOrder.storedValue(cardIDs) {
            Preferences.set(stored, for: key)
        }
        reload()
    }

    /// Moves one card among the cards about a source and keeps the result.
    func move(_ cardID: String, _ step: ConceptOrder.Move, about sourceID: String, in cards: [ConceptCardRef]) {
        let sequence = ConceptOrder.sequence(about: sourceID, in: cards, chosen: chosen)
        guard let ids = ConceptOrder.moving(cardID, step, in: sequence) else { return }
        set(ids, for: sourceID)
    }
}

// MARK: - Sets

/// The Mac's reads and writes of the learner's sets of concept cards
/// (`ConceptSet`), one synced row per set. A write lands in this Mac's own
/// store and is queued for the account; a set made on another device, or by
/// an assistant through `save_concept_set`, arrives with the account's
/// Settings and is read again here, and Concepts follows.
@MainActor @Observable
final class ConceptSetStore {
    static let shared = ConceptSetStore()

    /// The sets in their order, each card in one of them at most.
    private(set) var sets: [ConceptSet] = []
    /// The set each filed card is in, by the card's id in lower case: a
    /// card's menu asks this for every card on screen.
    @ObservationIgnored private var homes: [String: String] = [:]
    @ObservationIgnored private var tokens: [NSObjectProtocol] = []

    private init() {
        // Read after this turn of the run loop: the first view to list cards
        // must not walk the stored preferences while it draws.
        Task { @MainActor [weak self] in self?.reload() }
        let prefix = Prefs.Families.conceptSet.prefix
        for name in [PreferenceStore.didChangeLocally, PreferenceStore.didChangeRemotely] {
            tokens.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                if let keys = note.userInfo?[PreferenceStore.changedKeysKey] as? Set<String>,
                   !keys.contains(where: { $0.hasPrefix(prefix) }) { return }
                MainActor.assumeIsolated { self?.reload() }
            })
        }
    }

    /// The sets as stored now, for a reader that is not a view (a tool's
    /// handler): one scan of the stored preferences.
    nonisolated static func stored() -> [ConceptSet] {
        ConceptSets.listed(rows: Prefs.Families.conceptSet.rows())
    }

    func reload() {
        let read = Self.stored()
        guard read != sets else { return }
        var homes: [String: String] = [:]
        for set in read {
            for cardID in set.cardIDs { homes[cardID.lowercased()] = set.id }
        }
        self.homes = homes
        sets = read
    }

    /// The set a card is in.
    func home(of cardID: String) -> ConceptSet? {
        // Read `sets` first, so a view that asks is redrawn when they change.
        let sets = sets
        guard let setID = homes[cardID.lowercased()] else { return nil }
        return sets.first { $0.id == setID }
    }

    /// Keeps `changed` as the sets: writes each one that differs from what
    /// is stored and drops the row of each one no longer among them. A set
    /// left with no card is dropped too: it would have no heading in
    /// Concepts to rename or delete it from.
    func keep(_ changed: [ConceptSet]) {
        let changed = changed.filter { !$0.cardIDs.isEmpty }
        reload()
        let before = Dictionary(sets.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let kept = Set(changed.map(\.id))
        for set in changed where before[set.id] != set {
            if let stored = ConceptSets.storedValue(set) {
                Preferences.set(stored, for: Prefs.Families.conceptSet.key(set.id))
            }
        }
        for id in before.keys where !kept.contains(id) {
            Preferences.reset(Prefs.Families.conceptSet.key(id))
        }
        reload()
    }

    /// Keeps `changed` as an assistant's change, which `undo` can take back.
    /// Nil when nothing changed.
    func keep(_ changed: [ConceptSet], summary: String) -> ConceptSetChange? {
        reload()
        let before = sets
        keep(changed)
        guard let change = ConceptSetChange.between(before, sets, summary: summary) else { return nil }
        if let data = try? JSONEncoder().encode(change) {
            Preferences.set(String(decoding: data, as: UTF8.self), for: Prefs.Families.conceptSetHistory.key(change.id))
        }
        for old in Self.changes().dropFirst(ConceptSetChange.kept) {
            Preferences.reset(Prefs.Families.conceptSetHistory.key(old.id))
        }
        return change
    }

    /// The changes assistants made on this Mac, the newest first.
    nonisolated static func changes() -> [ConceptSetChange] {
        Prefs.Families.conceptSetHistory.rows().values
            .compactMap { value in value.flatMap { try? JSONDecoder().decode(ConceptSetChange.self, from: Data($0.utf8)) } }
            .sorted { $0.at != $1.at ? $0.at > $1.at : $0.id > $1.id }
    }

    /// Takes `change` back. False, and nothing done, when a set it touched
    /// was changed again since.
    func undo(_ change: ConceptSetChange) -> Bool {
        reload()
        guard let back = change.undone(in: sets) else { return false }
        keep(back)
        Preferences.reset(Prefs.Families.conceptSetHistory.key(change.id))
        return true
    }

    /// A new set, after every other, holding `cardIDs` (which leave the set
    /// they were in). Nil for a name with nothing in it, and for no cards.
    @discardableResult
    func create(named name: String, adding cardIDs: [String]) -> ConceptSet? {
        let name = ConceptSets.cleanName(name)
        guard !name.isEmpty, !cardIDs.isEmpty else { return nil }
        reload()
        let made = ConceptSet(id: ConceptSets.newID(), name: name, cardIDs: [], position: ConceptSets.nextPosition(in: sets))
        keep(ConceptSets.adding(cardIDs, to: made.id, in: sets + [made]))
        return sets.first { $0.id == made.id }
    }

    func rename(_ setID: String, to name: String) {
        let name = ConceptSets.cleanName(name)
        guard !name.isEmpty else { return }
        reload()
        keep(sets.map { set in
            var changed = set
            if set.id == setID { changed.name = name }
            return changed
        })
    }

    /// Drops the set; its cards stay, in no set.
    func delete(_ setID: String) {
        reload()
        keep(sets.filter { $0.id != setID })
    }

    func add(_ cardIDs: [String], to setID: String) {
        reload()
        keep(ConceptSets.adding(cardIDs, to: setID, in: sets))
    }

    func remove(_ cardIDs: [String]) {
        reload()
        keep(ConceptSets.removing(cardIDs, from: sets))
    }

    /// Moves a set to where `other` stands among the sets, which makes room
    /// for it: Move Earlier and Move Later pass the set listed next to it, not
    /// the one stored next to it, which may open under a card out of sight.
    func move(_ setID: String, toPlaceOf other: String) {
        reload()
        guard let index = sets.firstIndex(where: { $0.id == other }) else { return }
        keep(ConceptSets.placing(setID, at: index, in: sets))
    }

    /// Opens the set from a card, or no longer does.
    func setOpens(_ setID: String, from cardID: String, _ opens: Bool) {
        reload()
        keep(sets.map { set in
            guard set.id == setID else { return set }
            var changed = set
            changed.opensFrom.removeAll { $0.lowercased() == cardID.lowercased() }
            if opens { changed.opensFrom.append(cardID) }
            return changed
        })
    }
}

/// A set's heading over its cards in Concepts: its name and how many cards
/// it shows. Click the name to rename the set where it stands: Return, or a
/// click on another name, keeps what was typed and Escape the old name. The
/// right-click, and the ⋯ under the pointer, go through the set one card at
/// a time, rename it, move it among the sets or delete it; the cards stay.
/// The run of cards in no set has a heading and no actions.
struct ConceptSetHeading: View {
    struct Actions {
        let goThrough: () -> Void
        /// Shows every set under this one; nil for a set with none.
        let showWeb: (() -> Void)?
        /// Keeps the name typed over the heading.
        let rename: (String) -> Void
        /// Nil for the first set.
        let moveEarlier: (() -> Void)?
        /// Nil for the last.
        let moveLater: (() -> Void)?
        let delete: () -> Void
    }

    let title: String
    let count: Int
    /// How many cards are in the sets that open under this one's cards.
    var deeper = 0
    var actions: Actions?
    @State private var isHovering = false
    @State private var isHoveringName = false
    @State private var isRenaming = false
    @State private var draft = ""
    @FocusState private var nameFocused: Bool

    var body: some View {
        HStack(spacing: 6) {
            if isRenaming {
                nameField
            } else {
                name
                Text(deeper == 0 ? "\(count)" : "\(count), \(deeper) deeper")
                    .zoomedSystemFont(size: 12)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if let actions, !isRenaming {
                SwiftUI.Menu {
                    menuItems(actions)
                } label: {
                    Image(systemName: "ellipsis")
                        .zoomedSystemFont(size: 11, weight: .semibold)
                        .foregroundStyle(.secondary)
                        .frame(width: 24, height: 22)
                        .contentShape(Rectangle())
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .buttonStyle(.hoverWash(cornerRadius: 6, inset: 0, opacity: 0.10))
                .fixedSize()
                .opacity(isHovering ? 1 : 0)
                .help("Set actions")
                .accessibilityLabel("Actions for \(title)")
            }
        }
        .textSelection(.disabled)
        .padding(.horizontal, 8)
        .padding(.top, 18)
        .padding(.bottom, 6)
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .contextMenu {
            if let actions { menuItems(actions) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isHeader)
        .accessibilityLabel(deeper == 0 ? "\(title), \(count)" : "\(title), \(count), \(deeper) deeper")
        .accessibilityIdentifier("space.concepts.setHeading")
    }

    /// The name at rest. A set's name washes under the pointer and takes a
    /// click as "rename this".
    @ViewBuilder
    private var name: some View {
        let label = Text(title)
            .zoomedSystemFont(size: 13, weight: .semibold)
            .lineLimit(1)
            .truncationMode(.tail)
        if actions != nil {
            label
                .background(nameWash(opacity: isHoveringName ? 0.07 : 0))
                .contentShape(Rectangle())
                .onHover { isHoveringName = $0 }
                .onTapGesture { beginRename() }
                .help("Click to rename")
                .accessibilityAddTraits(.isButton)
                .accessibilityHint("Renames the set")
                .accessibilityIdentifier("space.concepts.setHeading.name")
        } else {
            label
        }
    }

    /// The name while it is typed over, in the heading's own type and place.
    private var nameField: some View {
        TextField("Set name", text: $draft)
            .textFieldStyle(.plain)
            .zoomedSystemFont(size: 13, weight: .semibold)
            .focused($nameFocused)
            .background(nameWash(opacity: 0.07))
            .onSubmit { commitRename() }
            .onExitCommand { isRenaming = false }
            .onChange(of: nameFocused) { _, focused in
                if !focused { commitRename() }
            }
            // A click on a card takes the heading away with the grid: what
            // was typed is kept, as it is by a click on another name.
            .onDisappear { commitRename() }
            .accessibilityLabel("Set name")
            .accessibilityIdentifier("space.concepts.setHeading.nameField")
    }

    /// A faint plate behind the name, drawn outside its bounds so the name
    /// does not move when it shows.
    private func nameWash(opacity: Double) -> some View {
        RoundedRectangle(cornerRadius: 5, style: .continuous)
            .fill(Color.primary.opacity(opacity))
            .padding(.horizontal, -5)
            .padding(.vertical, -3)
    }

    private func beginRename() {
        guard actions != nil else { return }
        draft = title
        isHoveringName = false
        isRenaming = true
        nameFocused = true
    }

    private func commitRename() {
        guard isRenaming else { return }
        isRenaming = false
        let name = ConceptSets.cleanName(draft)
        guard !name.isEmpty, name != title else { return }
        actions?.rename(name)
    }

    @ViewBuilder
    private func menuItems(_ actions: Actions) -> some View {
        Button("Go Through One by One", systemImage: "rectangle", action: actions.goThrough)
        if let showWeb = actions.showWeb {
            Button("Show All Sets in This Web", systemImage: "list.bullet.indent", action: showWeb)
        }
        Divider()
        Button("Rename", systemImage: "pencil") { beginRename() }
        if let moveEarlier = actions.moveEarlier {
            Button("Move Earlier", systemImage: "arrow.up", action: moveEarlier)
        }
        if let moveLater = actions.moveLater {
            Button("Move Later", systemImage: "arrow.down", action: moveLater)
        }
        Divider()
        Button("Delete Set", systemImage: "trash", role: .destructive, action: actions.delete)
    }
}

/// A card's place among the sets, in its menu: Add to Set with every set
/// (the one it is in ticked) and New Set, then Remove from Set while it is
/// in one. With several cards chosen it files them all.
struct ConceptSetMenuItems: View {
    let cardIDs: [String]
    let newSet: () -> Void

    var body: some View {
        let store = ConceptSetStore.shared
        let sets = store.sets
        let homes = Set(cardIDs.compactMap { store.home(of: $0)?.id })
        Menu("Add to Set", systemImage: "rectangle.stack") {
            ForEach(sets) { set in
                Button {
                    store.add(cardIDs, to: set.id)
                } label: {
                    if homes == [set.id] {
                        Label(set.name, systemImage: "checkmark")
                    } else {
                        Text(set.name)
                    }
                }
            }
            if !sets.isEmpty { Divider() }
            Button("New Set\u{2026}", systemImage: "plus", action: newSet)
        }
        // The sets that open under one card: a tick on each that does.
        if cardIDs.count == 1, let cardID = cardIDs.first {
            let others = sets.filter { !homes.contains($0.id) }
            if !homes.isEmpty, !others.isEmpty {
                Menu("Sets Under This Card", systemImage: "arrow.turn.down.right") {
                    ForEach(others) { set in
                        Toggle(set.name, isOn: Binding(
                            get: { set.opensFrom.contains { $0.lowercased() == cardID.lowercased() } },
                            set: { store.setOpens(set.id, from: cardID, $0) }
                        ))
                    }
                }
            }
        }
        if !homes.isEmpty {
            Button("Remove from Set", systemImage: "rectangle.stack.badge.minus") {
                store.remove(cardIDs)
            }
        }
    }
}

/// The web an outline is asked for, by the set it starts at.
struct ConceptWebRequest: Identifiable, Equatable {
    let root: String
    /// The set on screen, ticked.
    var current: String?
    var id: String { root }
}

/// A whole web from its top set down, one row a set, each under the card it
/// opens from: the way around a web of hundreds of cards. A click goes through
/// that set; its menu renames it or deletes it, the cards staying.
struct ConceptWebOutline: View {
    let web: ConceptWeb
    let request: ConceptWebRequest
    /// Every card's title, by its id in lower case.
    let titles: [String: String]
    let open: (ConceptSet) -> Void
    let delete: (ConceptSet) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var renaming: ConceptSet?
    @State private var draft = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(web.set(request.root)?.name ?? "")
                .zoomedSystemFont(size: 15, weight: .semibold)
                .lineLimit(2)
                .padding(16)
            List(web.outline(of: request.root)) { row in
                Button { open(row.set) } label: {
                    HStack(spacing: 8) {
                        Text(row.set.name)
                            .zoomedSystemFont(size: 13, weight: row.level == 0 ? .semibold : .regular)
                            .lineLimit(1)
                        Text(detail(of: row))
                            .zoomedSystemFont(size: 12)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        if row.set.id == request.current {
                            Image(systemName: "checkmark")
                                .foregroundStyle(.tint)
                                .accessibilityLabel("On screen")
                        }
                    }
                    // Past a few levels the indent would leave no room for the names.
                    .padding(.leading, CGFloat(min(row.level, 8)) * 18)
                    .frame(minHeight: 28)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button("Rename\u{2026}", systemImage: "pencil") {
                        draft = row.set.name
                        renaming = row.set
                    }
                    Divider()
                    Button("Delete Set", systemImage: "trash", role: .destructive) { delete(row.set) }
                }
            }
            HStack {
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(16)
        }
        .frame(width: 560, height: 520)
        .alert("Rename Set", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }), presenting: renaming) { set in
            TextField("Name", text: $draft)
            Button("Cancel", role: .cancel) {}
            Button("Rename") { ConceptSetStore.shared.rename(set.id, to: draft) }
        }
        .accessibilityIdentifier("space.concepts.web.outlineSheet")
    }

    private func detail(of row: ConceptWeb.Row) -> String {
        let count = row.set.cardIDs.count == 1 ? "1 card" : "\(row.set.cardIDs.count) cards"
        guard let from = row.from, let title = titles[from.lowercased()] else { return count }
        return "\(count), under \u{201C}\(title)\u{201D}"
    }
}

/// A new set's name, asked for, with the cards the set will hold. A set
/// that exists is renamed on its heading (`ConceptSetHeading`).
struct ConceptSetNameRequest: Identifiable, Equatable {
    let id = UUID()
    let cardIDs: [String]

    static func create(adding cardIDs: [String]) -> ConceptSetNameRequest { .init(cardIDs: cardIDs) }
}

private struct ConceptSetNamePrompt: ViewModifier {
    @Binding var request: ConceptSetNameRequest?
    @State private var draft = ""

    func body(content: Content) -> some View {
        content
            .alert(
                "New Set",
                isPresented: Binding(
                    get: { request != nil },
                    set: { if !$0 { request = nil } }
                ),
                presenting: request
            ) { request in
                TextField("Name", text: $draft)
                Button("Cancel", role: .cancel) {}
                Button("Create") {
                    ConceptSetStore.shared.create(named: draft, adding: request.cardIDs)
                    draft = ""
                }
                .disabled(ConceptSets.cleanName(draft).isEmpty)
            }
            .onChange(of: request?.id) { _, _ in
                draft = ""
            }
    }
}

extension View {
    /// Asks for a new set's name while `request` is set.
    func conceptSetNamePrompt(_ request: Binding<ConceptSetNameRequest?>) -> some View {
        modifier(ConceptSetNamePrompt(request: request))
    }
}

// MARK: - Changes asked for, to be made later

/// The Mac's reads and writes of the learner's change requests
/// (`ConceptChangeRequest`), one synced row each. A write lands in this Mac's
/// own store and is queued for the account, so it needs no network and is
/// still there after a quit; a request made or finished on another device
/// arrives with the account's Settings and is read again here.
@MainActor @Observable
final class ConceptRequestStore {
    static let shared = ConceptRequestStore()

    /// Every request, the waiting ones first (`ConceptChangeRequest.listed`).
    private(set) var requests: [ConceptChangeRequest] = []
    @ObservationIgnored private var tokens: [NSObjectProtocol] = []

    private init() {
        // Read after this turn of the run loop: the first view to show a
        // count must not walk the stored preferences while it draws.
        Task { @MainActor [weak self] in self?.reload() }
        let prefix = Prefs.Families.conceptRequest.prefix
        for name in [PreferenceStore.didChangeLocally, PreferenceStore.didChangeRemotely] {
            tokens.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                // Only when a request's row is among the changed ones: the
                // read walks every stored preference.
                if let keys = note.userInfo?[PreferenceStore.changedKeysKey] as? Set<String>,
                   !keys.contains(where: { $0.hasPrefix(prefix) }) { return }
                MainActor.assumeIsolated { self?.reload() }
            })
        }
    }

    var waiting: [ConceptChangeRequest] { requests.filter(\.isPending) }

    /// The requests about one card, the waiting ones first.
    func requests(about cardID: String) -> [ConceptChangeRequest] {
        let key = cardID.lowercased()
        return requests.filter { request in request.cardIDs.contains { $0.lowercased() == key } }
    }

    func reload() {
        let rows = Prefs.Families.conceptRequest.rows()
        let read = ConceptChangeRequest.listed(rows.compactMap { ConceptChangeRequest(id: $0.key, storedValue: $0.value) })
        if read != requests { requests = read }
    }

    /// Keeps what the learner asked. Nil when there are no words or they run
    /// past `ConceptChangeRequest.textLimit`: nothing is cut to fit.
    @discardableResult
    func add(
        text: String,
        about cardIDs: [String] = [],
        sourceID: String? = nil,
        isCard: ((String) -> Bool)? = nil
    ) -> ConceptChangeRequest? {
        guard let request = ConceptChangeRequest.made(text: text, about: cardIDs, sourceID: sourceID, isCard: isCard),
              let stored = request.storedValue else { return nil }
        Preferences.set(stored, for: Prefs.Families.conceptRequest.key(request.id))
        reload()
        return request
    }

    /// Marks a request finished with what was done, and drops the finished
    /// ones past the latest few. Nil when no request has that id; one
    /// already finished is returned as it stands.
    @discardableResult
    func finish(_ id: String, outcome: String?) -> ConceptChangeRequest? {
        guard let request = requests.first(where: { $0.id == id }) else { return nil }
        guard request.isPending else { return request }
        let finished = request.finished(outcome: outcome)
        guard let stored = finished.storedValue else { return nil }
        Preferences.set(stored, for: Prefs.Families.conceptRequest.key(id))
        reload()
        for old in ConceptChangeRequest.outdated(requests) {
            Preferences.reset(Prefs.Families.conceptRequest.key(old.id))
        }
        reload()
        return finished
    }

    func remove(_ id: String) {
        Preferences.reset(Prefs.Families.conceptRequest.key(id))
        reload()
    }
}

/// What a request written in Concepts is about while the list shows one
/// source's cards: the source and those cards, in the order they explain it.
struct ConceptRequestScope: Equatable {
    let sourceID: String
    let sourceTitle: String
    let cardIDs: [String]
}

/// **Request**, on an open concept card, in a pass through cards and in
/// Concepts: the learner says what should change and it is kept until an
/// assistant connected to ForeverLM makes it (product owner, 2026-12-20:
/// "reviewing some concept cards and then i might want to introduce some
/// changes ... then as soon as i have internet again; codex should be able to
/// take that one"). The control carries how many requests wait, so it is the
/// state of the card as much as a way in; its popover holds the field and
/// the requests, waiting and finished. No chat is opened and no model runs.
struct ConceptRequestButton: View {
    /// `icon` is the glyph alone, with how many wait beside it: for a row of
    /// icons (`ConceptViewer`'s controls).
    enum Style { case chip, pill, icon }

    /// The card it is on; nil in Concepts, where a request is about the
    /// cards its words link to, or about `scope`.
    var cardID: String? = nil
    /// Asked when the popover opens, so the list that shows the control
    /// reads nothing for it while it draws.
    var scope: (() -> ConceptRequestScope?)? = nil
    var style: Style = .chip

    @State private var isOpen = false
    @State private var openScope: ConceptRequestScope?

    private var waiting: Int {
        let store = ConceptRequestStore.shared
        return (cardID.map(store.requests(about:)) ?? store.requests).filter(\.isPending).count
    }

    var body: some View {
        let waiting = waiting
        Group {
            switch style {
            case .pill:
                SpaceScopePill(title: waiting == 1 ? "Request" : "Requests", isSelected: isOpen, count: waiting) {
                    open()
                }
            case .chip:
                Button {
                    open()
                } label: {
                    Label(waiting > 0 ? "\(waiting) Waiting" : "Request", systemImage: "text.badge.plus")
                        .zoomedSystemFont(size: 11, weight: .medium)
                        .foregroundStyle(waiting > 0 || isOpen ? Color.primary : Color.secondary)
                        .lineLimit(1)
                        .padding(.horizontal, 6)
                        .frame(height: StudioDesign.Metrics.chromeButtonHeight)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.hoverWash)
                .accessibilityLabel(waiting > 0 ? "Requests, \(waiting) waiting" : "Request a change")
            case .icon:
                Button {
                    open()
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "text.badge.plus")
                        if waiting > 0 {
                            Text("\(waiting)")
                                .monospacedDigit()
                        }
                    }
                    .zoomedSystemFont(size: ConceptControl.glyph, weight: .medium)
                    .foregroundStyle(waiting > 0 || isOpen ? Color.primary : Color.secondary)
                    .padding(.horizontal, waiting > 0 ? 7 : 0)
                    .frame(minWidth: ConceptControl.side, minHeight: ConceptControl.side)
                }
                .buttonStyle(ConceptControl.wash)
                .accessibilityLabel(waiting > 0 ? "Requests, \(waiting) waiting" : "Request a change")
            }
        }
        .help(cardID == nil
              ? "Changes you asked for on your concept cards, made by your assistant when this Mac is online"
              : "Ask for a change to this card: kept here, and made by your assistant when this Mac is online")
        // Not "concept.request.…": that is the prefix of the Setting family
        // the requests are stored in, and check_preference_keys.sh refuses it.
        .accessibilityIdentifier("concept.changeRequest")
        .popover(isPresented: $isOpen, arrowEdge: .bottom) {
            ConceptRequestPanel(cardID: cardID, scope: openScope)
        }
    }

    private func open() {
        openScope = scope?()
        isOpen = true
    }
}

/// The popover: the field, what the request is about, and the requests.
private struct ConceptRequestPanel: View {
    @Environment(StudioViewModel.self) private var vm
    let cardID: String?
    let scope: ConceptRequestScope?

    @State private var words = ""
    /// Whether a request written with a source's cards in view is about them.
    @State private var aboutScope = true
    /// Whether the card's link was just copied, which the glyph shows.
    @State private var copiedLink = false
    @FocusState private var fieldFocused: Bool

    private var store: ConceptRequestStore { .shared }

    private var shown: [ConceptChangeRequest] {
        cardID.map(store.requests(about:)) ?? store.requests
    }

    private var trimmed: String { words.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var isTooLong: Bool { trimmed.count > ConceptChangeRequest.textLimit }

    /// Concept card titles by lowercased id, for drawing a card's link as
    /// its name: read once when the popover opens, not on every keystroke.
    @State private var titles: [String: String] = [:]

    private func readTitles() {
        var read: [String: String] = [:]
        for artifact in vm.artifacts where artifact.isAnimation {
            read[artifact.id.lowercased()] = artifact.title
        }
        titles = read
    }

    var body: some View {
        let shown = shown
        VStack(alignment: .leading, spacing: 10) {
            TextField("What should change?", text: $words, axis: .vertical)
                .lineLimit(2...8)
                .textFieldStyle(.roundedBorder)
                .focused($fieldFocused)
                .accessibilityIdentifier("concept.changeRequest.field")
            HStack(spacing: 8) {
                about(titles: titles)
                Spacer(minLength: 8)
                if isTooLong {
                    Text("\(trimmed.count - ConceptChangeRequest.textLimit) too long")
                        .font(.caption)
                        .foregroundStyle(.errorText)
                        .textSelection(.disabled)
                }
                Button("Save", action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(trimmed.isEmpty || isTooLong)
                    .accessibilityIdentifier("concept.changeRequest.save")
            }
            if !shown.isEmpty {
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(shown) { request in
                            ConceptRequestRow(request: request, titles: titles, ownCardID: cardID) {
                                store.remove(request.id)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 280)
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .padding(14)
        .frame(width: 380)
        // A card's name in a request opens that card in this window.
        .environment(\.openURL, OpenURLAction { url in
            guard let id = ConceptCardLink.cardID(from: url) else { return .systemAction }
            NotificationCenter.default.post(name: .requestOpenStudioEntityLink, object: StudioEntityLink.doc(id))
            return .handled
        })
        .onAppear {
            readTitles()
            store.reload()
            fieldFocused = true
        }
    }

    /// What the request being written is about, as a quiet line: the card it
    /// is on, or the source whose cards are in view, which can be left out.
    @ViewBuilder
    private func about(titles: [String: String]) -> some View {
        if let cardID {
            Label(titles[cardID.lowercased()] ?? "This card", systemImage: ArtifactKind.animation.symbolName)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
                .textSelection(.disabled)
            // The card's link, for pointing at it from another card's
            // request or from a chat: one click, and no network.
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(ConceptCardLink.address(cardID), forType: .string)
                copiedLink = true
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(1.6))
                    copiedLink = false
                }
            } label: {
                Image(systemName: copiedLink ? "checkmark" : "link")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 20, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.hoverWash(cornerRadius: 6, inset: 0))
            .help(copiedLink ? "Copied" : "Copy a link to this card")
            .accessibilityLabel("Copy Link")
            .accessibilityIdentifier("concept.changeRequest.copyLink")
        } else if let scope {
            Toggle(isOn: $aboutScope) {
                Text("The \(scope.cardIDs.count) card\(scope.cardIDs.count == 1 ? "" : "s") about \u{201C}\(scope.sourceTitle)\u{201D}")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .toggleStyle(.checkbox)
            .controlSize(.small)
        }
    }

    private func save() {
        guard !trimmed.isEmpty, !isTooLong else { return }
        let about: [String]
        let sourceID: String?
        if let cardID {
            about = [cardID]
            sourceID = nil
        } else if let scope, aboutScope {
            about = scope.cardIDs
            sourceID = scope.sourceID
        } else {
            about = []
            sourceID = nil
        }
        let known = titles
        guard store.add(text: trimmed, about: about, sourceID: sourceID, isCard: { known[$0.lowercased()] != nil }) != nil
        else { return }
        words = ""
    }
}

/// One request: the learner's words with each card link drawn as the card's
/// name, the cards it was written on, and whether it waits or what was done.
private struct ConceptRequestRow: View {
    @Environment(StudioViewModel.self) private var vm
    let request: ConceptChangeRequest
    let titles: [String: String]
    /// The card the popover is on, which the row does not name again.
    let ownCardID: String?
    let remove: () -> Void
    @State private var isHovering = false

    /// The cards the request was written on that its words do not link to.
    private var attached: [String] {
        let linked = Set(
            ConceptCardLink.cardIDs(in: request.text, isCard: { titles[$0.lowercased()] != nil }).map { $0.lowercased() }
        )
        return request.cardIDs.filter { !linked.contains($0.lowercased()) && $0.lowercased() != ownCardID?.lowercased() }
    }

    private var words: AttributedString {
        let markdown = request.markdown { titles[$0.lowercased()] }
        return (try? AttributedString(
            markdown: markdown,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        )) ?? AttributedString(request.text)
    }

    private var aboutLine: String? {
        if let sourceID = request.sourceID {
            let count = request.cardIDs.count
            let name = vm.conceptSourceTitle(sourceID).map { " about \u{201C}\($0)\u{201D}" } ?? ""
            return "The \(count) card\(count == 1 ? "" : "s")\(name)"
        }
        let names = attached.map { titles[$0.lowercased()] ?? "Missing card" }
        return names.isEmpty ? nil : names.joined(separator: " \u{00B7} ")
    }

    private var status: String {
        if let doneAt = request.doneAt {
            return "Done \(Self.relative.localizedString(for: doneAt, relativeTo: Date()))"
        }
        return "Waiting \u{00B7} asked \(Self.relative.localizedString(for: request.at, relativeTo: Date()))"
    }

    private static let relative: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter
    }()

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: request.isPending ? "clock" : "checkmark.circle.fill")
                .font(.system(size: 12))
                .foregroundStyle(request.isPending ? Color.secondary : Color.green)
                .frame(width: 16, height: 16)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(words)
                    .font(.system(size: 12.5))
                    .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                if let aboutLine {
                    Text(aboutLine)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .textSelection(.disabled)
                }
                if let outcome = request.outcome {
                    Text(outcome)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(status)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .textSelection(.disabled)
            }
            Button(action: remove) {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 20, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.hoverWash(cornerRadius: 6, inset: 0))
            .opacity(isHovering ? 1 : 0)
            .help(request.isPending ? "Take this request back" : "Remove")
            .accessibilityLabel(request.isPending ? "Take this request back" : "Remove")
        }
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .contextMenu {
            Button(request.isPending ? "Take This Request Back" : "Remove", systemImage: "xmark", action: remove)
        }
        .accessibilityIdentifier(request.isPending ? "concept.changeRequest.waiting" : "concept.changeRequest.done")
    }
}
#endif

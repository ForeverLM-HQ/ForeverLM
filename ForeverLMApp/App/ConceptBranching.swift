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

/// The cards an open card is linked to, under its picture: how each stands
/// to it and its title, each opening that card.
struct ConceptLinkStrip: View {
    let neighbours: [ConceptNeighbour]
    let open: (String) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                Text("Linked")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .padding(.trailing, 2)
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
}
#endif

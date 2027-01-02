#if os(macOS)
import AppKit
import SwiftUI

// MARK: - Changing a deck by hand
//
// The few simple things a presentation app does with its slides (product owner,
// 2027-01-01: "i don't need ALL powerpoints many features but a few key simple
// ones i do need"): several slides moved, removed, copied and pasted at once,
// slides put in a deck, and the deck shown on the whole display.

/// Slides copied or cut in a deck, with what is under them.
struct LibraryDeckCopied: Codable {
    struct Item: Codable {
        let id: String
        let level: Int
    }

    let slides: [Item]
    /// The cards they are on a canvas.
    let refs: [String]

    private static let type = NSPasteboard.PasteboardType("com.foreverlm.deck-copied-slides")

    static func isOn(_ pasteboard: NSPasteboard) -> Bool { pasteboard.availableType(from: [type]) != nil }
    /// Whether ⌘V in a deck may have slides to put there.
    static var canPaste: Bool { isOn(.general) || KnowledgeMapOutside.Copied.isOn(.general) }

    init(_ entries: [LibraryDeck.Entry], refs: [String]) {
        slides = entries.map { Item(id: $0.slideID, level: $0.level) }
        self.refs = refs
    }

    init?(pasting pasteboard: NSPasteboard) {
        guard let data = pasteboard.data(forType: Self.type), let copied = try? JSONDecoder().decode(Self.self, from: data) else { return nil }
        self = copied
    }

    var entries: [LibraryDeck.Entry] { slides.map { .init($0.id, level: $0.level) } }

    func write(to pasteboard: NSPasteboard) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        pasteboard.clearContents()
        pasteboard.setData(data, forType: Self.type)
    }
}

extension StudioViewModel {
    /// The most slides one paste or Duplicate makes anew.
    private static let deckCopyLimit = 100

    // MARK: With Undo

    /// Changes which slides are in a deck, their order and its sections, as one step of
    /// Undo named `name`, which shows `slideID` in `window`. False when nothing changed.
    @discardableResult
    func editDeck(
        _ deckID: String, _ name: String, showing slideID: String? = nil, undo: UndoManager?, in window: StudioWindowState?,
        _ change: (inout LibraryDeck) -> Void
    ) -> Bool {
        refreshLibraryDecksFromRows()
        guard let before = libraryDecks.deck(deckID) else { return false }
        var changed = before
        change(&changed)
        changed.names = changed.heldNames
        guard changed.entries != before.entries || changed.names != before.heldNames else { return false }
        guard changed.entries.count <= LibraryDecks.slideLimit else {
            showToast("A deck holds at most \(LibraryDecks.slideLimit) slides")
            return false
        }
        guard let after = updateLibraryDeck(deckID, { $0 = changed }) else { return false }
        offerDeckUndo(from: after, to: before, name, showing: slideID, undo: undo, in: window)
        return true
    }

    private func offerDeckUndo(
        from now: LibraryDeck, to then: LibraryDeck, _ name: String, showing slideID: String?, undo: UndoManager?, in window: StudioWindowState?
    ) {
        undo?.registerUndo(withTarget: self) { [weak undo, weak window] vm in
            MainActor.assumeIsolated {
                vm.refreshLibraryDecksFromRows()
                // Never over what an assistant or another Mac did meanwhile.
                guard let deck = vm.libraryDecks.deck(now.id), deck.entries == now.entries, deck.heldNames == now.heldNames else {
                    vm.showToast("This deck has changed since, so that can\u{2019}t be undone")
                    return
                }
                vm.updateLibraryDeck(now.id) {
                    $0.replace(with: then.entries)
                    $0.names = then.names
                }
                if let window, let slideID, then.index(of: slideID) != nil { vm.showSlide(slideID, inDeck: then.id, in: window) }
                // ⇧⌘Z does it again.
                vm.offerDeckUndo(from: then, to: now, name, showing: slideID, undo: undo, in: window)
            }
        }
        undo?.setActionName(name)
    }

    // MARK: New decks, and slides into them

    /// **New Deck**: empty, in the space on screen when it is one, and opened.
    func makeAndOpenDeck(inPageSpace spaceID: String?, in window: StudioWindowState?) {
        openLibraryDeck(createLibraryDeck(named: nil, inPageSpace: spaceID).id, in: window)
    }

    /// The decks slides can be added to, the one changed last first.
    func decksToAddTo(except deckID: String? = nil) -> [LibraryDeck] {
        listedLibraryDecks.filter { !$0.isTrashed && $0.id != deckID }.sorted { $0.updatedAt > $1.updatedAt }
    }

    /// **Add to Deck**: the slides at its end; one it holds already stays where it is.
    func addSlides(_ entries: [LibraryDeck.Entry], toDeck deckID: String) {
        refreshLibraryDecksFromRows()
        guard let deck = libraryDecks.deck(deckID), !deck.isTrashed else {
            showToast("That deck is no longer in your Space")
            return
        }
        let new = LibraryDeck.entries(entries) { deck.index(of: $0) == nil }
        guard !new.isEmpty else {
            showToast(entries.count == 1 ? "That slide is already in \(deck.name)" : "Those slides are already in \(deck.name)")
            return
        }
        guard editDeck(deckID, "Add to Deck", undo: nil, in: nil, { $0.insert(new, at: .end) }) else { return }
        showToast(new.count == 1 ? "Added to \(deck.name)" : "Added \(new.count) slides to \(deck.name)")
    }

    // MARK: Copy, paste, duplicate

    func copySlides(_ entries: [LibraryDeck.Entry]) {
        let refs = entries.compactMap { (slide(id: $0.slideID) ?? conceptSlidesByID[$0.slideID])?.ref }
        LibraryDeckCopied(entries, refs: refs).write(to: .general)
    }

    /// What ⌘V puts in a deck: slides copied in a deck, or on a canvas.
    func copiedDeckEntries() -> [LibraryDeck.Entry] {
        if let copied = LibraryDeckCopied(pasting: .general) { return copied.entries }
        return KnowledgeMapOutside.Copied(pasting: .general).map { deckEntries(in: $0.layout) } ?? []
    }

    /// Puts slides in a deck at `place`, else at its end. A slide it does
    /// not hold is the same slide there, as on a canvas; one it holds comes as
    /// a new slide that can be changed on its own. Answers with the first.
    func pasteSlides(
        _ entries: [LibraryDeck.Entry], intoDeck deckID: String, at place: LibraryDeck.Place, named name: String,
        undo: UndoManager?, in window: StudioWindowState?
    ) async -> String? {
        guard let deck = libraryDecks.deck(deckID), !deck.isTrashed, !entries.isEmpty else { return nil }
        // A concept card keeps its words, grades and links under its own id: there is one of it.
        let here = LibraryDeck.entries(entries) { id in
            slide(id: id) != nil || conceptSlidesByID[id] != nil && deck.index(of: id) == nil
        }
        let again = here.map(\.slideID).filter { deck.index(of: $0) != nil }
        guard !here.isEmpty else {
            showToast("Those slides can\u{2019}t be copied here")
            return nil
        }
        guard again.count <= Self.deckCopyLimit else {
            showToast("That would copy \(again.count) slides. Up to \(Self.deckCopyLimit) can be copied at a time.")
            return nil
        }
        var copies: [String: String] = [:]
        if !again.isEmpty {
            if again.count > 10 { showToast("Copying \(again.count) slides\u{2026}") }
            do {
                copies = try await newSlides(copying: again)
            } catch {
                showToast("Nothing was copied: \(error.localizedDescription)")
                return nil
            }
        }
        let new = here.map { LibraryDeck.Entry(copies[$0.slideID] ?? $0.slideID, level: $0.level) }
        guard editDeck(deckID, name, undo: undo, in: window, { deck in
            // The slide it was to follow may have gone meanwhile.
            if !deck.insert(new, at: place) { deck.insert(new, at: .end) }
        }) else { return nil }
        return new.first?.slideID
    }

    /// Makes a slide of its own out of each, with the same page, files, title,
    /// sources and speaker notes. All of them are made, or none.
    private func newSlides(copying ids: [String]) async throws -> [String: String] {
        // With the words just typed on them.
        await SlideWordsQueue.settle()
        var made: [String: String] = [:]
        do {
            for id in ids {
                guard let slide = slide(id: id), let files = try await storage.localSiteFiles(artifactID: slide.id), !files.isEmpty else {
                    throw ArtifactError.unavailable(id)
                }
                let page = files.first { $0.path == LocalSite.entryFile }.flatMap { String(data: $0.data, encoding: .utf8) } ?? ""
                made[id] = try await storage.saveLocalSite(
                    artifactID: nil, title: slide.title.isEmpty ? Slide.kindName : slide.title, files: files,
                    textCopy: LocalSite.visibleText(ofHTML: page), kind: .slide, sourceIDs: slide.sourceIDs
                ).id.lowercased()
            }
            try await reloadSlides()
        } catch {
            for id in made.values { try? await storage.deleteArtifact(id) }
            throw error
        }
        for (id, copy) in made {
            if let notes = slideNotes.text(of: id) { setSlideNotes(notes, of: copy) }
        }
        return made
    }
}

/// **Add to Deck ▸**: the decks changed last, every other one under All Decks,
/// and New Deck…. The slides go in at the end, with what is under them.
struct AddToDeckMenu: View {
    @Environment(StudioViewModel.self) private var vm
    let entries: [LibraryDeck.Entry]
    /// The deck they are in.
    let deckID: String?

    static let shown = 12

    var body: some View {
        let decks = vm.decksToAddTo(except: deckID)
        if vm.activeTeamID == nil {
            Menu("Add to Deck", systemImage: Slide.symbolName) {
                ForEach(decks.prefix(Self.shown)) { deck in row(deck) }
                if decks.count > Self.shown {
                    Menu("All Decks") {
                        ForEach(decks.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }) { deck in row(deck) }
                    }
                }
                if !decks.isEmpty { Divider() }
                Button("New Deck\u{2026}") { LibraryDeckNamePrompt.ask { vm.addSlides(entries, toDeck: vm.createLibraryDeck(named: $0).id) } }
            }
        }
    }

    private func row(_ deck: LibraryDeck) -> some View {
        Button(deck.name) { vm.addSlides(entries, toDeck: deck.id) }
    }
}

@MainActor
enum LibraryDeckNamePrompt {
    static func ask(
        _ title: String = "New Deck", name: String = "", usual: String = LibraryDecks.newName, button: String = "Create",
        then create: @escaping (String) -> Void
    ) {
        let alert = NSAlert()
        alert.messageText = title
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.stringValue = name
        field.placeholderString = usual
        alert.accessoryView = field
        alert.addButton(withTitle: button)
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        let finish: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .alertFirstButtonReturn else { return }
            create(LibraryDecks.cleanedName(field.stringValue) ?? usual)
        }
        if let window = NSApp.keyWindow ?? NSApp.mainWindow {
            alert.beginSheetModal(for: window, completionHandler: finish)
        } else {
            AppModal.show(alert, then: finish)
        }
    }
}

// MARK: - On the whole display

/// A deck's slides on the whole display, each its own live page, in the window
/// a talk's slides fill (`SlideFullScreen`).
struct LibraryDeckPresentation: View {
    let show: SlideFullScreen
    let slides: [Slide]
    let onLink: (URL) -> Void

    @State private var card: LibraryDeckCard?
    @State private var liveAddress: String?

    var body: some View {
        SlideFullScreenChrome(show: show) {
            if let slide = slides[safe: show.index] {
                let id = slide.id.lowercased()
                ZStack {
                    LibraryDeckStage(
                        address: card?.figure?.liveAddress, title: slide.title,
                        // The window hears every key first.
                        onKey: { _ in }, onLink: onLink, onShown: { liveAddress = $0 }, menu: { nil }, dragged: { nil },
                        onClick: { show.step(1) }
                    )
                    if card?.slideID != id || card?.figure?.liveAddress != liveAddress {
                        LibraryDeckStagePicture(slide: slide, behind: .black)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                    if let card, card.slideID == id, card.figure == nil {
                        Text("This slide is not on this Mac yet.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
                .task(id: LibraryDeckCard.Key(slide)) {
                    let figure = await LibraryDeckCard.figure(of: slide)
                    guard !Task.isCancelled else { return }
                    card = LibraryDeckCard(slideID: id, figure: figure)
                    for near in [show.index + 1, show.index - 1] where slides.indices.contains(near) {
                        guard !Task.isCancelled else { return }
                        await LibraryDeckPictures.prepare(slides[near])
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Slide \(show.index + 1) of \(slides.count)")
            }
        }
    }
}
#endif

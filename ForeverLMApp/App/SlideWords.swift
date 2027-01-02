#if os(macOS)
import AppKit
import SwiftUI
import WebKit

// MARK: - Changing the words on a slide
//
// A double-click on words of the slide shown large puts the cursor in them
// (product owner, 2027-01-01: "edit words on a slide"). The slide is a page of
// its own, so the change is made in its source: only words that stand there as
// they are read can be changed. The page names the runs of text, the app looks
// whether the file has them, and only then can they be typed in.

/// The slide whose words may be changed, as the stage asks for it.
@MainActor
struct SlideWordsEditing {
    let slideID: String
    /// Whether the slide's file has these runs; says so itself when it has not.
    let begin: ([SiteTextEdit.Run]) async -> Bool
    /// Tells `failed` when the slide keeps its old words.
    let save: ([SiteTextEdit.RunChange], _ failed: @escaping () -> Void) -> Void
    /// A picture was double-clicked.
    let isPicture: () -> Void
}

enum SlideWords {
    /// A slide's page and name, as Undo puts them back.
    struct State: Equatable, Sendable {
        var html: String
        var title: String
    }

    /// The slide with its words changed; nil when they are not in its source. Words
    /// that are its title change its name too, and what the page calls it.
    static func changing(_ changes: [SiteTextEdit.RunChange], in state: State) -> State? {
        guard var html = SiteTextEdit.changing(changes.filter(\.isChange), inHTML: state.html) else { return nil }
        let old = SiteTextEdit.collapsed(state.title)
        guard let title = title(old, after: changes), title != old else { return State(html: html, title: state.title) }
        let was = attribute(old), now = attribute(title)
        for name in ["data-canvas", "aria-label"] {
            html = html.replacingOccurrences(of: "\(name)=\"\(was)\"", with: "\(name)=\"\(now)\"")
        }
        html = html.replacingOccurrences(of: "<title>\(SiteTextEdit.encoded(old))</title>", with: "<title>\(SiteTextEdit.encoded(title))</title>")
        return State(html: html, title: title)
    }

    /// The title once `changes` are made: when they are all of it, or one line of
    /// a title that stands on two. Nil when it is not among them, or nothing of it is left.
    private static func title(_ title: String, after changes: [SiteTextEdit.RunChange]) -> String? {
        let old = SiteTextEdit.collapsed(changes.map(\.run.text).joined(separator: " "))
        let new = SiteTextEdit.collapsed(changes.map(\.new).joined(separator: " "))
        guard !old.isEmpty, !new.isEmpty else { return nil }
        if title == old { return new }
        guard old.split(separator: " ").count >= 3 else { return nil }
        if title.hasPrefix(old + " ") { return new + String(title.dropFirst(old.count)) }
        if title.hasSuffix(" " + old) { return String(title.dropLast(old.count)) + new }
        return nil
    }

    private static func attribute(_ text: String) -> String {
        SiteTextEdit.encoded(text).replacingOccurrences(of: "\"", with: "&quot;")
    }

    // MARK: What the page says

    static func runs(_ body: Any?) -> [SiteTextEdit.Run] {
        (body as? [[String: Any]] ?? []).compactMap(run)
    }

    static func changes(_ body: Any?) -> [SiteTextEdit.RunChange] {
        (body as? [[String: Any]] ?? []).compactMap { row in
            guard let run = run(row), let new = row["new"] as? String else { return nil }
            return SiteTextEdit.RunChange(run: run, new: new, joinsLine: row["joins"] as? Bool == true)
        }
    }

    private static func run(_ row: [String: Any]) -> SiteTextEdit.Run? {
        guard let text = row["text"] as? String, let index = (row["index"] as? NSNumber)?.intValue,
              let count = (row["count"] as? NSNumber)?.intValue else { return nil }
        return SiteTextEdit.Run(text: text, index: index, count: count)
    }

    /// In a slide's frame. A double-click on words asks the app about them
    /// (`{foreverlmDeckWords: {runs}}`) and waits for `{foreverlmDeckEdit: true}`.
    /// Then those words are typed in where they stand: a line of HTML itself, a
    /// line of an SVG drawing in a field laid over it. Every letter is told
    /// (`{foreverlmDeckWordsNow: {changes, done}}`), so nothing typed is lost when
    /// the page goes. Return starts a new line, as in PowerPoint; in a drawing, whose
    /// lines stand where they were put, it ends the typing. So do Escape, Tab and a
    /// click elsewhere, and what was typed is kept.
    static let script = """
    (function () {
      if (window === window.top) return;
      var RAW = 'script,style,title,noscript,template,textarea';
      var OWN = 'a[href],button,input,textarea,select,option,summary,label,video,audio,iframe,[contenteditable],[role="button"],[role="slider"],[role="tab"]';
      var asked = null, editing = null, typedOn = false;
      function tell(message) { try { window.parent.postMessage(message, '*'); } catch (e) {} }
      function plain(text) { return text.replace(/\\s+/g, ' ').trim(); }
      function texts(root) {
        var walk = document.createTreeWalker(root, NodeFilter.SHOW_TEXT), out = [], node;
        while ((node = walk.nextNode())) if (plain(node.data) && !node.parentElement.closest(RAW)) out.push(node);
        return out;
      }
      function over(node, x, y) {
        var range = document.createRange();
        range.selectNodeContents(node);
        return Array.prototype.some.call(range.getClientRects(), function (r) {
          return x >= r.left - 1 && x <= r.right + 1 && y >= r.top && y <= r.bottom;
        });
      }
      function wordsAt(el, x, y) {
        var at = document.caretRangeFromPoint && document.caretRangeFromPoint(x, y), node = at && at.startContainer;
        if (node && node.nodeType === 3 && plain(node.data) && over(node, x, y)) return node;
        // Where text can't be selected there is no caret.
        return texts(el).find(function (node) { return over(node, x, y); }) || null;
      }
      function blockOf(node) {
        var el = node.parentElement;
        while (el.parentElement && el !== document.body && getComputedStyle(el).display === 'inline') el = el.parentElement;
        return el;
      }
      // The whole line or paragraph when it is only words, else the words alone.
      function around(node) {
        if (node.parentElement.namespaceURI === 'http://www.w3.org/2000/svg') return { svg: node.parentElement, nodes: [node] };
        var block = blockOf(node), nodes = texts(block);
        var whole = block !== document.body && !block.querySelector(OWN + ',img,svg,canvas,picture') &&
          nodes.every(function (n) { return blockOf(n) === block; });
        return whole ? { block: block, nodes: nodes } : { nodes: [node] };
      }
      window.addEventListener('dblclick', function (event) {
        if (event.button !== 0 || event.defaultPrevented || editing) return;
        var el = event.composedPath()[0];
        if (el && el.nodeType === 3) el = el.parentElement;
        if (!el || !el.closest || el.getRootNode() !== document || el.closest(OWN)) return;
        var node = wordsAt(el, event.clientX, event.clientY);
        if (!node) {
          if (/^(img|image|canvas|picture)$/i.test(el.tagName)) tell({ foreverlmDeckWords: { picture: true } });
          return;
        }
        if (node.parentElement.closest(OWN)) return;
        var all = texts(document), place = around(node);
        place.runs = place.nodes.map(function (n) {
          var text = plain(n.data), same = all.filter(function (m) { return plain(m.data) === text; });
          return { text: text, index: same.indexOf(n), count: same.length };
        });
        place.was = place.nodes.map(function (n) { return n.data; });
        place.node = node;
        // The line breaks there are, each with the words it stands before, and the gaps between tags.
        place.breaks = !place.block ? [] : Array.prototype.map.call(place.block.querySelectorAll('br'), function (br) {
          return { el: br, before: place.nodes.findIndex(function (n) { return br.compareDocumentPosition(n) & Node.DOCUMENT_POSITION_FOLLOWING; }) };
        });
        place.gaps = [];
        if (place.block) {
          var walk = document.createTreeWalker(place.block, NodeFilter.SHOW_TEXT), gap;
          while ((gap = walk.nextNode())) if (!plain(gap.data)) place.gaps.push(gap);
        }
        asked = place;
        tell({ foreverlmDeckWords: { runs: place.runs } });
      });

      function begin(place) {
        if (!place || editing || !place.nodes.every(function (n, i) { return n.isConnected && n.data === place.was[i]; })) {
          tell({ foreverlmDeckWordsNow: { changes: [], done: true } });
          return;
        }
        var selection = getSelection(), field, restore;
        var chosen = selection.rangeCount && place.node.parentElement.contains(selection.anchorNode) ? selection.getRangeAt(0).cloneRange() : null;
        if (place.svg) {
          field = overlay(place);
          var shown = place.svg.style.visibility;
          place.svg.style.visibility = 'hidden';
          restore = function () {
            if (place.nodes[0].isConnected) place.nodes[0].data = field.textContent;
            place.svg.style.visibility = shown;
            field.remove();
          };
          chosen = null;
        } else if (place.block) {
          field = place.block;
          var style = field.getAttribute('style'), editable = field.getAttribute('contenteditable');
          restore = function () {
            if (style === null) field.removeAttribute('style'); else field.setAttribute('style', style);
            if (editable === null) field.removeAttribute('contenteditable'); else field.setAttribute('contenteditable', editable);
          };
        } else {
          field = document.createElement('span');
          place.node.parentNode.insertBefore(field, place.node);
          field.append(place.node);
          restore = function () { field.replaceWith.apply(field, Array.prototype.slice.call(field.childNodes)); };
        }
        // As the slide has it: a field being typed in may keep spaces and breaks as they are.
        var spaces = place.svg ? 'pre' : getComputedStyle(field).whiteSpace;
        // The file's own line ends are spaces here, so one in the text is one typed in.
        if (!/^(pre|break)/.test(spaces)) place.nodes.concat(place.gaps).forEach(function (n) { if (/\\n/.test(n.data)) n.data = n.data.replace(/\\s+/g, ' '); });
        field.setAttribute('contenteditable', 'plaintext-only');
        [['user-select', 'text'], ['-webkit-user-select', 'text'], ['cursor', 'text'], ['outline', '2px solid #0a84ff'],
         ['outline-offset', '4px'], ['border-radius', '2px'], ['white-space', spaces]].forEach(function (s) { field.style.setProperty(s[0], s[1], 'important'); });
        editing = { place: place, field: field, restore: restore, breaks: !/^(pre|break)/.test(spaces) };
        // The slide's own keys and clicks are not for its words.
        ['keydown', 'keyup', 'keypress', 'click', 'dblclick', 'mousedown', 'mouseup', 'pointerdown', 'pointerup', 'touchstart'].forEach(function (name) {
          field.addEventListener(name, still);
        });
        field.addEventListener('keydown', key);
        field.addEventListener('paste', paste);
        field.addEventListener('input', input);
        field.addEventListener('blur', finish);
        field.focus({ preventScroll: true });
        selection.removeAllRanges();
        if (!chosen) {
          chosen = document.createRange();
          chosen.selectNodeContents(field);
        }
        selection.addRange(chosen);
      }
      function overlay(place) {
        var el = place.svg, style = getComputedStyle(el), m = el.getScreenCTM(), range = document.createRange();
        range.selectNodeContents(place.nodes[0]);
        var r = range.getBoundingClientRect(), scale = Math.hypot(m.a, m.b), turn = Math.atan2(m.b, m.a);
        var from = Math.abs(turn) > .01 ? .5 : style.textAnchor === 'middle' ? .5 : style.textAnchor === 'end' ? 1 : 0;
        var field = document.createElement('div');
        field.textContent = plain(place.nodes[0].data);
        var looks = {
          all: 'initial', position: 'fixed', 'z-index': '2147483647', 'white-space': 'pre', 'min-width': '.5em',
          left: r.left + r.width * from + 'px', top: r.top + r.height / 2 + 'px',
          transform: 'translate(' + -from * 100 + '%,-50%) rotate(' + turn + 'rad)',
          'font-family': style.fontFamily, 'font-weight': style.fontWeight, 'font-style': style.fontStyle,
          'font-size': parseFloat(style.fontSize) * scale + 'px',
          'letter-spacing': style.letterSpacing === 'normal' ? 'normal' : parseFloat(style.letterSpacing) * scale + 'px',
          color: /^(rgb|#|color)/.test(style.fill) ? style.fill : '#000'
        };
        Object.keys(looks).forEach(function (name) { field.style.setProperty(name, looks[name], 'important'); });
        document.documentElement.append(field);
        return field;
      }
      function still(event) { event.stopPropagation(); }
      function key(event) {
        if (event.isComposing || event.keyCode === 229) return;
        if (event.key !== 'Enter' && event.key !== 'Escape' && event.key !== 'Tab') return;
        event.preventDefault();
        if (event.key === 'Enter' && editing.breaks) {
          document.execCommand('insertLineBreak');
          return;
        }
        typedOn = event.key !== 'Escape';
        finish();
      }
      // Who types on after Return or Tab ended it means the words, not the slide:
      // until another key or a click, these neither turn the page nor delete it.
      window.addEventListener('keydown', function (event) {
        if (!typedOn || editing || event.key.length === 1 && event.key !== ' ') return;
        if (/^( |Backspace|Delete)$/.test(event.key)) { event.preventDefault(); event.stopImmediatePropagation(); } else typedOn = false;
      }, true);
      window.addEventListener('pointerdown', function () { typedOn = false; }, true);
      function paste(event) {
        event.preventDefault();
        document.execCommand('insertText', false, event.clipboardData.getData('text/plain').replace(/\\s+/g, ' '));
      }
      function input() { if (editing) tell({ foreverlmDeckWordsNow: { changes: changes(), done: false } }); }
      // What each run reads now, a line break typed in as a newline. Words in a new
      // node belong to the run beside them, else to the one before.
      function changes() {
        var place = editing.place, now = place.nodes.map(function () { return ''; }), at = 0;
        function isNew(node) {
          return node.nodeName === 'BR' ? !place.breaks.some(function (b) { return b.el === node; }) : node.nodeType === 3 && place.nodes.indexOf(node) < 0;
        }
        function owner(node) {
          for (var way of ['previousSibling', 'nextSibling']) {
            var by = node[way];
            while (by && isNew(by)) by = by[way];
            var own = by ? place.nodes.indexOf(by) : -1;
            if (own >= 0) return own;
          }
          return at;
        }
        var walk = document.createTreeWalker(editing.field, NodeFilter.SHOW_TEXT | NodeFilter.SHOW_ELEMENT), node;
        while ((node = walk.nextNode())) {
          if (node.nodeType !== 3 && (node.nodeName !== 'BR' || !isNew(node))) continue;
          if (place.gaps.indexOf(node) >= 0 && !plain(node.data)) continue;
          var own = place.nodes.indexOf(node);
          at = own >= 0 ? own : owner(node);
          now[at] += node.nodeType === 3 ? (editing.breaks ? node.data.replace(/[^\\S\\n]+/g, ' ') : node.data.replace(/\\s+/g, ' ')) : '\\n';
        }
        // A break with nothing after it is only where the caret stands.
        var last = now.length - 1;
        while (last > 0 && !plain(now[last])) last--;
        now[last] = now[last].replace(/\\s+$/, function (end) { return end.indexOf('\\n') < 0 ? end : ''; });
        return place.runs.map(function (run, i) {
          var was = place.was[i], text = now[i].split('\\n').map(plain).join('\\n');
          if (text && /^ /.test(now[i]) && !/^\\s/.test(was) && i > 0) text = ' ' + text;
          if (text && / $/.test(now[i]) && !/\\s$/.test(was) && i < now.length - 1) text += ' ';
          var breaks = i > 0 ? place.breaks.filter(function (b) { return b.before === i; }) : [];
          var joins = breaks.length > 0 && breaks.every(function (b) { return !b.el.isConnected; });
          return { text: run.text, index: run.index, count: run.count, new: text, joins: joins };
        });
      }
      // A line end typed as a letter of the text, as a break the page shows.
      function breakLines(node) {
        for (var at; node.isConnected && (at = node.data.indexOf('\\n')) >= 0;) {
          var rest = node.splitText(at);
          rest.deleteData(0, 1);
          rest.before(document.createElement('br'));
          node = rest;
        }
      }
      function finish() {
        if (!editing) return;
        var left = editing, made = changes();
        editing = null;
        ['blur', 'input', 'paste', 'keydown'].forEach(function (name) {
          left.field.removeEventListener(name, { blur: finish, input: input, paste: paste, keydown: key }[name]);
        });
        ['keydown', 'keyup', 'keypress', 'click', 'dblclick', 'mousedown', 'mouseup', 'pointerdown', 'pointerup', 'touchstart'].forEach(function (name) {
          left.field.removeEventListener(name, still);
        });
        if (left.breaks) texts(left.field).concat(left.place.gaps).forEach(breakLines);
        left.restore();
        getSelection().removeAllRanges();
        if (document.activeElement && document.activeElement !== document.body) document.activeElement.blur();
        tell({ foreverlmDeckWordsNow: { changes: made, done: true } });
      }
      window.addEventListener('message', function (event) {
        if (event.source !== window.parent || !event.data || typeof event.data !== 'object' || !('foreverlmDeckEdit' in event.data)) return;
        if (event.data.foreverlmDeckEdit === 'finish') { asked = null; finish(); return; }
        var place = asked;
        asked = null;
        if (event.data.foreverlmDeckEdit === true) begin(place);
      });
    })();
    """
}

/// Whether the words of a deck's slide are being typed in. Every key is then the
/// words' own: none turns the page or changes the deck.
@MainActor
@Observable
final class SlideWordsTyping {
    fileprivate(set) var isOn = false
    /// Ends it and keeps what was typed.
    @ObservationIgnored var end: () -> Void = {}
    /// The last key the slide's page was given.
    @ObservationIgnored fileprivate var lastKey: TimeInterval?

    /// The answer to a key that came to the deck meanwhile. The page hands back keys it
    /// took too (a space that accepts a spelling correction): those go no further.
    var keyAnswer: KeyPress.Result {
        lastKey != nil && NSApp.currentEvent?.timestamp == lastKey ? .handled : .ignored
    }
}

/// A slide's web view. While its words are typed in, ⌘Z takes back the typing;
/// after that the change is one step of the deck's own Undo.
final class SlideStageWebView: WKWebView {
    var isTyping = false {
        didSet {
            guard isTyping != oldValue else { return }
            typing.removeAllActions()
            words?.isOn = isTyping
            // The caret is in the page, so the keys go there.
            if isTyping, window?.firstResponder !== self { window?.makeFirstResponder(self) }
        }
    }
    var words: SlideWordsTyping?
    private let typing = UndoManager()

    override var undoManager: UndoManager? { isTyping ? typing : super.undoManager }

    override func keyDown(with event: NSEvent) {
        words?.lastKey = event.timestamp
        super.keyDown(with: event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting(.capsLock)
        guard isTyping, window?.firstResponder === self || (window?.firstResponder as? NSView)?.isDescendant(of: self) == true,
              event.charactersIgnoringModifiers?.lowercased() == "z", flags == .command || flags == [.command, .shift] else {
            return super.performKeyEquivalent(with: event)
        }
        if flags == .command { typing.undo() } else { typing.redo() }
        return true
    }
}

extension StudioViewModel {
    /// What a double-click on a slide's words does in a deck; nil where nothing can be changed.
    func wordsEditing(of slide: Slide, inDeck deck: LibraryDeck, undo: UndoManager?, in window: StudioWindowState?) -> SlideWordsEditing? {
        guard !slide.isCard, !deck.isTrashed, !isActiveLibraryReadOnly, activeTeamID == nil else { return nil }
        let id = slide.id, deckID = deck.id
        return SlideWordsEditing(
            slideID: id,
            begin: { [weak self] runs in
                guard let self, let state = await self.slideWords(id) else { return false }
                let holds = await Task.detached(priority: .userInitiated) { SiteTextEdit.holds(runs, inHTML: state.html) }.value
                if !holds { self.showToast("These words are drawn by the slide itself. Ask an assistant to change them.") }
                return holds
            },
            save: { [weak self, weak undo, weak window] changes, failed in
                self?.changeSlideWords(changes, on: id, inDeck: deckID, undo: undo, in: window, failed: failed)
            },
            isPicture: { [weak self] in
                self?.showToast("This is a picture, so its words can\u{2019}t be changed here. An assistant can make the slide again with words you can change.")
            }
        )
    }

    private func slideWords(_ slideID: String) async -> SlideWords.State? {
        guard let slide = slide(id: slideID),
              let data = try? await storage.readLocalSiteFile(artifactID: slide.id, path: SiteFilePath.entryFile) else { return nil }
        return SlideWords.State(html: String(decoding: data, as: UTF8.self), title: slide.title)
    }

    private func changeSlideWords(
        _ changes: [SiteTextEdit.RunChange], on slideID: String, inDeck deckID: String, undo: UndoManager?, in window: StudioWindowState?,
        failed: @escaping () -> Void
    ) {
        guard changes.contains(where: \.isChange) else { return }
        SlideWordsQueue.add { [weak self, weak undo, weak window] in
            guard let self, let before = await self.slideWords(slideID) else { return failed() }
            let after = await Task.detached(priority: .userInitiated) { SlideWords.changing(changes, in: before) }.value
            guard let after else {
                self.showToast("The slide has changed meanwhile, so these words were not kept")
                return failed()
            }
            guard after != before else { return }
            guard await self.putSlideWords(after, on: slideID) else { return failed() }
            self.offerWordsUndo(from: after, to: before, on: slideID, inDeck: deckID, undo: undo, in: window)
        }
    }

    private func offerWordsUndo(
        from now: SlideWords.State, to then: SlideWords.State, on slideID: String, inDeck deckID: String, undo: UndoManager?, in window: StudioWindowState?
    ) {
        undo?.registerUndo(withTarget: self) { [weak undo, weak window] vm in
            MainActor.assumeIsolated {
                SlideWordsQueue.add { [weak vm] in
                    guard let vm else { return }
                    // Never over what an assistant or another Mac did meanwhile.
                    guard await vm.slideWords(slideID)?.html == now.html else {
                        vm.showToast("This slide has changed since, so that can\u{2019}t be undone")
                        return
                    }
                    _ = await vm.putSlideWords(then, on: slideID)
                }
                if let window { vm.showSlide(slideID.lowercased(), inDeck: deckID, in: window) }
                vm.offerWordsUndo(from: then, to: now, on: slideID, inDeck: deckID, undo: undo, in: window)
            }
        }
        undo?.setActionName("Edit Words")
    }

    /// The slide as it was is kept among its versions.
    private func putSlideWords(_ state: SlideWords.State, on slideID: String) async -> Bool {
        do {
            guard let files = try await storage.localSiteFiles(artifactID: slideID) else { throw ArtifactError.unavailable(slideID) }
            let page = Data(state.html.utf8)
            _ = try await storage.saveLocalSite(
                artifactID: slideID, title: state.title.isEmpty ? Slide.kindName : state.title,
                files: files.map { $0.path == SiteFilePath.entryFile ? SiteFile(path: $0.path, data: page) : $0 },
                textCopy: LocalSite.visibleText(ofHTML: state.html)
            )
            try await reloadSlides()
            return true
        } catch {
            showToast("The words were not saved: \(error.localizedDescription)")
            return false
        }
    }
}

/// One change after the other: each reads the slide as the one before left it.
@MainActor
enum SlideWordsQueue {
    private static var last: Task<Void, Never>?

    /// Once every change made so far is in its slide.
    static func settle() async { await last?.value }

    static func add(_ work: @escaping @MainActor () async -> Void) {
        let before = last
        last = Task { @MainActor in
            await before?.value
            await work()
        }
    }
}
#endif

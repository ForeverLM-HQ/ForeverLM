import AppKit
import WebKit

/// A ForeverLM site's page in the Browser pane, where sites open as Codex
/// opens them in its in-app browser (product owner, 2026-12-11). The page is
/// the site's address on this Mac (`LocalSiteWebAddress`), and it gets what the
/// site pane gave it: the selection bar on highlighted words (Add to Chat,
/// Copy) and Ask for changes, the element picker (Add to Chat, Explain,
/// Copy). Both are `LinkedDocWebView.selectionCalloutScript`, run in its own
/// content world, so the page cannot post to the handler itself; on any other
/// page the script does nothing.
enum BrowserSitePage {
    /// The library site a Browser address shows: this app's site server only,
    /// so a page another ForeverLM serves (Dev beside the release) is a page.
    static func siteID(of url: URL?) -> String? {
        guard let url, url.port == Int(LocalSiteWebAddress.port) else { return nil }
        return LocalSiteWebAddress.siteID(from: url)
    }

    /// The selection script, run only where the page is one of this app's sites.
    static var script: String {
        """
        if (location.protocol === 'http:' && (location.hostname === '127.0.0.1' || location.hostname === 'localhost')
            && location.port === '\(LocalSiteWebAddress.port)') {
        \(LinkedDocWebView.selectionCalloutScript(canChange: false))
        \(placeScript)
        \(pointScript)
        \(stateScript)
        }
        """
    }

    /// The same three reports for a site's page drawn at its library address
    /// (`foreverlm-site://<id>/`): a concept card on its own page in the
    /// Space (`LinkedDocWebView`), where the selection bar is installed
    /// already.
    static var libraryPageScript: String {
        """
        \(placeScript)
        \(pointScript)
        \(stateScript)
        """
    }

    /// Reports the part of the page the pointer rests on, so an assistant the
    /// learner is talking to knows what "this piece" is without a click or a
    /// picker (product owner, 2026-12-19: "i need to be able to say like
    /// please update this piece"). The element under the pointer once it has
    /// been still for a third of a second, or the one just clicked: its tag,
    /// its text, the ids of it and its ancestors (how `edit_site_file` names a
    /// part), the quiz question it answers and the heading it sits under.
    /// Nothing is drawn while the pointer moves. `__foreverlmSiteMark`
    /// outlines parts for a moment: the one an assistant was just told about,
    /// and the ones a change redrew.
    static let pointScript = """
        (() => {
          const post = (value) => { try { window.webkit.messageHandlers.\(LinkedDocWebView.selectionMessageName).postMessage(value); } catch (_) {} };
          const clean = (text, max) => (text || '').replace(/\\s+/g, ' ').trim().slice(0, max);
          const tagOf = (el) => el.tagName.toLowerCase();
          const ours = (el) => !!(el.closest && el.closest('[data-foreverlm-site-pick], [data-foreverlm-site-mark]'));
          const label = (el) => {
            const title = el.namespaceURI === 'http://www.w3.org/2000/svg' ? [...el.children].find((child) => tagOf(child) === 'title') : null;
            return clean(el.getAttribute('aria-label') || (title && title.textContent) || el.getAttribute('title') || el.getAttribute('alt') || '', 120);
          };
          // The words a part shows: an SVG's <title> and <desc> name it and
          // are never drawn, so they are its label, not its text.
          const shownText = (el, max) => {
            let text = '';
            const walker = document.createTreeWalker(el, NodeFilter.SHOW_TEXT);
            for (let node = walker.nextNode(); node && text.length < max * 2; node = walker.nextNode()) {
              const holder = node.parentElement ? tagOf(node.parentElement) : '';
              if (['title', 'desc', 'style', 'script'].includes(holder)) continue;
              text += node.nodeValue + ' ';
            }
            return clean(text, max);
          };
          const startTag = (el) => {
            let tag = '<' + tagOf(el);
            if (el.id) tag += ' id="' + el.id + '"';
            const names = clean(el.getAttribute('class'), 80);
            if (names) tag += ' class="' + names + '"';
            return tag + '>';
          };
          const headingOver = (el) => {
            for (let node = el; node && node !== document.body; node = node.parentElement) {
              for (let before = node.previousElementSibling; before; before = before.previousElementSibling) {
                const found = before.matches('h1, h2, h3') ? [before] : [...before.querySelectorAll('h1, h2, h3')];
                const text = found.length ? clean(found[found.length - 1].textContent, 140) : '';
                if (text) return text;
              }
            }
            return '';
          };
          const resolve = (target) => {
            const named = [];
            for (let el = target; el && el.nodeType === 1 && el !== document.body && el !== document.documentElement; el = el.parentElement) {
              if (el.id && named.length < 5) named.push({ id: el.id, tag: tagOf(el), label: label(el), text: shownText(el, 120) });
            }
            const quizzed = target.closest('[data-recall]');
            return {
              element: startTag(target),
              label: label(target),
              text: shownText(target, 200),
              named,
              recall: quizzed ? clean(quizzed.getAttribute('data-recall'), 240) : '',
              heading: headingOver(target),
              html: (target.outerHTML || '').slice(0, 1500),
            };
          };
          let x = -1, y = -1, timer = null, lastKey = null, lastTarget = null;
          const report = (clicked) => {
            timer = null;
            if (x < 0) return;
            const target = document.elementFromPoint(x, y);
            if (!target || target === document.body || target === document.documentElement || ours(target)) return;
            const part = resolve(target);
            const key = part.element + '|' + part.named.map((one) => one.id).join(',') + '|' + part.text;
            if (key === lastKey && !clicked) return;
            lastKey = key;
            lastTarget = target;
            post({ type: 'pointed', href: location.href, clicked, part });
          };
          const rest = (clicked, wait) => { clearTimeout(timer); timer = setTimeout(() => report(clicked), wait); };
          addEventListener('mousemove', (event) => { x = event.clientX; y = event.clientY; rest(false, 300); }, { passive: true, capture: true });
          addEventListener('click', (event) => { x = event.clientX; y = event.clientY; rest(true, 80); }, true);
          addEventListener('scroll', () => { if (x >= 0) rest(false, 300); }, { passive: true, capture: true });

          let selected = '', selectionTimer = null;
          document.addEventListener('selectionchange', () => {
            clearTimeout(selectionTimer);
            selectionTimer = setTimeout(() => {
              const text = clean(String(getSelection() || ''), 600);
              if (text === selected) return;
              selected = text;
              post({ type: 'selected', href: location.href, text });
            }, 300);
          });

          let host = null, layer = null;
          const build = () => {
            if (host && host.isConnected) return;
            host = document.createElement('div');
            host.setAttribute('data-foreverlm-site-mark', '');
            host.style.cssText = 'position:fixed;top:0;left:0;width:0;height:0;margin:0;padding:0;border:0;z-index:2147483646;pointer-events:none;';
            const root = host.attachShadow({ mode: 'closed' });
            root.innerHTML = '<style>:host{all:initial}.box{position:fixed;box-sizing:border-box;border:2px solid rgba(10,110,235,.95);' +
              'background:rgba(10,110,235,.10);border-radius:4px;pointer-events:none;opacity:1;transition:opacity .6s ease-out}.box.out{opacity:0}</style><div></div>';
            layer = root.lastChild;
            document.documentElement.appendChild(host);
          };
          // Outlines the elements with these ids for a moment; with none, the
          // element the pointer last rested on.
          window.__foreverlmSiteMark = (ids, milliseconds) => {
            const marked = (ids && ids.length ? ids.map((id) => document.getElementById(id)) : [lastTarget]).filter((el) => el && el.isConnected);
            if (!marked.length) return 0;
            build();
            let drawn = 0;
            for (const el of marked.slice(0, 6)) {
              const rect = el.getBoundingClientRect();
              // A straight line has no height of its own; a hidden part has neither.
              if (rect.width <= 0 && rect.height <= 0) continue;
              const box = document.createElement('div');
              box.className = 'box';
              box.style.left = (rect.left - 3) + 'px';
              box.style.top = (rect.top - 3) + 'px';
              box.style.width = (rect.width + 6) + 'px';
              box.style.height = (rect.height + 6) + 'px';
              layer.appendChild(box);
              drawn += 1;
              setTimeout(() => box.classList.add('out'), milliseconds || 900);
              setTimeout(() => box.remove(), (milliseconds || 900) + 700);
            }
            return drawn;
          };
        })();
        """

    /// What a change to the site's files must not cost the learner: where
    /// they were on the page. `__foreverlmSiteState` reads it before the page
    /// is loaded again (scroll, the tabs and toggles that are on, sliders and
    /// other fields, opened `<details>`, a video's time), and
    /// `__foreverlmSiteRestore` puts it back on the new page and marks the
    /// parts whose markup changed. Controls are found by their id, or else by
    /// their role and label; a state the page keeps only in its scripts, and
    /// marks nowhere, is the page's own to keep. Which parts changed is read
    /// from each page as it stood when it had just loaded, so a page that
    /// animates does not count as changed for having played.
    static let stateScript = """
        (() => {
          const clean = (text) => (text || '').replace(/\\s+/g, ' ').trim().slice(0, 60);
          const hash = (text) => { let h = 5381; for (let i = 0; i < text.length; i++) h = ((h << 5) + h + text.charCodeAt(i)) | 0; return h; };
          const ours = (el) => !!el.closest('[data-foreverlm-site-pick], [data-foreverlm-site-mark]');
          const keyed = (elements) => {
            const seen = {};
            return elements.filter((el) => !ours(el)).map((el) => {
              const base = el.id ? '#' + el.id
                : [el.tagName.toLowerCase(), el.getAttribute('role') || '', el.getAttribute('name') || '', clean(el.getAttribute('aria-label') || named(el))].join('|');
              seen[base] = (seen[base] || 0) + 1;
              return [base + '~' + seen[base], el];
            });
          };
          // A fold is named by its summary, so a change to what it holds
          // does not make it another fold.
          const named = (el) => { const summary = el.tagName === 'DETAILS' && el.querySelector('summary'); return (summary || el).textContent; };
          const toggles = () => keyed([...document.querySelectorAll('[aria-pressed], [aria-selected]')]);
          const fields = () => keyed([...document.querySelectorAll('input, select, textarea')]
            .filter((el) => !['button', 'submit', 'reset', 'file', 'password', 'hidden', 'image'].includes(el.type)));
          const folds = () => keyed([...document.querySelectorAll('details')]);
          const isOn = (el) => el.getAttribute('aria-pressed') === 'true' || el.getAttribute('aria-selected') === 'true';
          const isTicked = (el) => el.type === 'checkbox' || el.type === 'radio';
          const partsNow = () => {
            const parts = {};
            for (const el of [...document.querySelectorAll('[id]')].slice(0, 3000)) { if (!ours(el)) parts[el.id] = hash(el.outerHTML); }
            return parts;
          };
          // The page as it has just loaded, before it has played or been used.
          const loaded = partsNow();

          window.__foreverlmSiteState = () => JSON.stringify({
            path: location.pathname,
            scroll: [scrollX, scrollY],
            toggles: toggles().map(([key, el]) => [key, isOn(el)]),
            fields: fields().map(([key, el]) => [key, isTicked(el) ? !!el.checked : el.value]),
            folds: folds().map(([key, el]) => [key, !!el.open]),
            media: [...document.querySelectorAll('video, audio')].map((el) => el.currentTime),
            parts: loaded,
          });

          window.__foreverlmSiteRestore = (json) => {
            let state;
            try { state = JSON.parse(json); } catch (_) { return 0; }
            if (!state || state.path !== location.pathname) return 0;
            const quietly = (work) => { try { work(); } catch (_) {} };
            // Tabs and options first, since they show the panels the fields
            // and toggles sit in; a tab is only ever chosen, never unchosen.
            const wanted = new Map(state.toggles || []);
            for (const [key, el] of toggles()) {
              if (wanted.get(key) === true && !isOn(el) && el.hasAttribute('aria-selected')) quietly(() => el.click());
            }
            for (const [key, el] of toggles()) {
              if (!wanted.has(key) || !el.hasAttribute('aria-pressed') || el.hasAttribute('aria-selected')) continue;
              if (wanted.get(key) !== isOn(el)) quietly(() => el.click());
            }
            const values = new Map(state.fields || []);
            for (const [key, el] of fields()) {
              if (!values.has(key)) continue;
              const value = values.get(key);
              if (isTicked(el)) {
                if (el.checked !== value) quietly(() => el.click());
              } else if (el.value !== value) {
                quietly(() => {
                  el.value = value;
                  el.dispatchEvent(new Event('input', { bubbles: true }));
                  el.dispatchEvent(new Event('change', { bubbles: true }));
                });
              }
            }
            const opened = new Map(state.folds || []);
            for (const [key, el] of folds()) { if (opened.has(key)) el.open = opened.get(key); }
            [...document.querySelectorAll('video, audio')].forEach((el, index) => {
              const time = (state.media || [])[index];
              if (typeof time === 'number' && time > 0) quietly(() => { el.currentTime = time; });
            });
            if (state.scroll) scrollTo(state.scroll[0], state.scroll[1]);

            // The parts whose markup is not what the last page loaded with,
            // each named once by its innermost changed element.
            const before = state.parts || {};
            const changed = Object.keys(loaded).filter((id) => before[id] !== loaded[id])
              .map((id) => document.getElementById(id)).filter(Boolean);
            const innermost = changed.filter((el) => !changed.some((other) => other !== el && el.contains(other)));
            if (!innermost.length || innermost.length > 6 || !window.__foreverlmSiteMark) return 0;
            return window.__foreverlmSiteMark(innermost.map((el) => el.id), 1400);
          };
        })();
        """

    /// Reports where the page stands, so a chat beside it knows "this slide"
    /// (product owner, 2026-12-13: a site's slide with its figure enlarged,
    /// and the chat knew only the site's address). Read from what any page
    /// marks for assistive tech, never from one site's own code: the address's
    /// fragment, the heading in view, and an open dialog with its heading and
    /// its pressed, selected or current controls. Posted when it changes, at
    /// most four times a second.
    static let placeScript = """
        (() => {
          const post = (value) => { try { window.webkit.messageHandlers.\(LinkedDocWebView.selectionMessageName).postMessage(value); } catch (_) {} };
          const clean = (text) => (text || '').replace(/\\s+/g, ' ').trim().slice(0, 140);
          const shown = (el) => {
            const box = el.getBoundingClientRect();
            if (box.width <= 0 || box.height <= 0) return false;
            if (box.bottom < 0 || box.top > innerHeight) return false;
            const style = getComputedStyle(el);
            return style.visibility !== 'hidden' && style.display !== 'none';
          };
          const heading = (root, skip) => {
            for (const el of root.querySelectorAll('h1, h2, h3')) {
              if (skip && skip.some((d) => d.contains(el))) continue;
              const text = clean(el.textContent);
              if (text && shown(el)) return text;
            }
            return '';
          };
          const chosen = (root) => [...root.querySelectorAll('[aria-pressed="true"], [aria-selected="true"], [aria-current]:not([aria-current="false"])')]
            .filter(shown).map((el) => clean(el.getAttribute('aria-label') || el.textContent)).filter(Boolean).slice(0, 3);
          const describe = () => {
            const parts = [];
            const page = location.pathname.split('/').slice(location.protocol === 'http:' ? 2 : 1).join('/');
            if (page && page !== 'index.html') parts.push(page);
            if (location.hash.length > 1) parts.push(decodeURIComponent(location.hash));
            const open = [...document.querySelectorAll('dialog[open], [aria-modal="true"]')].filter(shown);
            const inView = heading(document, open);
            if (inView) parts.push('heading in view \\u201C' + inView + '\\u201D');
            const top = open[open.length - 1];
            if (top) {
              const name = clean(top.getAttribute('aria-label'));
              const title = heading(top);
              let line = 'open over it: ' + (name || 'a dialog') + (title ? ' \\u201C' + title + '\\u201D' : '');
              const picked = chosen(top);
              if (picked.length) line += ', chosen: ' + picked.join(', ');
              parts.push(line);
            }
            return parts.join('; ');
          };
          let last = null, timer = null;
          const report = () => {
            timer = null;
            const place = describe();
            if (place === last) return;
            last = place;
            post({ type: 'place', href: location.href, place });
          };
          const soon = () => { if (!timer) timer = setTimeout(report, 250); };
          addEventListener('hashchange', soon);
          addEventListener('popstate', soon);
          addEventListener('scroll', soon, { passive: true, capture: true });
          addEventListener('click', soon, true);
          addEventListener('keyup', soon, true);
          new MutationObserver(soon).observe(document.documentElement, {
            subtree: true, childList: true,
            attributes: true, attributeFilter: ['open', 'aria-pressed', 'aria-selected', 'aria-current', 'aria-modal', 'hidden'],
          });
          report();
        })();
        """

    /// What the chat is told a site's page in the Browser shows: what the
    /// page last reported for this site, or else its page and fragment read
    /// off the address. Nil for the site's front page with nothing named.
    @MainActor
    static func place(of tab: BrowserTab, url: URL, siteID: String) -> String? {
        if let reported = tab.sitePlace, reported.siteID == siteID {
            return reported.text.isEmpty ? nil : reported.text
        }
        var parts: [String] = []
        let page = url.pathComponents.dropFirst(2).joined(separator: "/")
        if !page.isEmpty, page != "index.html" { parts.append(page) }
        if let fragment = url.fragment, !fragment.isEmpty { parts.append("#" + fragment) }
        return parts.isEmpty ? nil : parts.joined(separator: "; ")
    }

    /// What a chat beside the page is told it shows: where the page stands
    /// and, when the pointer came to rest on a part of it in the last few
    /// minutes, that part with the ids `edit_site_file` takes — so "this
    /// piece" typed into the chat means what the learner was pointing at.
    @MainActor
    static func chatPlace(of tab: BrowserTab, url: URL, siteID: String, now: Date = Date()) -> String? {
        var parts = [place(of: tab, url: url, siteID: siteID)].compactMap { $0 }
        if let page = MCPOpenSitePages.current.first(where: { $0.tabID == tab.id && $0.siteID == siteID }) {
            parts += pointerNotes(of: page, now: now)
        }
        return parts.isEmpty ? nil : parts.joined(separator: "; ")
    }

    /// The same for a site's page drawn outside the Browser, a concept card
    /// on its own page: what that page last reported. Nil when no page of
    /// the site has reported anything worth saying.
    static func chatPlace(ofSitePage siteID: String, now: Date = Date()) -> String? {
        guard let page = MCPOpenSitePages.current.first(where: { $0.siteID == siteID }) else { return nil }
        let parts = (page.place.isEmpty ? [] : [page.place]) + pointerNotes(of: page, now: now)
        return parts.isEmpty ? nil : parts.joined(separator: "; ")
    }

    /// What the pointer last rested on, while that is recent, and the words
    /// selected.
    private static func pointerNotes(of page: MCPOpenSitePages.Page, now: Date) -> [String] {
        var notes: [String] = []
        if let pointed = page.pointed, now.timeIntervalSince(pointed.at) < 300 {
            var note = "the pointer last rested on \(pointed.element)"
            if !pointed.text.isEmpty { note += " reading \u{201C}\(pointed.text.prefix(80))\u{201D}" }
            if !pointed.named.isEmpty {
                note += " (element ids around it, innermost first: \(pointed.named.map(\.id).joined(separator: ", ")))"
            }
            notes.append(note)
        }
        if !page.selectedText.isEmpty { notes.append("selected words \u{201C}\(page.selectedText.prefix(200))\u{201D}") }
        return notes
    }

    /// The part a `pointed` message describes; nil for any other message.
    static func pointedPart(_ payload: [String: Any], at date: Date = Date()) -> MCPOpenSitePages.PointedPart? {
        guard payload["type"] as? String == "pointed", let part = payload["part"] as? [String: Any] else { return nil }
        func text(_ object: [String: Any], _ key: String, _ limit: Int) -> String {
            String((object[key] as? String ?? "").prefix(limit))
        }
        let named = (part["named"] as? [[String: Any]] ?? []).prefix(5).compactMap { one -> MCPOpenSitePages.NamedPart? in
            let id = text(one, "id", 200)
            guard !id.isEmpty else { return nil }
            return MCPOpenSitePages.NamedPart(id: id, tag: text(one, "tag", 40), label: text(one, "label", 120), text: text(one, "text", 120))
        }
        return MCPOpenSitePages.PointedPart(
            element: text(part, "element", 300),
            label: text(part, "label", 120),
            text: text(part, "text", 200),
            named: Array(named),
            recallQuestion: text(part, "recall", 240),
            heading: text(part, "heading", 140),
            renderedHTML: text(part, "html", 1500),
            clicked: payload["clicked"] as? Bool ?? false,
            at: date
        )
    }

    /// Installed once, when the tab's web view is made; a popup copies the
    /// configuration with it.
    @MainActor
    static func install(in controller: WKUserContentController, for tab: BrowserTab) {
        controller.addUserScript(
            WKUserScript(source: script, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: LinkedDocWebView.selectionContentWorld)
        )
        controller.add(Handler(tab: tab), contentWorld: LinkedDocWebView.selectionContentWorld, name: LinkedDocWebView.selectionMessageName)
    }

    /// The payload with its page named by its library address
    /// (`foreverlm-site://<id>/page.html`), the form the site pane reports and
    /// `read_site_file` reads; nil when the page is not a library site.
    static func libraryPayload(_ payload: [String: Any]) -> [String: Any]? {
        guard let href = payload["href"] as? String,
              let components = URLComponents(string: href),
              let url = components.url, siteID(of: url) != nil,
              let library = LocalSiteWebAddress.libraryURL(forPath: components.percentEncodedPath, query: "") else { return nil }
        var rewritten = payload
        rewritten["href"] = library.absoluteString + (components.fragment.map { "#\($0)" } ?? "")
        return rewritten
    }

    @MainActor
    final class Handler: NSObject, WKScriptMessageHandler {
        private weak var tab: BrowserTab?

        init(tab: BrowserTab) {
            self.tab = tab
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.frameInfo.isMainFrame, let payload = message.body as? [String: Any] else { return }
            if payload["type"] as? String == "pickEnded" {
                tab?.pickingEnded()
                return
            }
            if payload["type"] as? String == "place" {
                guard let href = (payload["href"] as? String).flatMap(URL.init(string:)),
                      let siteID = BrowserSitePage.siteID(of: href) else { return }
                let text = String((payload["place"] as? String ?? "").prefix(600))
                if tab?.sitePlace?.siteID != siteID || tab?.sitePlace?.text != text {
                    tab?.sitePlace = (siteID, text)
                }
                if let tab {
                    MCPOpenSitePages.report(tabID: tab.id, siteID: siteID, address: href.absoluteString) { $0.place = text }
                }
                return
            }
            // What the pointer rests on and the words selected: for the
            // assistant the learner is talking to (`get_app_context`).
            if payload["type"] as? String == "pointed" || payload["type"] as? String == "selected" {
                guard let tab, let href = (payload["href"] as? String).flatMap(URL.init(string:)),
                      let siteID = BrowserSitePage.siteID(of: href) else { return }
                let pointed = BrowserSitePage.pointedPart(payload)
                let selected = payload["type"] as? String == "selected" ? String((payload["text"] as? String ?? "").prefix(600)) : nil
                MCPOpenSitePages.report(tabID: tab.id, siteID: siteID, address: href.absoluteString) { page in
                    if let pointed { page.pointed = pointed }
                    if let selected { page.selectedText = selected }
                }
                return
            }
            guard let library = BrowserSitePage.libraryPayload(payload),
                  let selectionMessage = LinkedPageSelectionMessage(body: library),
                  let vm = AppModelBridge.studio else { return }
            let siteID = (library["href"] as? String).flatMap(URL.init(string:)).flatMap(LocalSiteServing.siteID(from:))
            guard let artifact = vm.artifacts.first(where: {
                $0.teamID == nil && LinkedPage.localSiteID(fromURLString: $0.linkedURL) == siteID
            }) ?? siteID.flatMap({ vm.slide(id: $0)?.record }) else {
                vm.showToast("This site is not in your library")
                return
            }
            switch selectionMessage {
            case .addToChat(let selection):
                let webView = message.webView
                Task { @MainActor in
                    var pictured = selection
                    if selection.isElement, let webView, let rect = selection.elementRect {
                        pictured.picture = await LinkedDocWebView.Coordinator.picture(of: rect, in: webView)
                    }
                    vm.addSiteSelectionToChat(pictured, of: artifact, beside: .browser)
                }
            case .copy(let selection):
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(selection.portablePrompt(siteTitle: artifact.title), forType: .string)
                vm.showToast(selection.isElement ? "Element copied" : "Site selection copied")
            case .change:
                // Not offered here: a change to the site goes through the chat.
                break
            }
        }
    }
}

/// Whether two Browser addresses show the same site, so opening a site again
/// brings its tab forward: one library site, whatever its page; any other
/// address, the same page.
enum BrowserSiteAddress {
    static func sameSite(_ lhs: URL?, _ rhs: URL?) -> Bool {
        guard let lhs, let rhs else { return false }
        if let left = BrowserSitePage.siteID(of: lhs) { return left == BrowserSitePage.siteID(of: rhs) }
        guard BrowserSitePage.siteID(of: rhs) == nil else { return false }
        return lhs.scheme?.lowercased() == rhs.scheme?.lowercased()
            && lhs.host?.lowercased() == rhs.host?.lowercased()
            && lhs.path == rhs.path
    }
}

import Foundation
import UniformTypeIdentifiers

/// Serving a site kept in the library at `foreverlm-site://<artifact-id>/…`:
/// which file an address names, and the response a web view gets for it,
/// under the sandbox policy every such page is served with. The Mac's
/// `LocalSiteSchemeHandler` serves from the record's folder in its content
/// root; the phone's `MobileLocalSiteSchemeHandler` from the files it unpacked
/// from the Artifact's CloudKit body, to show a walkthrough's animation by
/// reference. One rule for both, so a page behaves the same on each.
enum LocalSiteServing {
    /// `LinkedPage.localSiteScheme`.
    static let scheme = "foreverlm-site"

    static let contentSecurityPolicy = "sandbox allow-scripts allow-forms allow-popups allow-popups-to-escape-sandbox allow-modals allow-downloads allow-pointer-lock"

    /// The policy an animation on a Memory card is served under: scripts run
    /// in an opaque origin, and nothing loads from anywhere but the animation's
    /// own files (`default-src` names this scheme, `data:` and `blob:`, so a
    /// page's `fetch`, images, fonts, frames and media over the network are
    /// refused), with no forms, popups, modals or downloads.
    static let cardContentSecurityPolicy =
        "sandbox allow-scripts; default-src \(scheme): data: blob: 'unsafe-inline' 'unsafe-eval'; form-action 'none'"

    // MARK: One figure of a saved page

    /// The query that asks a player for one figure of a saved page:
    /// `foreverlm-site://<id>/?figure=<element-id>`. A recall card's back
    /// shows the explainer's figure alone, so the learner checks the picture
    /// they rebuilt from memory against it (product owner, 2026-12-07: "things
    /// are blacked out and I can try to see if I can recall what the image
    /// should look like for each of the steps").
    static let figureQueryName = "figure"

    /// An element id a figure address may carry: 1–64 ASCII letters, digits,
    /// hyphens or underscores.
    static func isFigureID(_ value: String) -> Bool {
        (1...64).contains(value.count) && value.unicodeScalars.allSatisfy {
            ("a"..."z").contains($0) || ("A"..."Z").contains($0) || ("0"..."9").contains($0) || $0 == "-" || $0 == "_"
        }
    }

    /// The figure an address names, when its whole query is one valid
    /// `figure=` item; nil otherwise.
    static func figureID(from url: URL) -> String? {
        guard let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              items.count == 1, items[0].name == figureQueryName,
              let value = items[0].value, isFigureID(value) else { return nil }
        return value
    }

    // MARK: Recall: a page's grades reach the learner's memory

    /// The query a page is opened with when Memory's Review sends the learner
    /// to it: `?recall=<id>,<id>`, the figures due today. ForeverLM's own
    /// recall mode covers them (`recallQuizScript`); a page with its own
    /// reads the list and hides those figures itself.
    static let recallQueryName = "recall"

    /// The script message a grade arrives on, in its own content world.
    static let recallMessageName = "foreverlmRecall"

    /// The key of the message a page posts to report a grade:
    /// `window.postMessage({foreverlmRecall: {figure: '<id>', grade: 'got' | 'partly' | 'missed'}}, '*')`.
    /// A posted message's data is copied into every content world, so the
    /// bridge, which runs in its own, receives it whole.
    static let recallMessageKey = "foreverlmRecall"

    /// Run at document end, main frame only, in a content world of its own on
    /// a site kept in the library: it hears the page's recall messages and
    /// passes each valid one to the app with the page's path. The page itself
    /// has no message handler to call; a grade is the only thing it can send,
    /// and only a figure id and one of three words get through.
    static let recallBridgeScript = """
    (function () {
      window.addEventListener('message', function (event) {
        var d = event.data && event.data.\(recallMessageKey);
        if (!d || typeof d.figure !== 'string' || !/^[A-Za-z0-9_-]{1,64}$/.test(d.figure)) return;
        if (['got', 'partly', 'missed'].indexOf(d.grade) < 0) return;
        var path = location.pathname.replace(/^[/]+/, '');
        var page = path ? decodeURIComponent(path) : 'index.html';
        if (/[/]$/.test(page)) page += 'index.html';
        try { window.webkit.messageHandlers.\(recallMessageName).postMessage({ page: page, figure: d.figure, grade: d.grade }); } catch (e) {}
      });
    })();
    """

    /// The `recall` value that asks for every figure the page marks, in page
    /// order: a concept card's Quiz (`ConceptReview.Mode.quiz`).
    static let recallEveryFigure = "*"

    /// `url` asking for every marked figure: `?recall=*`.
    static func quizURL(_ url: URL) -> URL {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        components.queryItems = [URLQueryItem(name: recallQueryName, value: recallEveryFigure)]
        return components.url ?? url
    }

    /// ForeverLM's own recall mode, run at document end, main frame, in the
    /// page's world, wherever a page's grades are heard
    /// (`recallBridgeScript`), on the Mac and the iPhone alike (product
    /// owner, 2026-12-18: "how can you implement questions and active recall
    /// for me as part of that image? perhaps hiding parts of the image;
    /// unhiding step by step"). Only when the address asks for figures
    /// (`?recall=<id>,<id>`, or `*` for all of them):
    ///
    /// - the page's opening question, `data-recall-intro` on `html` or
    ///   `body`, comes first, with Start;
    /// - every figure asked for is covered by a numbered patch drawn over it
    ///   (the element itself hidden, its space kept), and asked in turn with
    ///   its `data-recall` question;
    /// - Show, Space or a tap on the patch uncovers it; Missed, Partly and
    ///   Got It (1, 2, 3) post the grade as a page would
    ///   (`recallMessageKey`), so the bridge schedules that figure alone.
    ///
    /// A page with a recall mode of its own keeps it: one marked
    /// `data-recall-mode="page"` on `html` or `body`, or one that has
    /// already hidden the figures its address names once it has loaded.
    static let recallQuizScript = #"""
    (function () {
      var asked = new URLSearchParams(location.search).get('\#(recallQueryName)');
      if (!asked) return;
      var ID = /^[A-Za-z0-9_-]{1,64}$/;
      var root = document.documentElement;
      function attr(name) {
        var b = document.body;
        return root.getAttribute(name) || (b && b.getAttribute(name)) || '';
      }
      function find(id) { return document.getElementById(id) || document.querySelector('[data-recall-id="' + id + '"]'); }
      function figures() {
        var out = [], seen = {};
        if (asked === '\#(recallEveryFigure)') {
          document.querySelectorAll('[data-recall]').forEach(function (el) {
            var id = el.id || el.getAttribute('data-recall-id');
            if (!id || !ID.test(id) || seen[id]) return;
            seen[id] = true;
            out.push({ id: id, el: el });
          });
          return out;
        }
        asked.split(',').forEach(function (id) {
          if (!ID.test(id) || seen[id]) return;
          var el = find(id);
          if (!el) return;
          seen[id] = true;
          out.push({ id: id, el: el });
        });
        return out;
      }
      function hiddenByPage(el) {
        if (!el.getClientRects().length) return true;
        for (var n = el; n && n.nodeType === 1; n = n.parentElement) {
          var s = getComputedStyle(n);
          if (s.visibility === 'hidden' || s.display === 'none' || parseFloat(s.opacity) === 0) return true;
        }
        return false;
      }
      function make(tag, cls, text) {
        var el = document.createElement(tag);
        if (cls) el.className = cls;
        if (text != null) el.textContent = text;
        return el;
      }
      function start() {
        if (attr('data-recall-mode') === 'page' || !document.body) return;
        var list = figures();
        if (asked !== '\#(recallEveryFigure)' && list.some(function (f) { return hiddenByPage(f.el); })) return;
        var style = make('style');
        style.textContent = [
          '.flmq-cover{position:fixed;z-index:2147483600;box-sizing:border-box;border-radius:10px;background:#2c2c30;color:#fff;display:flex;align-items:center;justify-content:center;font:600 15px -apple-system,BlinkMacSystemFont,sans-serif;cursor:pointer;transition:opacity .2s}',
          '.flmq-cover.flmq-now{outline:3px solid #fff;box-shadow:0 0 0 6px rgba(10,132,255,.55)}',
          '.flmq-panel{position:fixed;z-index:2147483601;left:50%;bottom:14px;transform:translateX(-50%);width:min(560px,calc(100% - 24px));box-sizing:border-box;padding:14px 16px;border-radius:16px;background:rgba(28,28,30,.96);color:#fff;font:15px/1.4 -apple-system,BlinkMacSystemFont,sans-serif;box-shadow:0 8px 30px rgba(0,0,0,.3)}',
          '.flmq-step{font-size:12px;opacity:.65;margin-bottom:4px}',
          '.flmq-q{font-size:17px;font-weight:600;margin-bottom:12px}',
          '.flmq-row{display:flex;gap:8px;justify-content:flex-end;flex-wrap:wrap}',
          '.flmq-row button{font:600 14px -apple-system,BlinkMacSystemFont,sans-serif;border:0;border-radius:999px;padding:8px 16px;background:rgba(255,255,255,.14);color:#fff;cursor:pointer}',
          '.flmq-row button.flmq-main{background:#fff;color:#000}'
        ].join('');
        document.head ? document.head.appendChild(style) : root.appendChild(style);
        var panel = make('div', 'flmq-panel');
        panel.setAttribute('role', 'dialog');
        document.body.appendChild(panel);
        if (!list.length) {
          if (asked === '\#(recallEveryFigure)') {
            panel.appendChild(make('div', 'flmq-q', 'This concept has no quiz yet.'));
            setTimeout(function () { panel.remove(); }, 2500);
          } else {
            panel.remove();
          }
          return;
        }
        var covers = list.map(function (f, i) {
          var c = make('div', 'flmq-cover', String(i + 1));
          c.setAttribute('aria-hidden', 'true');
          c.addEventListener('click', function () { if (i === at && !shown) show(); });
          document.body.appendChild(c);
          f.before = f.el.style.getPropertyValue('visibility');
          f.el.style.setProperty('visibility', 'hidden', 'important');
          return c;
        });
        var at = -1, shown = false, got = 0, keys = null;
        function place() {
          list.forEach(function (f, i) {
            var c = covers[i];
            if (!c.isConnected) return;
            var r = f.el.getBoundingClientRect();
            c.style.left = (r.left - 3) + 'px';
            c.style.top = (r.top - 3) + 'px';
            c.style.width = (r.width + 6) + 'px';
            c.style.height = (r.height + 6) + 'px';
            c.style.display = r.width > 0 && r.height > 0 ? 'flex' : 'none';
            c.classList.toggle('flmq-now', i === at && !shown);
          });
          requestAnimationFrame(place);
        }
        requestAnimationFrame(place);
        function uncover(i) {
          var f = list[i];
          if (f.before) f.el.style.setProperty('visibility', f.before); else f.el.style.removeProperty('visibility');
          covers[i].remove();
        }
        function render(step, question, buttons) {
          panel.textContent = '';
          if (step) panel.appendChild(make('div', 'flmq-step', step));
          panel.appendChild(make('div', 'flmq-q', question));
          var row = make('div', 'flmq-row');
          keys = {};
          buttons.forEach(function (b) {
            var button = make('button', b.main ? 'flmq-main' : '', b.title);
            button.addEventListener('click', b.run);
            row.appendChild(button);
            (b.keys || []).forEach(function (k) { keys[k] = b.run; });
          });
          panel.appendChild(row);
        }
        function question(f) {
          var q = (f.el.getAttribute('data-recall') || '').replace(/\s+/g, ' ').trim();
          return q || 'What is hidden here?';
        }
        function ask(i) {
          at = i;
          shown = false;
          if (i >= list.length) {
            render('Done', got + ' of ' + list.length + ' got', [{ title: 'Close', main: true, keys: [' ', 'Enter'], run: function () { panel.remove(); keys = null; } }]);
            return;
          }
          try { list[i].el.scrollIntoView({ block: 'center', behavior: 'smooth' }); } catch (e) {}
          render('Part ' + (i + 1) + ' of ' + list.length, question(list[i]), [{ title: 'Show', main: true, keys: [' ', 'Enter'], run: show }]);
        }
        function show() {
          shown = true;
          uncover(at);
          render('Part ' + (at + 1) + ' of ' + list.length, question(list[at]), [
            { title: 'Missed', keys: ['1'], run: function () { grade('missed'); } },
            { title: 'Partly', keys: ['2'], run: function () { grade('partly'); } },
            { title: 'Got It', main: true, keys: ['3'], run: function () { grade('got'); } }
          ]);
        }
        function grade(g) {
          if (g === 'got') got += 1;
          window.postMessage({ \#(recallMessageKey): { figure: list[at].id, grade: g } }, '*');
          ask(at + 1);
        }
        document.addEventListener('keydown', function (event) {
          if (!keys || event.metaKey || event.ctrlKey || event.altKey) return;
          var t = event.target;
          if (t && (t.isContentEditable || /^(INPUT|TEXTAREA|SELECT)$/.test(t.tagName))) return;
          var run = keys[event.key];
          if (!run) return;
          event.preventDefault();
          run();
        }, true);
        var intro = attr('data-recall-intro').replace(/\s+/g, ' ').trim();
        if (intro) {
          render('Picture it first', intro, [{ title: 'Start', main: true, keys: [' ', 'Enter'], run: function () { ask(0); } }]);
        } else {
          ask(0);
        }
      }
      function later() { setTimeout(start, 350); }
      if (document.readyState === 'complete') later(); else window.addEventListener('load', later);
    })();
    """#

    /// Run at document end in a card's player, Mac and iPhone. When the
    /// address names a figure, the page shows that element alone: every
    /// sibling along its ancestor chain is hidden and the containers lose
    /// their margins, then a resize event lets figures drawn to their box
    /// redraw at the new size. The element is found by `id`, or by
    /// `data-recall-id` for a page that keeps ids for something else. With no
    /// figure in the address, or none by that name, the page shows whole.
    static let figureFocusScript = """
    (function () {
      var id = new URLSearchParams(location.search).get('\(figureQueryName)');
      if (!id || !/^[A-Za-z0-9_-]{1,64}$/.test(id)) return;
      var skip = /^(SCRIPT|STYLE|LINK|META|TEMPLATE|NOSCRIPT)$/;
      function focus() {
        var el = document.getElementById(id) || document.querySelector('[data-recall-id="' + id + '"]');
        if (!el) return false;
        var chain = new Set();
        for (var n = el; n; n = n.parentElement) chain.add(n);
        for (var a = el; a.parentElement; a = a.parentElement) {
          var parent = a.parentElement;
          Array.prototype.forEach.call(parent.children, function (child) {
            if (!chain.has(child) && !skip.test(child.tagName)) child.style.setProperty('display', 'none', 'important');
          });
          if (parent !== document.documentElement) {
            parent.style.setProperty('margin', '0', 'important');
            parent.style.setProperty('padding', '0', 'important');
            parent.style.setProperty('max-width', 'none', 'important');
            parent.style.setProperty('position', 'static', 'important');
            if (getComputedStyle(parent).display === 'grid') parent.style.setProperty('grid-template-columns', 'minmax(0, 1fr)', 'important');
          }
        }
        el.style.setProperty('margin', '0', 'important');
        el.style.setProperty('grid-column', '1 / -1', 'important');
        el.style.setProperty('max-width', 'none', 'important');
        document.body.style.setProperty('padding', '12px', 'important');
        document.documentElement.setAttribute('data-foreverlm-figure', id);
        window.scrollTo(0, 0);
        window.dispatchEvent(new Event('resize'));
        return true;
      }
      if (!focus()) document.addEventListener('DOMContentLoaded', focus);
    })();
    """

    /// Run at document end, after `figureFocusScript`, in every frame of the
    /// Canvas, where a site's figure plays in place over its card
    /// (`knowledge-map.js`, `positionLive`). Only in a frame whose address
    /// asks for a figure: the page keeps the figure's margin as the Mac's
    /// photograph of it did (8 points), never scrolls, and tells the Canvas
    /// how tall the figure is now (`{foreverlmLive: {h}}`), again whenever it
    /// grows or shrinks, so the frame shows all of it. A whole page
    /// (`figure=@page`) is shown from its top, as photographed.
    ///
    /// It also says when the page can be seen (`{foreverlmLive: {ready}}`):
    /// once its pictures are decoded, not only loaded. WebKit decodes a large
    /// picture after the page has loaded, and again for each size it is drawn
    /// at, and leaves its place blank meanwhile, so a slide's picture blinked
    /// as the Canvas was zoomed (product owner, 2026-12-27). Every picture is
    /// therefore drawn with its page (`decoding = 'sync'`), also one a script
    /// adds later.
    ///
    /// And it answers a click the Canvas passes on (`{foreverlmPress: {x, y}}`)
    /// from the corner where a slide has its Sources: a button there named
    /// Sources, or marked as opening a window, is pressed, and `{foreverlmLive: {pressed}}` says
    /// whether there was one (`pressSlide`). A source written there (`SlideSourcesDisplay`)
    /// is answered with its address, which the Canvas opens: a page may not
    /// open a window for a click it did not get itself.
    ///
    /// A right-click on it is the Canvas's (`{foreverlmLive: {menu: {x, y}}}`,
    /// `menuFromPage`): the card's menu comes up, never WebKit's for the word
    /// under the pointer, and the word WebKit chose for its own menu is let go
    /// again. Only a field being typed in keeps WebKit's, for Paste and spelling.
    static let canvasLiveScript = """
    (function () {
      if (window === window.top) return;
      var id = new URLSearchParams(location.search).get('\(figureQueryName)');
      if (!id) return;
      var root = document.documentElement;
      function withPage(scope) {
        Array.prototype.forEach.call(scope.querySelectorAll('img'), function (img) { img.decoding = 'sync'; });
      }
      withPage(document);
      new MutationObserver(function (changes) {
        changes.forEach(function (change) {
          Array.prototype.forEach.call(change.addedNodes, function (node) {
            if (node.nodeType !== 1) return;
            if (node.tagName === 'IMG') node.decoding = 'sync'; else withPage(node);
          });
        });
      }).observe(root, { childList: true, subtree: true });
      window.addEventListener('message', function (event) {
        var at = event.source === window.parent && event.data && event.data.foreverlmPress;
        if (!at) return;
        var el = document.elementFromPoint(at.x, at.y), inner;
        while (el && el.shadowRoot && (inner = el.shadowRoot.elementFromPoint(at.x, at.y)) && inner !== el) el = inner;
        var link = el && el.closest('a[href]');
        if (link && link.getRootNode().host && link.getRootNode().host.localName === 'foreverlm-sources') {
          try { window.parent.postMessage({ foreverlmLive: { pressed: true, open: link.href } }, '*'); } catch (e) {}
          return;
        }
        var button = el && el.closest('button');
        if (button && button.getAttribute('aria-haspopup') !== 'dialog' && !/^sources$/i.test(button.textContent.trim())) button = null;
        if (button) button.click();
        try { window.parent.postMessage({ foreverlmLive: { pressed: !!button } }, '*'); } catch (e) {}
      });
      var chosen = null;
      window.addEventListener('mousedown', function (event) {
        if (event.button !== 2 && !(event.button === 0 && event.ctrlKey)) return;
        var now = window.getSelection();
        chosen = now && now.rangeCount ? now.getRangeAt(0).cloneRange() : null;
      }, true);
      window.addEventListener('contextmenu', function (event) {
        var el = event.composedPath()[0];
        if (el && el.nodeType !== 1) el = el.parentElement;
        if (el && (el.isContentEditable || (el.closest && el.closest('input, textarea')))) return;
        event.preventDefault();
        event.stopImmediatePropagation();
        var now = window.getSelection();
        if (now) { now.removeAllRanges(); if (chosen) now.addRange(chosen); }
        try { window.parent.postMessage({ foreverlmLive: { menu: { x: event.clientX, y: event.clientY } } }, '*'); } catch (e) {}
      }, true);
      // A story's slide is drawn by a script after the page has loaded.
      function drawn() {
        return new Promise(function (done) {
          (function look() {
            if (document.querySelector('[\(ConceptStoryStage.drawingMark)]')) setTimeout(look, 40); else done();
          })();
        });
      }
      function whenLoaded() {
        var ready = drawn().then(function () {
          var shown = Array.prototype.filter.call(document.images, function (img) { return img.currentSrc && img.getClientRects().length; });
          return Promise.all(shown.map(function (img) { return img.decode().catch(function () {}); }));
        });
        var longEnough = new Promise(function (done) { setTimeout(done, 3000); });
        Promise.race([ready, longEnough]).then(function () {
          requestAnimationFrame(function () { requestAnimationFrame(function () {
            try { window.parent.postMessage({ foreverlmLive: { ready: true } }, '*'); } catch (e) {}
          }); });
        });
      }
      if (document.readyState === 'complete') whenLoaded(); else window.addEventListener('load', whenLoaded);
      function start() {
        if (!document.body) return;
        root.style.setProperty('overflow', 'hidden', 'important');
        var el = root.hasAttribute('data-foreverlm-figure')
          ? (document.getElementById(id) || document.querySelector('[data-recall-id="' + id + '"]'))
          : null;
        if (!el) { window.scrollTo(0, 0); return; }
        document.body.style.setProperty('padding', '8px', 'important');
        window.dispatchEvent(new Event('resize'));
        var last = 0;
        function report() {
          var h = Math.ceil(el.getBoundingClientRect().bottom + window.scrollY + 8);
          if (h === last || h < 1) return;
          last = h;
          try { window.parent.postMessage({ foreverlmLive: { h: h } }, '*'); } catch (e) {}
        }
        report();
        if (window.ResizeObserver) new ResizeObserver(report).observe(el);
        window.addEventListener('load', report);
      }
      if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', start); else start();
    })();
    """

    /// The record a local site address names, lowercased as WebKit hands a
    /// host back; nil for any other address.
    static func siteID(from url: URL) -> String? {
        guard url.scheme?.lowercased() == scheme,
              let host = url.host?.lowercased(), !host.isEmpty,
              !host.contains(".."),
              host.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) || "-_".unicodeScalars.contains($0) }) else {
            return nil
        }
        return host
    }

    /// The file a request names inside the record's site folder, or nil when
    /// the address is not one of the record's files.
    static func fileURL(for url: URL, siteDirectory: (String) -> URL) -> URL? {
        guard let artifactID = siteID(from: url) else { return nil }
        let site = siteDirectory(artifactID)
        let rawPath = url.path.removingPercentEncoding ?? url.path
        var relative = rawPath.split(separator: "/").joined(separator: "/")
        if relative.isEmpty || rawPath.hasSuffix("/") {
            relative = relative.isEmpty ? SiteFilePath.entryFile : relative + "/" + SiteFilePath.entryFile
        }
        guard let path = SiteFilePath.normalize(relative) else { return nil }
        var file = site.appendingPathComponent(path)
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: file.path, isDirectory: &isDirectory), isDirectory.boolValue {
            file = file.appendingPathComponent(SiteFilePath.entryFile)
        }
        return FileManager.default.fileExists(atPath: file.path) ? file : nil
    }

    static func answer(
        for request: URLRequest,
        missingPage: String,
        contentSecurityPolicy policy: String = LocalSiteServing.contentSecurityPolicy,
        siteDirectory: (String) -> URL
    ) -> (response: URLResponse, body: Data) {
        let url = request.url ?? URL(string: "\(scheme)://missing/")!
        var headers = [
            "Content-Security-Policy": policy,
            "Access-Control-Allow-Origin": "*",
            "Cache-Control": "no-cache",
            "X-Content-Type-Options": "nosniff",
        ]
        // The page a story's pictures are drawn on, and the script of a story's own page, are the
        // app's, at the card's address.
        if siteID(from: url) != nil, let own = ConceptStoryStage.served(url.path) {
            let body = Data(own.text.utf8)
            headers["Content-Type"] = own.type + "; charset=utf-8"
            headers["Content-Length"] = String(body.count)
            return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: headers)!, body)
        }
        guard let file = fileURL(for: url, siteDirectory: siteDirectory),
              let stored = try? Data(contentsOf: file, options: [.mappedIfSafe]) else {
            let body = Data("<!doctype html><title>There is no page here</title><p>\(missingPage)</p>".utf8)
            headers["Content-Type"] = "text/html; charset=utf-8"
            let response = HTTPURLResponse(url: url, statusCode: 404, httpVersion: "HTTP/1.1", headerFields: headers)!
            return (response, body)
        }
        let data = SlideSourcesDisplay.page(stored, path: file.lastPathComponent)
        var type = UTType(filenameExtension: file.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        if type.hasPrefix("text/") || type == "application/javascript" || type == "application/json" || type == "image/svg+xml" {
            type += "; charset=utf-8"
        }
        headers["Content-Type"] = type
        headers["Accept-Ranges"] = "bytes"
        if let range = request.value(forHTTPHeaderField: "Range"), let bounds = byteRange(range, length: data.count) {
            headers["Content-Range"] = "bytes \(bounds.lowerBound)-\(bounds.upperBound - 1)/\(data.count)"
            headers["Content-Length"] = String(bounds.count)
            let response = HTTPURLResponse(url: url, statusCode: 206, httpVersion: "HTTP/1.1", headerFields: headers)!
            return (response, data.subdata(in: bounds))
        }
        headers["Content-Length"] = String(data.count)
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: headers)!
        return (response, data)
    }

    /// `bytes=a-b`, `bytes=a-` or `bytes=-n` as a half-open range inside the
    /// file; nil for anything else, which is answered whole.
    static func byteRange(_ header: String, length: Int) -> Range<Int>? {
        guard length > 0, header.lowercased().hasPrefix("bytes=") else { return nil }
        let spec = header.dropFirst("bytes=".count).split(separator: ",").first.map(String.init) ?? ""
        let parts = spec.split(separator: "-", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 2 else { return nil }
        if parts[0].isEmpty {
            guard let suffix = Int(parts[1]), suffix > 0 else { return nil }
            return max(0, length - suffix)..<length
        }
        guard let start = Int(parts[0]), start < length else { return nil }
        let end = parts[1].isEmpty ? length - 1 : min(Int(parts[1]) ?? (length - 1), length - 1)
        guard end >= start else { return nil }
        return start..<(end + 1)
    }
}

/// The sources of a slide, drawn by the app over what the slide's own page has.
///
/// Every slide keeps a Sources button and a window that lists its links: the
/// shared controls script (`<norn-controls>`), a talk's slide (`DeckSlidePage`),
/// a story's card (`ConceptStoryStage`), or an assistant's own. This script
/// reads those links and writes them in the corner as small grey
/// citations in place of the button (product owner, 2027-01-01: "just say the
/// paper that it came from in small grey letters that are non disturbing; but
/// keep the link", "maybe shaulson et al 2024 makes sense"; "please just get rid
/// of that book icon; and always just show a simple XYZ et al 2022 type text").
/// The page's button is never seen. What does not fit
/// (a fourth source, a second one cited the same) is behind "+1", which opens
/// the window. In the window a source is its link, with nothing under it
/// (2026-12-31: "no need for so much text and subtext").
///
/// A name is never cut off ("i don't want these things to be cutoff; perhaps
/// they can be smaller even or just the author", the same day): a long title is
/// shortened to its speaker or its first part, and wraps if it is still long.
///
/// It is added where a page is read: when it is served, and when a slide goes
/// into an exported file. Thousands of saved slides so show it, and
/// their files stay as they were saved.
enum SlideSourcesDisplay {
    /// `data` with the script after it when it is a slide's page; as it is otherwise.
    static func page(_ data: Data, path: String) -> Data {
        guard path.lowercased().hasSuffix(".html"), marks.contains(where: { data.range(of: $0) != nil }) else { return data }
        return data + Data("\n<script>(\(script))()</script>".utf8)
    }

    private static let marks = [Data("data-canvas".utf8), Data(ConceptStoryStage.scriptName.utf8)]

    /// What a source is called on a slide: `cite(label)`. For a slide drawn
    /// without its page too (`DeckSlidePage`).
    static let names = #"""
      function clean(text) { return (text || '').replace(/\s+/g, ' ').replace(/\s*↗$/, '').trim(); }
      // "Shaulson, Cohen & Picard (2024) · The brain…" is "Shaulson et al. 2024".
      function cite(label) {
        var head = clean(label).split(/\s+[·|—–]\s+/)[0];
        var found = /^(.{2,70}?)[\s,(]+((?:19|20)\d\d[a-z]?)\b/.exec(head);
        if (!found || /[(:?!]/.test(found[1]) || found[1].length > 40) return brief(head);
        var people = found[1].split(/\s*,\s*(?:&\s*|and\s+)?|\s+&\s+|\s+and\s+/)
          .filter(function (name) { return name && !/^(?:[A-Z]\.?[\s-]?)+$/.test(name); });
        var several = /^.*? et al\b/.exec(found[1]);
        if (several) return several[0] + '. ' + found[2];
        var who = people.length > 2 && !/^et al/.test(people[1]) ? people[0] + ' et al.' : found[1].replace(/[\s,]+$/, '');
        return who + ' ' + found[2];
      }
      // A talk or a page goes by its speaker when its title names one, "… (Picard, Yale, Dec 2023)"
      // is "Picard 2023", and by the first part of its title otherwise. Nothing is cut inside a word or a phrase.
      function brief(title) {
        var name = "(?:(?:Dr|Prof)\\.? )?[A-Z][\\w’'.-]*(?: (?:[a-z]{2,3} )?[A-Z][\\w’'.-]*){1,3}";
        var said = /\(([A-Z][^(),]*?)(?:,[^()]*?)?,[^(),]*?((?:19|20)\d\d)\)\s*$/.exec(title);
        if (said) return said[1] + ' ' + said[2];
        said = new RegExp('\\((' + name + ')(?:,[^()]*)?\\)\\s*$').exec(title) ||
          new RegExp(' (?:by|with) (' + name + ')(?:, (?:Ph\\.?D|M\\.?D)\\.?)?$').exec(title);
        if (said) return said[1];
        return title.length > 40 ? title.split(/: | \(| [|–—-] |(?<=\?) /)[0] : title;
      }
    """#

    static let script = "function () {\n" + names + "\n" + drawing

    private static let drawing = #"""
      var MOST = 3, collecting = false;
      function links(scope) {
        return Array.prototype.map.call(scope.querySelectorAll('a[href]'), function (a) {
          var words = a.querySelector('span') || a, first = words.firstChild;
          var name = first && first.nodeType === 3 && first.data.trim() ? first.data : words.textContent;
          return { name: clean(name), url: a.href };
        }).filter(function (link) { return link.name && /^(https?|foreverlm):/i.test(link.url); })
          // In an exported file, a source with no page on the web is only named (`SlideWebLinks`).
          .map(function (link) { return /^foreverlm:unlinked/i.test(link.url) ? { name: link.name, url: '' } : link; });
      }
      // Each Sources button, the slide it is on, and how its links are read and its window opened.
      function windows() {
        var out = [];
        document.querySelectorAll('norn-controls').forEach(function (host) {
          var root = host.shadowRoot, button = root && root.querySelector('.sources'), popup = root && root.querySelector('dialog');
          if (!button || !popup) return;
          // Some windows also keep the slide's own notes ("Hypothetical model"): they stay within reach.
          function notes() { return Array.prototype.some.call(popup.querySelectorAll('.about, .extra'), function (box) { return clean(box.textContent); }); }
          out.push({ button: button, slide: host.parentElement, root: root, notes: notes, read: function () {
            if (button.hidden) return [];
            // Most fill the window when it opens: it is filled here without being shown.
            popup.showModal = function () {};
            try { if (button.onclick) button.onclick(); } catch (e) {}
            delete popup.showModal;
            host.removeAttribute('open');
            button.setAttribute('aria-expanded', 'false');
            return links(popup).map(function (link) { return { name: cite(link.name), full: link.name, url: link.url }; });
          } });
        });
        document.querySelectorAll('button').forEach(function (button) {
          if (!/^sources$/i.test(clean(button.getAttribute('aria-label') || button.textContent))) return;
          var slide = button.closest('[data-canvas], main > figure');
          var box = document.getElementById(button.getAttribute('aria-controls') || '') || button.nextElementSibling;
          if (!slide || !box) return;
          // A list of words alone, with nothing to open, is a note.
          function notes() { return !slide.querySelector('#from > p') && !links(box).length && !!clean(box.textContent).replace(/^sources\s*×?$/i, ''); }
          out.push({ button: button, slide: slide, notes: notes, read: function () {
            // A talk's slide names the talk over the link to its moment.
            var title = slide.querySelector('#from > p'), all = links(box);
            if (title && title.parentElement === box) all = [{ name: clean(title.textContent), url: all.length ? all[0].url : '' }];
            return all.map(function (link) { return { name: cite(link.name), full: link.name, url: link.url }; });
          } });
        });
        return out;
      }
      function onDark(slide, button) {
        for (var at = button; at; at = at.parentElement || (at.getRootNode().host || null)) {
          if (at === button || at.tagName === 'NORN-CONTROLS') continue;
          var rgb = (getComputedStyle(at).backgroundColor.match(/[\d.]+/g) || []).map(Number);
          if (rgb.length > 2 && (rgb.length < 4 || rgb[3] > .5)) return rgb[0] * .3 + rgb[1] * .59 + rgb[2] * .11 < 110;
          if (at === slide) break;
        }
        return false;
      }
      function draw(at) {
        var all = at.read(), notes = !!at.notes && at.notes(), key = JSON.stringify([all, notes]);
        if (at.slide.flmSources && at.slide.flmSources.isConnected && at.slide.flmSources.key === key) return;
        if (at.slide.flmSources) at.slide.flmSources.remove();
        at.slide.flmSources = null;
        at.button.style.visibility = 'hidden';
        if (!all.length && !notes) return;
        // All on one line: what does not fit goes behind "+1". One alone may take a second line.
        for (var most = MOST; most; most -= 1) {
          if (at.slide.flmSources) at.slide.flmSources.remove();
          var line = write(at, all, notes, key, most);
          if (line.children.length < 2 || line.offsetHeight < 2 * parseFloat(getComputedStyle(line).fontSize)) break;
        }
      }
      function write(at, all, notes, key, most) {
        var shown = [], rest = 0;
        all.forEach(function (link) {
          if (shown.length < most && !shown.some(function (other) { return other.name === link.name; })) shown.push(link); else rest += 1;
        });
        var host = document.createElement('foreverlm-sources'), root = host.attachShadow({ mode: 'open' });
        host.key = key;
        if (getComputedStyle(at.slide).position === 'static') at.slide.style.position = 'relative';
        var sheet = document.createElement('style'), line = document.createElement('div');
        sheet.textContent = ':host{all:initial;position:absolute;right:1.4cqw;bottom:.5cqw;z-index:11;max-width:60%}' +
          'div{display:flex;flex-wrap:wrap;justify-content:flex-end;align-items:baseline;gap:.5em;padding:.15em .4em;border-radius:.4em;background:rgba(255,255,255,.8);' +
          'font:400 max(1.1cqw,6px)/1.3 -apple-system,BlinkMacSystemFont,"Helvetica Neue",Arial,sans-serif;color:#6b757b;text-align:right}' +
          'div.dark{background:none;color:rgba(255,255,255,.72)}' +
          'a,button{all:unset;cursor:pointer}' +
          'button{flex:none}a:hover,button:hover{text-decoration:underline;text-underline-offset:.2em}' +
          'a:focus-visible,button:focus-visible{outline:2px solid currentColor;outline-offset:1px;border-radius:.2em}';
        if (onDark(at.slide, at.button)) line.className = 'dark';
        line.setAttribute('role', 'group');
        line.setAttribute('aria-label', 'Sources');
        shown.forEach(function (link, index) {
          if (index) line.append('\u00b7');
          var a = document.createElement(link.url ? 'a' : 'span');
          a.textContent = link.name;
          if (link.url) { a.href = link.url; a.target = '_blank'; a.rel = 'noopener'; }
          if (link.full !== link.name) a.setAttribute('aria-label', link.full);
          line.append(a);
        });
        if (rest || notes) {
          var more = document.createElement('button');
          more.textContent = rest ? '+' + rest : 'more';
          more.setAttribute('aria-label', rest ? 'All sources' : 'Sources and notes');
          more.setAttribute('aria-haspopup', 'dialog');
          more.onclick = function () { at.button.click(); };
          line.append(more);
        }
        // A click here is not one on the slide.
        host.addEventListener('click', function (event) { event.stopPropagation(); });
        root.append(sheet, line);
        at.slide.append(host);
        at.slide.flmSources = host;
        return line;
      }
      function update() {
        if (collecting) return;
        collecting = true;
        try {
          windows().forEach(function (at) {
            if (at.root && !at.root.flmShort) {
              at.root.flmShort = true;
              var rule = document.createElement('style');
              rule.textContent = 'dialog li small{display:none!important}' +
                'dialog li a>span{min-width:0;white-space:normal;overflow:visible}';
              at.root.append(rule);
            }
            var popup = at.root && at.root.querySelector('dialog');
            if (!(popup && popup.open)) draw(at);
          });
        } catch (e) {}
        collecting = false;
      }
      update();
      window.addEventListener('load', update);
      // A slide may show other sources after a click, and a story's card is drawn later.
      document.addEventListener('click', function () { setTimeout(update, 0); });
      var drawing = document.querySelector('main > figure') && new MutationObserver(update);
      if (drawing) drawing.observe(document.querySelector('main'), { childList: true, subtree: true });
    }
    """#
}

/// A site kept in the library at a web address on this Mac,
/// `http://127.0.0.1:<port>/<site-id>/`, served live from the library by the
/// app (`LocalSiteHTTPServer`), so it opens in any browser here — the in-app
/// browser of Codex or ChatGPT included — with the library's copy the only
/// one (product owner, 2026-12-11: "i have a site here in foreverlm; i want to
/// open it in codex and paste a link in the in-app browser"). The same address
/// names the site to ForeverLM's MCP site tools, so one link both shows the
/// site and asks a chat to change it.
///
/// The listener binds 127.0.0.1 only, on a port of its own (the MCP loopback
/// port + 100), and serves the pages under the same sandbox policy as
/// `foreverlm-site://`: scripts run in an opaque origin.
enum LocalSiteWebAddress {
    static var port: UInt16 { ForeverLMRuntimeIdentity.mcpLoopbackPort + 100 }
    static let loopbackHosts: Set<String> = ["127.0.0.1", "localhost"]

    /// The address of a site's start page.
    static func url(artifactID: String) -> URL {
        URL(string: "http://127.0.0.1:\(port)/\(artifactID.lowercased())/")!
    }

    /// The site a loopback address names (any ForeverLM port, so a link
    /// copied from the Dev app still names its site), or nil.
    static func siteID(from url: URL) -> String? {
        guard url.scheme?.lowercased() == "http",
              let host = url.host?.lowercased(), loopbackHosts.contains(host) else { return nil }
        guard let first = url.pathComponents.first(where: { $0 != "/" }) else { return nil }
        return LocalSiteServing.siteID(from: URL(string: "\(LocalSiteServing.scheme)://\(first.lowercased())/") ?? url)
    }

    /// The loopback address of a library site's file:
    /// `foreverlm-site://<id>/scan.webp` → `http://127.0.0.1:<port>/<id>/scan.webp`,
    /// query and fragment kept. A site's link that opens "in a new window"
    /// goes there, where a browser can show it; nothing outside this app
    /// reads `foreverlm-site://`. Nil for any other address.
    static func webURL(forLibraryURL url: URL) -> URL? {
        guard let id = LocalSiteServing.siteID(from: url),
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        let path = components.percentEncodedPath
        components.scheme = "http"
        components.host = "127.0.0.1"
        components.port = Int(port)
        components.user = nil
        components.password = nil
        components.percentEncodedPath = "/\(id)" + (path.hasPrefix("/") ? path : "/" + path)
        return components.url
    }

    /// The library address a loopback request path stands for:
    /// `/<id>/about.html` → `foreverlm-site://<id>/about.html`. Nil when the
    /// path names no site.
    static func libraryURL(forPath path: String, query: String) -> URL? {
        let parts = path.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: true)
        guard let first = parts.first else { return nil }
        let id = String(first).lowercased()
        let rest = parts.count > 1 ? String(parts[1]) : ""
        var address = "\(LocalSiteServing.scheme)://\(id)/\(rest)"
        if !query.isEmpty { address += "?\(query)" }
        guard let url = URL(string: address), LocalSiteServing.siteID(from: url) == id else { return nil }
        return url
    }

    /// Whether a request's `Host` names this Mac's loopback at `port`. A page
    /// that rebinds its own hostname to 127.0.0.1 still sends that hostname,
    /// so it is refused.
    static func isLoopbackHost(_ hostHeader: String?, port: UInt16) -> Bool {
        guard let value = hostHeader?.lowercased() else { return false }
        return loopbackHosts.contains { value == "\($0):\(port)" }
    }
}

// MARK: - What a page says

/// The words a saved page shows, read from its HTML. Here, beside the serving
/// rules, because the Mac and the phone both compile this file: the Mac keeps
/// them as a site's text copy (`LocalSite.visibleText`), and both read a
/// concept card's page with them to find the sentence the card was saved with
/// (`ConceptCardPoint`), which only comes out when the two read alike.
enum SitePageText {
    /// The visible text of an HTML page: scripts, styles and tags dropped,
    /// entities decoded, block boundaries kept as line breaks. Good enough
    /// for a chat to know what a page says; the Mac refreshes a linked site's
    /// copy from the rendered page when the site is next opened.
    static func visible(ofHTML html: String) -> String {
        var text = html
        for tag in ["script", "style", "noscript", "template", "svg", "head"] {
            text = text.replacingOccurrences(of: "(?is)<\(tag)\\b[^>]*>.*?</\(tag)>", with: " ", options: .regularExpression)
        }
        text = text.replacingOccurrences(of: "(?is)<!--.*?-->", with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: "(?i)<br\\s*/?>", with: "\n", options: .regularExpression)
        text = text.replacingOccurrences(of: "(?i)</?(p|div|h[1-6]|li|ul|ol|tr|td|th|section|article|header|footer|nav|main|aside|blockquote|pre|table|figure|figcaption|dt|dd|hr)\\b[^>]*>", with: "\n", options: .regularExpression)
        text = text.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        text = decodeEntities(text)
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.replacingOccurrences(of: "[ \\t\\u{00A0}]+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces) }
        return normalized(lines.joined(separator: "\n"))
    }

    /// The named entities a page's text is likely to carry, decoded. The
    /// numeric forms (`&#8217;`, `&#x2019;`) are decoded by rule.
    static let namedEntities: [String: Character] = [
        "nbsp": " ", "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'",
        "mdash": "\u{2014}", "ndash": "\u{2013}", "hellip": "\u{2026}", "copy": "\u{00A9}",
        "lsquo": "\u{2018}", "rsquo": "\u{2019}", "ldquo": "\u{201C}", "rdquo": "\u{201D}",
        "middot": "\u{00B7}", "bull": "\u{2022}", "times": "\u{00D7}", "deg": "\u{00B0}",
        "reg": "\u{00AE}", "trade": "\u{2122}", "laquo": "\u{00AB}", "raquo": "\u{00BB}",
    ]

    static func decodeEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        let chars = Array(text)
        var out = ""
        out.reserveCapacity(text.count)
        var index = 0
        while index < chars.count {
            if chars[index] == "&", let (char, length) = decodeEntity(in: chars, at: index) {
                out.append(char)
                index += length
            } else {
                out.append(chars[index])
                index += 1
            }
        }
        return out
    }

    /// The character an entity at `index` stands for and how many source
    /// characters it spans, or nil when the `&` there begins no entity.
    static func decodeEntity(in chars: [Character], at index: Int) -> (Character, Int)? {
        guard index < chars.count, chars[index] == "&" else { return nil }
        var end = index + 1
        let limit = min(chars.count, index + 12)
        while end < limit, chars[end] != ";" {
            let char = chars[end]
            guard char.isLetter || char.isNumber || char == "#" else { return nil }
            end += 1
        }
        guard end < limit, chars[end] == ";", end > index + 1 else { return nil }
        let body = String(chars[(index + 1)..<end])
        let length = end - index + 1
        if body.hasPrefix("#") {
            let digits = body.dropFirst()
            let value: UInt32?
            if digits.hasPrefix("x") || digits.hasPrefix("X") {
                value = UInt32(digits.dropFirst(), radix: 16)
            } else {
                value = UInt32(digits)
            }
            guard let value, let scalar = Unicode.Scalar(value) else { return nil }
            return (Character(scalar), length)
        }
        guard let char = namedEntities[body] else { return nil }
        return (char, length)
    }

    /// A page's text made storable: runs of blank lines folded to one,
    /// surrounding spaces dropped, nothing when there is nothing. A list item
    /// keeps the spaces before its marker, because the text is Markdown and
    /// that indentation is the nesting (`LinkedPage.normalizedText`).
    static func normalized(_ raw: String) -> String {
        var lines: [String] = []
        var blankRun = 0
        for line in raw.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                blankRun += 1
                if blankRun == 1, !lines.isEmpty { lines.append("") }
            } else {
                blankRun = 0
                if isListItem(trimmed) {
                    let leading = line.prefix(while: { $0 == " " || $0 == "\t" }).replacingOccurrences(of: "\t", with: "  ")
                    lines.append(leading + trimmed)
                } else {
                    lines.append(trimmed)
                }
            }
        }
        while lines.last == "" { lines.removeLast() }
        return lines.joined(separator: "\n")
    }

    /// A Markdown list item: `- `, `* `, `+ ` or `1. ` after any indentation.
    static func isListItem(_ trimmedLine: String) -> Bool {
        if trimmedLine.hasPrefix("- ") || trimmedLine.hasPrefix("* ") || trimmedLine.hasPrefix("+ ") { return true }
        let digits = trimmedLine.prefix(while: \.isNumber)
        guard !digits.isEmpty, digits.count < 4 else { return false }
        return trimmedLine.dropFirst(digits.count).hasPrefix(". ")
    }
}

extension ConceptCardPoint {
    /// The sentence or two a card was saved with, read from its text copy
    /// and its page's HTML: what is shown beside the picture. Nil when the
    /// copy keeps none, and when the page already says it itself.
    static func shown(inTextCopy copy: String, pageHTML: String) -> String? {
        let pageText = SitePageText.visible(ofHTML: pageHTML)
        guard let point = point(inTextCopy: copy, pageText: pageText), !isSaid(point, byPageText: pageText) else { return nil }
        return point
    }
}

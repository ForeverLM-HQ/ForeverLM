#if os(macOS)
import Foundation

// MARK: - Explain This Later: the visual explainer's writing
//
// Product owner, 2026-12-10: "I have a random idea that I want to explore, and
// I want it to be visually explained … the AI should do work in the background
// to synthesize this and visualize it as a nice visual workflow and a site with
// mostly images … A good example would be the Coral walkthrough site."
//
// The model writes one self-contained page in the manner of "How Coral learns
// a cell": a journal explainer whose every figure works. Recall mode is not
// left to the model: the page marks its figures (`figure[data-recall]`) and
// key facts (`.k`), and `VisualExplainerPage.assemble` adds the one recall kit
// every explainer shares, so the mode works the same on each.

enum VisualExplainerWriting {
    /// Room for a page of eight or so working figures.
    static let maxTokens = 32_000
    static let temperature = 0.6
    /// Characters of source text one writing call carries, shared across the
    /// sources; a long source is cut, and the writer is told where.
    static let sourceCharacterBudget = 120_000

    struct SourceText: Equatable, Sendable {
        let id: String
        let title: String
        let author: String?
        let sourceType: String
        let text: String
        let truncated: Bool
    }

    /// Each source's share of the budget: an even split, with what a short
    /// source leaves over handed to the longer ones.
    static func budgeted(_ sources: [(id: String, title: String, author: String?, sourceType: String, text: String)]) -> [SourceText] {
        guard !sources.isEmpty else { return [] }
        var remaining = sourceCharacterBudget
        var left = sources.count
        var allowance: [String: Int] = [:]
        for source in sources.sorted(by: { $0.text.count < $1.text.count }) {
            let share = remaining / max(left, 1)
            let take = min(source.text.count, share)
            allowance[source.id] = take
            remaining -= take
            left -= 1
        }
        return sources.map { source in
            let limit = allowance[source.id] ?? 0
            let cut = source.text.count > limit
            return SourceText(
                id: source.id,
                title: source.title,
                author: source.author,
                sourceType: source.sourceType,
                text: cut ? String(source.text.prefix(limit)) : source.text,
                truncated: cut
            )
        }
    }

    /// The writer's turn: what to explain, and the text of every source it
    /// stands on.
    static func userMessage(topic: String, notes: String?, sources: [SourceText]) -> String {
        var parts: [String] = []
        parts.append("Explain this visually: \(topic)")
        if let notes = notes?.trimmingCharacters(in: .whitespacesAndNewlines), !notes.isEmpty {
            parts.append("What the learner said about it:\n\(notes)")
        }
        if sources.isEmpty {
            parts.append("No library source is attached. Explain it from what is well established, say in the footer that the page is written from general knowledge rather than from a source, and mark anything uncertain as such.")
        } else {
            parts.append("Ground every claim in these sources. Put each source's link, foreverlm://source/<id> with its title as the link text, alone in its own <p> near the top.")
            for source in sources {
                var header = "SOURCE id=\(source.id) · \(source.sourceType) · \(source.title)"
                if let author = source.author, !author.isEmpty { header += " · \(author)" }
                let ending = source.truncated ? "\n[The text is cut here; the source goes on.]" : ""
                parts.append("\(header)\n\(source.text)\(ending)")
            }
        }
        return parts.joined(separator: "\n\n")
    }

    static let systemPrompt = """
    You write a visual explainer: one self-contained HTML page that makes an idea understandable mostly through pictures, the way a careful journal explainer in the distill.pub manner does. The reader is a curious, scientifically trained learner who thinks visually and from first principles, and who will come back to this page later to remember the idea.

    The shape of the page:
    - A title, a one-paragraph dek that states the whole idea in plain words, then the argument in 6 to 10 short sections. Each section: a small label, a heading that is itself a claim, one or two short paragraphs, and one figure.
    - Concrete before abstract. Define every term the first time it appears. Say why, not only what.
    - The figures carry the explanation. Every figure works: an inline SVG that animates (requestAnimationFrame or CSS animation) or that the reader changes with buttons, toggles or a slider, so they see the mechanism behave differently under different conditions. A static diagram is acceptable for at most two figures. Label every part in words; use readable text sizes (13px and up).
    - Where you simulate a process rather than show measured data, say so in the caption ("a teaching simulation, not data").
    - End with a footer naming what the page was built from.

    The markup contract (the app adds recall mode on top of it, so follow it exactly):
    - Each figure is <figure data-id="short-id" data-recall="A question the reader answers by redrawing this figure from memory."> holding <div class="fc"> … the figure … </div> then <figcaption><b>Short title.</b> One or two sentences.</figcaption>. Add class="wide" to a figure that needs the full width.
    - Wrap each key fact, number or term worth remembering in <span class="k">…</span>, a few per section.
    - Do not write a recall toggle, veils, grade buttons, or any localStorage code: the app adds them.

    Technical rules:
    - One complete document starting with <!DOCTYPE html>: inline <style> and inline <script> only. Load nothing from the network: no fonts, scripts, images or CDNs. Use font-family Spectral, Georgia, serif for prose and Inter, system-ui, sans-serif for figures.
    - Layout: a reading column about 680px wide, wide figures up to 1100px, works on a narrow window. Support light and dark with color-scheme: light dark and light-dark() colours. Keep a small palette with a meaning per colour, and say the meaning in a comment at the top of the style.
    - SVGs use a viewBox and width:100%. Respect prefers-reduced-motion.
    - The page runs in a sandbox where localStorage and cookies throw; never touch them.
    - Scripts must not throw: wrap each figure's code in its own block, and guard element lookups.

    Return only the HTML document, nothing before or after it.
    """
}

extension AIService {
    /// Write a visual explainer page on the given model. Returns the HTML
    /// document; a reply with no document, or with no figure in it, is not
    /// a page.
    func writeVisualExplainer(
        topic: String,
        notes: String?,
        sources: [VisualExplainerWriting.SourceText],
        config: AITaskConfig
    ) async throws -> String {
        let response = try await call(
            config: config,
            system: VisualExplainerWriting.systemPrompt,
            user: VisualExplainerWriting.userMessage(topic: topic, notes: notes, sources: sources),
            maxTokens: VisualExplainerWriting.maxTokens,
            temperature: VisualExplainerWriting.temperature,
            allowsResponseCache: false,
            sourceTitle: topic,
            subjectID: sources.first?.id,
            subjectType: sources.first?.sourceType
        )
        guard let html = Self.htmlDocument(in: response),
              html.range(of: "<figure", options: .caseInsensitive) != nil else {
            throw AIError.invalidResponse
        }
        return html
    }
}

// MARK: - The recall kit every explainer shares

enum VisualExplainerPage {
    /// The page with the shared recall mode added: its styles before
    /// </head>, the bar after <body>, its script before </body>. A page
    /// missing any of those tags gets the piece at its start or end.
    static func assemble(_ html: String) -> String {
        var page = html
        if let head = page.range(of: "</head>", options: .caseInsensitive) {
            page.insert(contentsOf: kitStyle, at: head.lowerBound)
        } else {
            page = kitStyle + page
        }
        if let body = page.range(of: "<body[^>]*>", options: [.regularExpression, .caseInsensitive]) {
            page.insert(contentsOf: kitBar, at: body.upperBound)
        } else {
            page = kitBar + page
        }
        if let end = page.range(of: "</body>", options: [.caseInsensitive, .backwards]) {
            page.insert(contentsOf: kitScript, at: end.lowerBound)
        } else {
            page += kitScript
        }
        return page
    }

    static let kitStyle = """
    <style id="flm-recall-kit">
    .flm-bar{position:sticky;top:0;z-index:50;display:flex;flex-wrap:wrap;gap:8px 16px;align-items:center;justify-content:flex-end;padding:8px max(4vw,16px);font:14px Inter,system-ui,sans-serif;background:color-mix(in srgb,Canvas 92%,transparent);backdrop-filter:blur(8px);border-bottom:1px solid color-mix(in srgb,CanvasText 12%,transparent)}
    .flm-bar span{opacity:.7;white-space:nowrap}
    .flm-bar label{display:inline-flex;align-items:center;gap:8px;cursor:pointer}
    .flm-bar button,.flm-veil button,.flm-grade button{font:500 14px Inter,system-ui,sans-serif;min-height:34px;padding:0 12px;border-radius:8px;border:1px solid color-mix(in srgb,CanvasText 20%,transparent);background:Canvas;color:CanvasText;cursor:pointer}
    .flm-grade button.on{background:CanvasText;color:Canvas}
    figure[data-recall] .fc{position:relative}
    .flm-veil{display:none}
    body.flm-recall figure.flm-hidden .flm-veil{display:flex;position:absolute;inset:0;z-index:5;background:#14110f;color:#f1f0f6;flex-direction:column;justify-content:center;align-items:flex-start;gap:12px;padding:clamp(18px,4vw,40px);border-radius:inherit}
    .flm-veil .q{font:500 clamp(19px,2.3vw,25px)/1.25 Spectral,Georgia,serif;max-width:30em}
    .flm-veil button{background:#f1f0f6;color:#14110f;border:0}
    .flm-grade{display:none;gap:8px;align-items:center;flex-wrap:wrap;margin-top:10px;font:14px Inter,system-ui,sans-serif}
    body.flm-recall figure.flm-revealed .flm-grade{display:flex}
    body.flm-recall .k{background:#14110f;color:transparent;border-radius:3px;cursor:pointer;user-select:none}
    body.flm-recall .k.flm-seen{background:color-mix(in srgb,#e4572e 16%,transparent);color:inherit;cursor:auto}
    body.flm-recall figure.flm-hidden figcaption{filter:blur(5px);user-select:none}
    </style>
    """

    static let kitBar = """
    <div class="flm-bar"><span id="flm-score">Recall mode is off</span><label><input type="checkbox" id="flm-recall"> Recall mode</label><button type="button" id="flm-reset">Hide all again</button></div>
    """

    static let kitScript = """
    <script id="flm-recall-kit-script">
    (function(){
      var figs=[].slice.call(document.querySelectorAll('figure[data-recall]')), grades={}, LBL=['Missed','Partly','Got it'];
      var on=function(){return document.body.classList.contains('flm-recall')};
      figs.forEach(function(f,i){
        if(!f.dataset.id)f.dataset.id='f'+i;
        var fc=f.querySelector('.fc')||f;
        var v=document.createElement('div');v.className='flm-veil';
        var q=document.createElement('div');q.className='q';q.textContent=f.dataset.recall;
        var b=document.createElement('button');b.type='button';b.textContent='Reveal';
        b.onclick=function(){f.classList.remove('flm-hidden');f.classList.add('flm-revealed')};
        v.appendChild(q);v.appendChild(b);fc.appendChild(v);
        var g=document.createElement('div');g.className='flm-grade';
        g.innerHTML='Did you have it? <button type="button" data-g="2">Got it</button><button type="button" data-g="1">Partly</button><button type="button" data-g="0">Missed</button><span></span>';
        g.onclick=function(e){var t=e.target.closest('[data-g]');if(!t)return;grades[f.dataset.id]=+t.dataset.g;
          [].forEach.call(g.querySelectorAll('[data-g]'),function(x){x.classList.toggle('on',x===t)});
          g.querySelector('span').textContent='Graded: '+LBL[+t.dataset.g];score()};
        (f.querySelector('figcaption')||fc).after(g);
      });
      function score(){var s=document.getElementById('flm-score');if(!s)return;
        if(!on()){s.textContent='Recall mode is off';return}
        var vals=Object.keys(grades).map(function(k){return grades[k]}), got=vals.filter(function(x){return x===2}).length;
        s.textContent=got+' of '+figs.length+' recalled \\u00b7 '+vals.length+' graded'}
      function hideAll(){figs.forEach(function(f){f.classList.add('flm-hidden');f.classList.remove('flm-revealed')});
        [].forEach.call(document.querySelectorAll('.k'),function(k){k.classList.remove('flm-seen')})}
      document.addEventListener('click',function(e){var k=e.target.closest&&e.target.closest('.k');if(k&&on())k.classList.add('flm-seen')});
      var t=document.getElementById('flm-recall');
      if(t)t.onchange=function(){document.body.classList.toggle('flm-recall',t.checked);if(t.checked)hideAll();score()};
      var r=document.getElementById('flm-reset');
      if(r)r.onclick=function(){grades={};[].forEach.call(document.querySelectorAll('.flm-grade'),function(g){[].forEach.call(g.querySelectorAll('button'),function(x){x.classList.remove('on')});g.querySelector('span').textContent=''});if(on())hideAll();score()};
      score();
    })();
    </script>
    """
}
#endif

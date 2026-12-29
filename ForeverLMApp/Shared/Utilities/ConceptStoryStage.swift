import Foundation

/// The page a story's pictures are drawn on (`ConceptStory`). The app draws the rows, words, map
/// and buttons; a drawing is a script's, so it needs a page, and this is one the app serves from
/// the card's own address (`LocalSiteServing.answer`), under the same sandbox as the card's files.
///
/// The scripts the story names define `DRAWINGS`, a drawing by its name:
/// - a function of the seconds since it was opened, returning SVG in a 400 × 260 space; or
/// - an object: `live(t, dt, state)` returning SVG, and where wanted `still()` for what does not
///   move, `box` (a viewBox), `init(state)`, `text(state)` for a line under it, `drag(x, y, state)`,
///   and `control`: `{type: 'toggle' | 'button' | 'choice' | 'range', label, options, on, auto}` with
///   `max` and `again` for a button, `range` and `start` for a range. The control's value is `state.v`.
///
/// A picture (`image`) moves to the part each of the words is about, and rings what is marked there.
enum ConceptStoryStage {
    /// The page's name at the card's address. No file of a card's own takes it.
    static let pageName = "foreverlm-story-stage.html"
    static let messageName = "foreverlmStory"

    /// What the app itself answers at a card's address.
    static func served(_ path: String) -> (text: String, type: String)? {
        switch path {
        case "/" + pageName: (html, "text/html")
        case "/" + scriptName: (script, "application/javascript")
        default: nil
        }
    }

    static func url(site: URL, drawings: [String]) -> URL {
        var components = URLComponents(url: site.appendingPathComponent(pageName), resolvingAgainstBaseURL: false)
        components?.queryItems = [URLQueryItem(name: "drawings", value: drawings.joined(separator: ","))]
        return components?.url ?? site
    }

    /// What the page needs to draw a card's picture.
    struct Picture: Codable, Equatable, Sendable {
        var id: String
        var title: String
        var drawing: String?
        var image: String?
        var views: [[Double]]?
        var marks: [[Double]?]?

        init(_ card: ConceptStory.Card) {
            (id, title, drawing, image) = (card.id, card.title, card.drawing, card.image)
            (views, marks) = (card.views, card.marks)
        }
    }

    private static func json(_ value: some Encodable) -> String {
        // The values are the story's own strings and numbers; a number that is not one is the only way to fail.
        guard let data = try? JSONEncoder().encode(value), let text = String(data: data, encoding: .utf8) else { return "null" }
        return text
    }

    /// Shows a card's picture; `part` is which of its words is read.
    static func show(_ picture: Picture, part: Int) -> String { "story.show(\(json(picture)), \(part))" }
    static func part(_ part: Int) -> String { "story.part(\(part))" }

    /// Small pictures beside each other, `columns` a line, each `width` × `height`, on `ground`: one
    /// photograph of the page is many of the map's pictures. The call answers once all are drawn.
    static func sheet(_ pictures: [Picture], columns: Int, width: Int, height: Int, ground: String) -> String {
        "return await story.sheet(\(json(pictures)), \(columns), \(width), \(height), \(json(ground)))"
    }

    static let html = #"""
    <!doctype html>
    <html lang="en">
    <head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1">
    <title>Picture</title>
    <style>
    :root{color-scheme:dark}
    *{box-sizing:border-box}
    html,body{height:100%;margin:0;overflow:hidden;background:transparent;color:#fff;font:17px/1.3 ui-rounded,-apple-system,BlinkMacSystemFont,sans-serif;-webkit-user-select:none;user-select:none;-webkit-tap-highlight-color:transparent}
    svg text{font-family:inherit}
    #card{height:100%;display:flex;flex-direction:column;align-items:center;gap:6px}
    #stage{flex:1;min-height:0;width:100%;display:block}
    #note{text-align:center;font-size:15px;opacity:.85;padding:0 12px}#note:empty,#control:empty{display:none}
    #control{display:flex;flex-wrap:wrap;justify-content:center;gap:8px;padding:0 12px 4px}
    #control button{font:600 16px/1 ui-rounded,-apple-system,sans-serif;color:inherit;min-height:44px;padding:0 18px;border:0;border-radius:22px;background:#ffffff2b;cursor:pointer}
    #control button:hover{background:#ffffff40}#control button:active{background:#ffffff59}
    #control button[aria-pressed="true"]{background:#fff;color:#0b2462}
    #control label{display:flex;align-items:center;gap:12px;min-height:44px}#control input{width:min(46vw,260px)}
    :focus-visible{outline:3px solid #ffc65c;outline-offset:2px}
    #sheet{position:absolute;left:0;top:0;display:grid}#sheet:empty{display:none}#sheet svg{display:block}
    </style>
    </head>
    <body>
    <div id="card"><svg id="stage" role="img"><g id="still"></g><g id="live"></g></svg><div id="note" aria-live="polite"></div><div id="control"></div></div>
    <div id="sheet"></div>
    <script>
    const story=(()=>{
      const $=id=>document.getElementById(id),still=matchMedia('(prefers-reduced-motion: reduce)');
      const tell=m=>{try{webkit.messageHandlers.foreverlmStory.postMessage(m)}catch{}};
      const sizes={};
      // A picture's size in pixels, which its views and marks are given in.
      const size=async file=>sizes[file]||=await(async()=>{const i=new Image;i.src=file;await i.decode();return [i.naturalWidth,i.naturalHeight]})();
      const drawings=()=>typeof DRAWINGS==='undefined'?{}:DRAWINGS;
      const missing=text=>({box:'0 0 400 260',live:()=>`<text x="200" y="134" text-anchor="middle" fill="#fff" font-size="15">${text}</text>`,missing:true});
      const found={};
      // Every kind of picture in one shape.
      const scene=async p=>found[p.id]||=await(async()=>{
        if(p.image){try{const [w,h]=await size(p.image),img=`<rect width="${w}" height="${h}" fill="#fff"/><image href="${encodeURI(p.image)}" width="${w}" height="${h}"/>`;
          const views=p.views||[[0,0,w,h]];return {image:true,views,marks:p.marks||[],box:views[0].join(' '),thumb:img,still:()=>`<clipPath id="cut"><rect id="cut-to"/></clipPath><g clip-path="url(#cut)">${img}</g>`,live:()=>''}}
          catch{return missing('This picture could not be read')}}
        const d=drawings()[p.drawing];
        return typeof d==='function'?{live:d}:d&&d.live?d:missing('This drawing is not in the story’s scripts')})();
      const start=s=>{const c=s.control,v={v:c?.type==='range'?s.start:c?.type==='toggle'?!!c.on:0,auto:c?.auto};s.init?.(v);return v};
      let shown=null,now=null,part=0,state={},t=0,last,settle=0,view=null;
      function look(dt){
        const i=Math.min(part,now.views.length-1),to=now.views[i],m=now.marks[i],cut=$('cut-to');if(!cut)return '';
        view=view&&dt&&!still.matches?view.map((x,k)=>x+(to[k]-x)*Math.min(1,dt*7)):[...to];
        const [x,y,w,h]=view,p=w*.008;$('stage').setAttribute('viewBox',view.join(' '));
        for(const [k,v] of Object.entries({x,y,width:w,height:h,rx:w*.02}))cut.setAttribute(k,v);
        return m?`<rect x="${m[0]-p}" y="${m[1]-p}" width="${m[2]+2*p}" height="${m[3]+2*p}" rx="${w*.02}" fill="none" stroke="#e8590c" stroke-width="${p}" opacity="${(.72+.28*Math.sin(t*3)).toFixed(2)}"/>`:'';
      }
      // Change only what differs from the last frame, so painted pieces stay loaded and never blink.
      const spare=document.createElementNS('http://www.w3.org/2000/svg','g');
      function sync(a,b){let x=a.firstChild,y=b.firstChild;while(y){const n=y.nextSibling;if(!x)a.append(y);else if(x.nodeName!==y.nodeName){const z=x.nextSibling;a.replaceChild(y,x);x=z}else{if(x.nodeType===3){if(x.data!==y.data)x.data=y.data}else{for(const q of y.attributes)if(x.getAttribute(q.name)!==q.value)x.setAttribute(q.name,q.value);for(const q of [...x.attributes])if(!y.hasAttribute(q.name))x.removeAttribute(q.name);sync(x,y)}x=x.nextSibling}y=n}while(x){const z=x.nextSibling;x.remove();x=z}}
      function draw(dt){
        t+=dt;const was=state.v;spare.innerHTML=now.views?look(dt):now.live(t,dt,state);sync($('live'),spare);
        const text=now.text?.(state)||'';if($('note').textContent!==text)$('note').textContent=text;
        if(state.auto&&was!==state.v)$('control').firstChild?.setAttribute('aria-pressed',state.v);
      }
      function frame(time){
        requestAnimationFrame(frame);if(last!=null&&time-last<30)return;
        const dt=Math.max(0,Math.min(.05,(time-(last??time))/1000));last=time;
        // With Reduce Motion a drawing comes to rest, and moves again only when it is used.
        if(now&&!document.hidden&&(!still.matches||settle>0)){settle-=dt;draw(dt)}
      }
      function control(){
        const c=now.control,b=$('control');b.textContent='';if(!c)return;
        const button=(text,pressed,run)=>{const e=document.createElement('button');e.textContent=text;if(pressed!=null)e.setAttribute('aria-pressed',pressed);e.onclick=()=>{run();settle=7;control()};b.append(e)};
        if(c.type==='toggle')button(c.label,state.v,()=>{state.v=!state.v;state.auto=false});
        if(c.type==='button'){const done=state.v>=now.max;button(done?now.again:c.label,null,()=>{state.v=done?0:state.v+1})}
        if(c.type==='choice')c.options.forEach((o,i)=>button(o,state.v===i,()=>{state.v=i}));
        if(c.type==='range'){const l=document.createElement('label'),i=document.createElement('input');l.textContent=c.label;Object.assign(i,{type:'range',min:now.range[0],max:now.range[1]});i.value=state.v;i.oninput=()=>{state.v=+i.value;settle=1};l.append(i);b.append(l)}
      }
      async function show(p,at){
        shown=p.id;const s=await scene(p);if(shown!==p.id)return;
        now=s;part=at;state=start(s);t=0;settle=7;view=null;
        const stage=$('stage');stage.setAttribute('viewBox',s.box||'0 0 400 260');stage.setAttribute('aria-label',p.title);stage.style.cursor=s.drag?'grab':'';stage.style.touchAction=s.drag?'none':'pan-y';
        $('still').innerHTML=s.still?.()||'';control();draw(0);
      }
      // Labels too small to read in a small picture are left out of it.
      const bare=s=>s.replace(/<text\b[^>]*font-size="([\d.]+)"[^>]*>.*?<\/text>/g,(m,z)=>z<22?'':m);
      async function sheet(list,columns,width,height,ground){
        const box=$('sheet'),parts=[];$('card').hidden=true;$('card').style.display='none';
        for(const p of list){let s=await scene(p),art='';
          try{if(s.missing)art='';else if(s.thumb)art=s.thumb;else{const v=start(s);if(s.init)for(let i=0;i<70;i++)art=s.live(i*.05,.05,v);else art=s.live(2.6,.05,v);art=bare((s.still?.()||'')+art)}}catch(e){art=''}
          parts.push(`<svg width="${width}" height="${height}" style="background:${ground}" viewBox="${s.box||'0 0 400 260'}" preserveAspectRatio="xMidYMid ${s.image?'slice':'meet'}">${art}</svg>`)}
        box.style.gridTemplateColumns=`repeat(${columns},${width}px)`;box.innerHTML=parts.join('');
        const files=new Set([...box.querySelectorAll('image')].map(e=>e.getAttribute('href')));
        await Promise.all([...files].map(f=>{const i=new Image;i.src=f;return i.decode().catch(()=>{})}));
        await new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)));return list.length;
      }
      const stage=$('stage'),point=e=>{const p=new DOMPoint(e.clientX,e.clientY).matrixTransform(stage.getScreenCTM().inverse());now.drag(p.x,p.y,state);settle=5};
      let down=false,sx=null,sy;
      stage.onpointerdown=e=>{if(now?.drag){stage.setPointerCapture(e.pointerId);down=true;point(e)}};
      stage.onpointermove=e=>down&&point(e);stage.onpointerup=stage.onpointercancel=()=>down=false;
      // A sideways swipe over the picture turns the card, except where the picture itself is dragged.
      addEventListener('touchstart',e=>{sx=e.touches.length>1||(e.target.closest('#stage')&&now?.drag)||e.target.type==='range'?null:e.touches[0].clientX;sy=e.touches[0].clientY},{passive:true});
      addEventListener('touchend',e=>{if(sx==null)return;const dx=e.changedTouches[0].clientX-sx,dy=e.changedTouches[0].clientY-sy;sx=null;if(Math.abs(dx)>50&&Math.abs(dx)>2*Math.abs(dy))tell({turn:dx<0?'next':'back'})},{passive:true});
      requestAnimationFrame(frame);
      return {show,sheet,part:n=>{part=n;settle=3}};
    })();
    for(const file of (new URLSearchParams(location.search).get('drawings')||'').split(',').filter(Boolean)){const s=document.createElement('script');s.src=file;s.async=false;document.head.append(s)}
    </script>
    </body>
    </html>
    """#

    // MARK: The story as a page

    /// The script behind a story's own page, which draws each card's picture over its words.
    static let scriptName = "foreverlm-story-page.js"
    /// On a slide of the page (`script`) until its picture is drawn, so that it is photographed and
    /// shown only then.
    static let drawingMark = "data-foreverlm-drawing"
    /// Marks an `index.html` written from the story, which is written again when the story changes.
    /// A page without it is the caller's own and stays.
    static let pageMarker = "<meta name=\"generator\" content=\"ForeverLM story\">"

    /// The `index.html` of a story saved without one: every card's title and words in order. The
    /// quiz and circling work on it, search and chat read it, and so does the reader of a version of
    /// the app from before stories. The hosted gateway writes the same page (`concept-story.ts`).
    static func page(_ story: ConceptStory) -> String {
        func safe(_ text: String) -> String {
            text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: "\"", with: "&quot;")
        }
        var lines: [String] = []
        func write(_ cards: [ConceptStory.Card]) {
            for card in cards {
                let question = card.question.map { " data-recall=\"\(safe($0))\"" } ?? ""
                lines.append("<figure id=\"\(safe(card.id))\"\(question)><h2>\(safe(card.title))</h2>"
                    + card.words.map { "<p>\(safe($0))</p>" }.joined() + "</figure>")
                for row in card.rows ?? [] { write(row.cards) }
            }
        }
        write(story.cards)
        return """
        <!doctype html>
        <html lang="en">
        <head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">\(pageMarker)<title>\(safe(story.title))</title>
        <style>:root{color-scheme:dark}body{margin:0;padding:18px;background:\(story.ground ?? ConceptStory.plainGround);color:#fff;font:18px/1.4 ui-rounded,-apple-system,sans-serif}main{display:grid;grid-template-columns:repeat(auto-fill,minmax(min(100%,300px),1fr));gap:16px}figure{margin:0;padding:12px;border-radius:14px;background:#0003}figure svg,figure img{display:block;width:100%;height:190px;object-fit:contain}h1{font-size:26px;margin:0 0 14px}h2{font-size:18px;margin:8px 0 4px}p{margin:0 0 6px}figure:target{outline:3px solid #fff}</style></head>
        <body\(story.intro.map { " data-recall-intro=\"\(safe($0))\"" } ?? "")><h1>\(safe(story.title))</h1><main>
        \(lines.joined(separator: "\n"))
        </main><script src="\(scriptName)"></script></body>
        </html>

        """
    }

    /// Opened with `?figure=<id>`, or with `?slides=<id>,<id>` for several, the page shows those cards
    /// as slides: one 16:9 element each, with the card's title, its picture and one Sources button in
    /// the bottom right corner (DESIGN.md, "Slides"). That is a card on a Canvas. A slide still being
    /// drawn carries `drawingMark`.
    static let script = #"""
    (async()=>{
      const query=new URLSearchParams(location.search),quiz=query.has('recall'),cards={};
      const slides=quiz?[]:(query.get('slides')||query.get('figure')||'').split(',').map(id=>document.getElementById(id)).filter(f=>f&&f.matches('main>figure'));
      if(slides.length){
        for(const f of slides)f.setAttribute('data-foreverlm-drawing','');
        for(const e of document.querySelectorAll('body>h1,main>figure'))if(!slides.includes(e))e.remove();
        const s=document.createElement('style');s.textContent=`body{padding:0}main{display:block}main>figure{position:relative;container-type:inline-size;width:100%;aspect-ratio:16/9;margin:0;padding:0;border-radius:0;background:var(--ground);overflow:hidden}
          figure:target{outline:0}figure>p{display:none}.slide{position:absolute;inset:0;display:flex;flex-direction:column;background:var(--ground)}.slide h2{margin:0;padding:2.6cqw 4cqw .6cqw;font-size:2.9cqw;line-height:1.15;font-weight:650;text-wrap:balance}
          .paper{background:#fff;color:#172f3e;color-scheme:light}.slide .art{flex:1;min-height:0;padding:0 1cqw 1.4cqw}figure .art svg,figure .art img{display:block;width:100%;height:100%;object-fit:contain}
          .sources{position:absolute;right:1.4cqw;bottom:1.2cqw;font-size:max(1.35cqw,9px)}.sources button{font:inherit;color:inherit;background:transparent;border:0;border-radius:.6cqw;padding:.5cqw .8cqw;opacity:.75;cursor:pointer}.sources button:focus-visible{outline:2px solid}
          .sources div{position:absolute;right:0;bottom:100%;width:max-content;max-width:42cqw;padding:1cqw 1.3cqw;border-radius:1cqw;background:#fff;color:#172f3e;box-shadow:0 .4cqw 2cqw #0004}.sources a{display:block;color:inherit;padding:.4cqw 0}.sources div[hidden]{display:none}`;
        document.head.append(s)}
      try{
      const story=await (await fetch('story.json')).json();
      (function walk(list){for(const c of list){cards[c.id]=c;for(const r of c.rows||[])walk(r.cards)}})(story.cards);
      for(const file of story.drawings||[])await new Promise(done=>{const s=document.createElement('script');s.src=file;s.onload=s.onerror=done;document.head.append(s)});
      const drawings=typeof DRAWINGS==='undefined'?{}:DRAWINGS;
      const picture=c=>{if(c.image){const i=new Image;i.src=c.image;i.alt=c.title;return i}
        const s=document.createElementNS('http://www.w3.org/2000/svg','svg'),d=drawings[c.drawing],live=typeof d==='function'?d:d?.live,v={v:d?.start??0};
        s.setAttribute('viewBox',d?.box||'0 0 400 260');s.setAttribute('role','img');s.setAttribute('aria-label',c.title);
        try{d?.init?.(v);s.innerHTML=(d?.still?.()||'')+(live?live(2.6,.05,v):'')}catch{}return s};
      const make=(tag,name,...inside)=>{const e=document.createElement(tag);if(name)e.className=name;e.append(...inside);return e};
      function sources(c){
        const [,key,query]=/^([^?]+)(?:\?(.*))?$/s.exec(c.source||'')||[],from=story.sources?.[key],list=[];
        if(from){const [k,...v]=(query||'').split('=');list.push([from.name,'https://foreverlm.com/open/source/'+encodeURIComponent(from.id)+(query?'?'+k+'='+encodeURIComponent(v.join('=')):'')])}
        for(const l of c.links||[])if(/^https:/.test(l.url))list.push([l.title,l.url]);
        if(!list.length)return '';
        const open=make('button','','Sources'),box=make('div','',...list.map(([name,url])=>Object.assign(make('a','',name),{href:url,target:'_blank',rel:'noopener'})));
        const show=on=>{box.hidden=!on;open.setAttribute('aria-expanded',on)};open.type='button';show(false);
        open.onclick=()=>show(box.hidden);
        addEventListener('click',e=>{if(!open.contains(e.target)&&!box.contains(e.target))show(false)});addEventListener('keydown',e=>{if(e.key==='Escape')show(false)});
        return make('div','sources',open,box)}
      if(slides.length){
        document.documentElement.style.setProperty('--ground',story.ground||'#1b2a4a');
        await Promise.all(slides.map(async f=>{const c=cards[f.id];if(!c)return;
          const art=picture(c),[,,w,h]=(drawings[c.drawing]?.box||'0 0 400 260').split(/[\s,]+/).map(Number);
          // A picture out of a source, and a drawing made as a slide, are on white.
          f.replaceChildren(make('div',c.image||Math.abs(w/h-16/9)<.02?'slide paper':'slide',make('h2','',c.title),make('div','art',art),sources(c)));
          const files=art.tagName==='IMG'?[art.src]:[...new Set([...art.querySelectorAll('image')].map(i=>i.getAttribute('href')))];
          await Promise.all(files.map(file=>{const i=new Image;i.src=file;return i.decode().catch(()=>{})}));f.removeAttribute('data-foreverlm-drawing')}));
        document.body.style.background=getComputedStyle(slides[0].firstElementChild).backgroundColor;
        return}
      // A book is hundreds of drawings: each is drawn when it is scrolled to, and a quiz's at once.
      const near=new IntersectionObserver(seen=>{for(const e of seen)if(e.isIntersecting){near.unobserve(e.target);e.target.prepend(picture(cards[e.target.id]))}},{rootMargin:'600px'});
      for(const f of document.querySelectorAll('figure')){if(!cards[f.id])continue;if(!quiz)near.observe(f);else if(f.hasAttribute('data-recall'))f.prepend(picture(cards[f.id]));else f.remove()}
      if(location.hash)document.getElementById(location.hash.slice(1))?.scrollIntoView();
      }finally{for(const f of slides)f.removeAttribute('data-foreverlm-drawing')}
    })();
    """#
}

/// A concept card that is one web page with many cards of its own: it has its own rows and map,
/// and reads the arrow keys to go through them, so the app gives it both. Such a page says so in
/// its head: `<meta name="foreverlm-keys" content="arrows">`. The decks made before that was
/// asked for are known by the parts their kit gives every one of them.
enum ConceptDeck {
    static func isDeck(html: String) -> Bool {
        if html.range(of: #"<meta\s[^>]*name=["']?foreverlm-keys["'\s][^>]*arrows"#, options: [.regularExpression, .caseInsensitive]) != nil { return true }
        return ["map-open", "tree", "next"].allSatisfy { html.contains("id=\"\($0)\"") }
    }

    /// Whether the page among a card's files is one.
    static func isDeck(in directory: URL) async -> Bool {
        await Task.detached(priority: .userInitiated) {
            guard let data = try? Data(contentsOf: directory.appendingPathComponent("index.html")) else { return false }
            return isDeck(html: String(decoding: data, as: UTF8.self))
        }.value
    }

    /// The key as the page would hear it.
    static func press(_ key: String) -> String {
        "document.body?.dispatchEvent(new KeyboardEvent('keydown', {key: '\(key)', code: '\(key)', bubbles: true, cancelable: true}));0"
    }
}

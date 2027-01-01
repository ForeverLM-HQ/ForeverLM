---
name: foreverlm-explainer
description: Design and build a distill-style explainer in ForeverLM — a quiet page of prose whose every step has a figure, some of them interactive — and save it to the library with save_site, with its figures marked so Memory can ask for them later. Use when the user asks for an explainer, a visual walkthrough of how something works, a distill.pub-style or in-the-weeds page, a set of linked pages about several systems or companies, or a figure they can play with; and when they ask to iterate on such a page here and export it into ForeverLM.
---

# ForeverLM explainer site

An explainer is a page the learner reads once, slowly, to find out how something works: a single
column of prose where every step of the mechanism has a picture beside it, and the pictures that
hide a trade-off can be moved. It is a **Site** in the library — several HTML files, their styles
and their scripts — saved with `save_site`, served sandboxed and offline, and synced like the rest
of the library. Animations stay for a moving picture of one mechanism; a deck of cards to read
beside a source is a walkthrough (`foreverlm-walkthrough`), not this.

Write the page here, in the conversation, where the user can argue with it. Save it when it reads.

## Read before writing

1. **Find the sources.** `search_sources_keyword`, `search_sources_semantic` or `list_sources`, then
   `get_source_content` for the whole text of each one. For a paper, look at the figures that carry
   the argument with `inspect_paper_figure`. Never summarise a source you have only read about.
2. **Reuse the thinking that exists.** A long chat, a Doc or a report the user already has on the
   subject (`list_docs`, `read_doc`) is usually a better starting point than the papers alone,
   because it already says which questions they care about. Ask for it, or go and find it.
3. **Write the argument before a line of HTML.** Three to eight claims in teaching order, each one
   sentence the learner should be able to say back — plain words, about twenty, specific enough to
   be wrong. Those claims become the page's sections; one of them is usually the whole page's point.
4. **Then write the figure list.** One line per figure: *the sentence this picture makes the learner
   able to say*. A figure without such a sentence does not get drawn. This is the same rule as for
   animations: the teaching plan comes before the drawing.
5. **Read the learner's About you** (`get_app_settings`, `account.about_you`) and pitch it there.
   Otherwise write for someone bright, willing, and new to the field.

## The page

**Shape.** One prose column about 680px wide; figures break out wider than it. A sticky header with
the page's name and the other pages. Nothing else as chrome. When the subject has several parts —
four companies, five mechanisms — give each part its own page and open with a **map** page: the one
trick they share, the ways the word hides different things, and a table that keeps them apart. Close
every page with a strip of cards pointing at the next one.

**Teach it the way a good textbook does.** The rules from `foreverlm-walkthrough` hold here too, and
matter more, because nobody turns a card to be told they were lost:

- **Concrete first.** Begin an abstract claim from a case the learner can picture; name the general
  idea after it.
- **Parts before process.** Name the few parts and what each does before saying how they work.
- **Terms where they first matter.** Teach each term the argument needs, in plain words, in a
  sentence of its own, before the step that uses it. Mark them with one quiet weight (`em.term`), not
  a glossary at the end.
- **Translate, don't reword.** Never move a sentence of the source onto the page. Say what it means.
- **Say how it follows.** "So…", "That is why…", "But…" — a run of paragraphs should read as one
  explanation, not a list of true statements.
- **One or two new things a paragraph.** Leave out a name the page never uses again.

**Three devices that do most of the work** in a page about how something works:

- **Name the unit.** "What is one row of this table?" — the physical thing behind a single number.
  A learner who can say that can read the field's papers without being told what to think.
- **Say what it cannot answer.** A two-column table of what the method answers well and what it
  cannot answer at all teaches the method better than any list of results.
- **Put the claims on a ladder.** Technical → beats a baseline → survives another assay → changes
  function → helps a person. Each rung costs differently, and most work sits far below the top. Say
  which rung every number on the page belongs to.

## Figures

The figures are the page, so they get the care. Hand-written inline SVG for the static ones; a small
script drawing into an SVG already in the page for the interactive ones, so the page still reads when
no script runs.

- **One question a figure.** If two questions want answering, that is two figures.
- **The caption carries the claim.** Bold sentence saying what the figure means, then the
  qualification — what it does not show, where the number came from, what is still a proxy.
- **Interactive only where a trade-off or a formula is the lesson.** A slider earns its place when
  moving it makes something fail: the dose that wastes cells at one end and produces uninterpretable
  mixtures at the other; the threshold that keeps every real cell and half of them wrong. A control
  that only makes the picture bigger is a distraction.
- **The control must be able to break it.** Let the learner reach the setting that gives the wrong
  answer, and label it. That is the whole point of letting them touch it.
- **Numbers are real or marked.** Every figure's numbers come from the source, or the figure says
  `Illustrative` in its own caption and controls. Never invent a number silently, and never let a
  caption state a figure the widget does not compute — read what your own code prints before you
  write the sentence about it.
- **Mark provenance in the text.** Small flags earn their keep: `shown`, `not shown`,
  `company-authored`, `illustrative`. The learner should never have to guess whether a claim is a
  measurement, a company's preprint, or your drawing.

## Mark the figures for recall

ForeverLM draws nothing over a page. The page owns hiding and revealing; the app keeps the schedule.

- Every figure worth remembering carries a unique `id` and `data-recall="<the question it answers>"`.
- Something to see rather than recall (an animation, a simulation) carries a unique `id` and `data-canvas="<a short caption>"`: it becomes a card the learner can lay out on the Canvas, where it plays in place, and recall never asks about it.
  On the Canvas it is a slide, and one slide shows one thing: no tabs, named parts, steps or Next and Back that swap in other content; each part is a figure of its own.
  Slides of a deck are not an explainer page: make them with `save_slides`.
  Write the question as something to be said out loud — "Draw the three-link chain and say what the
  barcode is for" — not "What does Figure 1 show?".
- The page reads `?recall=<id>,<id>` from its own URL and hides exactly those figures behind their
  questions, with a button to show the figure and three buttons to self-grade.
- A grade is reported with
  `window.postMessage({foreverlmRecall: {figure: '<id>', grade: 'got'|'partly'|'missed'}}, '*')`,
  inside `try`/`catch` so the page still works outside the app.
- Give the page its own **Recall mode** button too, so the learner can test themselves whenever they
  like. Store nothing: the sandbox throws on storage, and the schedule is the app's job (Missed
  tomorrow, Partly a little later, Got it three days then longer, capped at a year).
- Memory's Review then lists the pages with figures due and opens them with those ids; `get_due_cards`
  returns the same as `figures_due`.

Keep the recall code in one small file (`js/recall.js`) that works off those attributes alone, so
every page of the site gets it by including one script.

## Check it before saving

Look at the page. An SVG that is one coordinate wrong is invisible in the source and obvious on
screen.

- Serve the folder in the Browser pane: a `.claude/launch.json` entry running
  `python3 -m http.server <port> --directory <folder>`, then `preview_start {name}`. Stop the server
  when you are done.
- Walk every page: no overlapping labels, no text outside its box, legends clear of the axis.
- Drive each interactive figure to both ends of its range and read what it says there.
- SVG traps: no HTML inside `<text>` (`<em>`, `<b>` and `<code>` do not render); `<text>` does not
  wrap, so every line is its own element; check a `viewBox` against the furthest thing you drew.
- Search the HTML for stray backslash escapes before saving — a page written through a shell can keep
  `—` as four characters.
- Read the captions against the widgets once more. A caption that disagrees with the figure beside it
  teaches the wrong thing with full confidence.

## Save it

`save_site` with a `title`, then either `folder` (a folder on this Mac that the app can read) or the
files inline as `files: [{path, content}]`. `index.html` at the root is required.

- **Links stay inside the site.** Relative paths only; nothing above the site's root.
- **Link the library's own sources** as `foreverlm://source/<source_id>`. The app finds them and draws
  its own banner card with their covers — never draw your own, and never hand-write anything under
  `foreverlm/`, which is regenerated on every save. A source the library holds is never named in
  plain words or linked by its PubMed, DOI, publisher, YouTube or podcast address: that opens a web
  page instead of the learner's own copy. Import a study the library lacks first
  (`import_paper_from_url`), then link it by its id.
- **Point into a source from the prose** with the web form,
  `https://foreverlm.com/open/source/<source_id>`, plus `figure=3` (or `2b`, `S1`) to open a paper at
  that figure outlined, `page=N`, `q=<words>` or `t=1:35`:
  `<a href="https://foreverlm.com/open/source/<source_id>?figure=3">Explore the figure in ForeverLM →</a>`.
  It opens the Mac app from the draft the user reads here (an artifact or a canvas, where a
  `foreverlm://` link does nothing) and from the saved site alike. Keep `foreverlm://source/<id>`
  for the standalone links that become banner cards.
- **A big site goes in several calls.** Create it with `index.html`, the stylesheet and the scripts,
  then republish the remaining pages a couple at a time: a save keeps every file it does not name, and
  tells you which ones it kept.
- **Changing one page later** means passing that page alone; `read_site_file` lists and reads what is
  stored. To change one part of a file (a shape, a label, a rule in the stylesheet), `edit_site_file`
  replaces that part alone, by its element id or its own text, and `restore_site_version` undoes it.
  For a wording fix found by the text as it reads on the page, `replace_site_text`.
- **"Change this" about an open site or animated slide:** call `get_app_context` first. It names the
  one open in ForeverLM, the part the user's pointer rests on and that part's source; change that
  part with `edit_site_file`. In a story made of cards (an animated slide with a `story.json`), the
  words, cards and rows are changed with `edit_card_story`, after `get_card_story`.
  A web page that has its own cards and reads the arrow keys itself says so in its head, with
  `<meta name="foreverlm-keys" content="arrows">`; the Mac app then leaves the keys to it.
- Tell the user the site's title and where it is (Library → Sites), and give them its two links from
  the result: `local_url` (`http://127.0.0.1:…/<site_id>/`) opens it live in any browser on their Mac,
  the in-app browser of Codex or ChatGPT included, and `open_url` opens it in ForeverLM. Say plainly
  which numbers are the sources' and which ones you drew.

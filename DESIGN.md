# DESIGN.md — ForeverLM design rules

Rules for what the learner sees, on every client (Mac, iPhone, web). The general UI rules (quiet chrome, the list head, hover washes) are under "UI design" in `AGENTS.md`; this file holds the rules about how content is drawn. Apple's Human Interface Guidelines, through the [apple-design skill](https://github.com/dickwu/apple-design-skill), cover the rest: contrast, text size, targets, labels, motion, wording. Where they differ, ForeverLM's rules win. Each rule carries its reason in one line.

## App addresses are never shown as text

- **A `foreverlm://…` address is never visible to the learner as plain text.** `foreverlm://source/<id>`, `foreverlm://doc/<id>`, `foreverlm://notebook/<id>` and any other in-app address are for links, drags and storage, not for reading. Wherever text that may hold one is shown (a card's notes or title, a chat reply, a Page, a quiz, a board card, a notification, a tooltip), it is rendered: a markdown link draws as its title, and a bare address draws as the thing it names (its title, a chip, a thumbnail), and a click opens it in the app. Why: an id hash is meaningless to a learner and makes the surface look broken.
- **Render first, edit on request.** A field whose text may carry links reads as rendered text and turns into an editable field only when the learner clicks to edit it. Drawing stored markdown straight into a `TextField` shows the raw `[title](foreverlm://source/…)`.
- **Use the app's renderers, not a new one.** Inline text goes through `AttributedString(markdown:options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))` in a `Text`, so the window's `openURL` (`BrowserWorkspace.handle`) routes the link; richer text goes through `ChatMarkdownView`, which turns a source link into its smart chip. If neither fits, extend them.
- **A link with no title is resolved, not printed.** When only a bare address is known, look up the item's title; if the item is missing, say so in words ("Missing source") rather than show the address.
- **An id is never shown either.** A UUID or `src_…` id in text the app shows, a model's above all, becomes the title of what it names, linked to where it opens (`ChatRecordIDLinks`, `ChatSourceIDCitations`); one nothing in the library has is left out. Why: "these kind of uuids should never show up" (product owner, 2026-12-28).

## Text never widens its container

- **Long content wraps or truncates inside the width it is given.** A long unbroken string (a URL, an address, a hash) must not push a card, column or row wider than its frame, where it spills under its neighbour. Give text that can hold one `.frame(minWidth: 0, maxWidth: .infinity)` and `.fixedSize(horizontal: false, vertical: true)`, and check a layout with such a string in it. Why: one long card's notes once widened the whole Board's To do column under In progress.

## Slides

These hold for every slide on a Canvas, whoever makes it. Assistants outside the app get them from `Prompts.slideRule`, through the MCP server instructions and `save_site`'s description; change both together.

- **A slide with several parts shows that on the slide.** Every part is named in a row of tabs, always visible, in the same place on every slide, with the open one marked. Why: a second part behind a small "Show example" link was not noticed as one.
- **Sources open in a small window in the bottom right corner.** One small button there opens it; a click outside it or Escape closes it. The slide's foot carries no citations. Why: sources are there when asked for, and the slide stays the slide.
- **Only the slide is drawn.** No title, subtitle, dot or caption under it on the Canvas, and no title, frame or color around the slides under it, at any moment of an edit. Why: the slide already says it.
- **Any slide can have a cover,** on its own, over a stack or under another slide: one picture, logo or few words that takes up almost the whole slide (a picture's empty edges are left out and its background goes on to the slide's edges), so it is seen from far out, and lies over it at every zoom, folded or open. One click takes it off, the right-click menu puts it back (nothing is added under the slide for it), and nobody but the learner decides that a slide gets one. Why: "sometimes I want to zoom out and see the bigger picture" and "just let me click to unmask the front slide"; "can also just be text?"; "almost the entire card with little whitespace; so i can see it when i zoom out far"; "any slide can have a cover" (product owner, 2026-12-29).
- **Every card on a canvas has the same right-click menu,** at every size and level, whether it is drawn as a picture or its page is playing. Why: "all those slides should have the same right click capabilities" (product owner, 2026-12-29).
- **Nothing appears on hover,** except the small movement of the stack at the bottom edge of a slide that has slides under it. Why: a popup nobody asked for gets in the way.
- **Plain titles, one thing at a time.** A title says what the slide shows, never a catchy phrase, over one sentence or short paragraph; more depth is a slide nested under it.
- **A story's cards are slides too** (product owner, 2026-12-29). Every card of a story (`story.json`) can go on a Canvas as it is, with the slides under it nested; the explainers made for new sources are stories of white 16:9 slides: one summary slide a source, deeper slides under it. None goes on a Canvas unless the learner puts it there. Why: one format to look at, arrange and review.
- **One look a deck.** A new slide reuses the deck's shared style and script files. Why: an assistant copies what it finds, so one odd slide becomes ten.

---
layout: doc
title: Learning with MCP
---

# Learning with AI

Once your sources are in Studio, you can use AI assistants to actively learn from them — either by [dragging sources into a chat](/drag-and-drop) or through a persistent [MCP connection](/setup-mcp). This page covers the main workflows: exploring sources, review, and Socratic dialogue.

## Exploring your sources

The simplest starting point: ask your AI assistant what you've been reading.

**Example prompts:**
- *"List my sources and give me an overview of what I've been reading lately."*
- *"Search my sources for anything related to attention mechanisms."*
- *"Read my latest paper and give me a one-paragraph summary."*
- *"Compare these two papers — what do they agree on, and where do they diverge?"*

On a Mac you can also have the assistant steer the ForeverLM window while you talk: *"open that deck at slide 5"*, *"next slide"*, *"play the talk from 12:34"*, *"show me Figure 2 of that paper"*, or *"quiz me on this deck"*. It sees which slide, moment or page each window shows, and changes your view only when you ask.

Ask about "the notebook I have open" and your AI uses `get_app_context`, which names the notebook in each ForeverLM window, frontmost first, and reads the frontmost one's sources. Or let it search with `search_sources_semantic` to find relevant sources by topic, or `search_sources_keyword` to sweep the library for every mention of an exact word.

### Links back into ForeverLM

A page your assistant makes for you — an artifact in Claude, a canvas in ChatGPT, a reply — can link straight into your library, such as **Explore the figure in ForeverLM →**. Clicking one opens the source in the Mac app's Reader. The link looks like this:

```
https://foreverlm.com/open/source/<source_id>?figure=3
```

| Add | To open |
| --- | --- |
| `figure=3` (or `2b`, `S1`, `Extended Data Fig. 1`) | a paper at that figure, outlined |
| `page=12` | a PDF at that page |
| `q=the proton gradient` | the source at that passage |
| `t=1:35` | a video or podcast at that moment |

Connected assistants write these links on their own. Clicked in a Mac app, such as the ChatGPT or Claude app or Mail, the link opens ForeverLM directly, without going through your browser. Clicked in a browser, it opens a page that hands the link to ForeverLM and then closes itself; your browser may ask once whether to open the app. Some chat apps open web links in a browser pane of their own. In the Claude app, turn off **Open links in built-in browser** in that pane's **⋯** menu, or Cmd-click the link, to go straight to ForeverLM; if the pane does open, its page opens ForeverLM for you, as long as ForeverLM is running. The same links work in sites and Docs saved in ForeverLM.

### Open a site in Codex or ChatGPT

A site in your library has an address on your Mac. Choose **Copy Link** in the site's menu and you get something like `http://127.0.0.1:8622/<site_id>/`. Paste it into the in-app browser of Codex or ChatGPT, or any browser on that Mac, and the site opens straight from your library. There is no second copy: change the site in ForeverLM and reload to see it. Paste the same link into a connected chat ("fix the chart on this site: …") and the assistant edits that site. The address works while ForeverLM is running, including when it is only in the menu bar.

To open a site in ForeverLM itself from a link, use `https://foreverlm.com/open/site/<site_id>`. What follows a `#` is handed to a concept card, so a web of cards can open at one card: `https://foreverlm.com/open/site/<animation_id>#11c3`.

### A story made of cards

A concept card can hold a whole story, up to a book, in many small cards: a row on top (a book's chapters, say), and under any card one or more rows that go deeper. ForeverLM on the Mac, iPhone and iPad shows it: the rows over the picture, one short text at a time, and a map of every card. Ask your assistant to make one ("turn this book into a story of cards") or to change one ("split the second card of chapter 3 in two", "move the figures under the card they belong to"). It reads the story with `get_card_story` and changes it with `edit_card_story`; "undo that" puts it back.

## Review sessions

The idea is simple: explain a concept from scratch, as if teaching it. If you can't explain it simply, you don't understand it yet.

ForeverLM's MCP tools support structured review sessions that track your understanding over time.

### Starting a session

Ask your AI assistant to quiz you:

- *"Start a review session on CRISPR-Cas9 mechanisms."*
- *"Test my understanding of transformer self-attention."*
- *"Quiz me on the paper I just read about partial reprogramming."*

The AI calls `start_review_session`, which searches your source library for relevant content and returns it as context. The AI then asks you to explain the concept.

### During the session

The AI asks questions, you explain, and the AI evaluates your understanding:

1. **You explain** the concept in your own words
2. **The AI evaluates** — checking for accuracy, depth, and whether you addressed mechanisms vs. just surface-level facts
3. **Follow-up probes** — the AI asks targeted questions about gaps or imprecise parts of your explanation
4. **Repeat** until the topic is thoroughly covered

The AI evaluates your answers directly in the chat.

### Ending a session

When you're done, the AI calls `end_review_session` with an overall score, summary, and exported chat transcript. You can review past sessions later with `get_review_sessions` and `get_review_session_transcript` to track your understanding progression.

### Example session

> **You:** Quiz me on oxidative phosphorylation.
>
> **AI:** *[starts a review session, loads your biochemistry sources]*
> Explain the chemiosmotic theory — how does the proton gradient drive ATP synthesis?
>
> **You:** So the electron transport chain pumps protons across the inner mitochondrial membrane, creating a gradient. Then ATP synthase uses that gradient to generate ATP.
>
> **AI:** Good start — you've got the high-level flow right. But let me probe deeper: *why* does the proton gradient specifically drive ATP synthase rotation? What's the physical mechanism that converts a concentration gradient into mechanical work?
>
> **You:** The protons flow through a channel in ATP synthase, and the flow causes a rotor subunit to spin. Each rotation mechanically changes the conformation of the catalytic sites, forcing ADP and phosphate together.
>
> **AI:** Excellent — you've nailed the rotary catalysis mechanism. Score: 0.9. One more: what happens to ATP production if you add an uncoupling agent like DNP?

## The daily card review, prepared for you

Your daily card review can be made ready before you sit down, by an assistant that runs on a schedule and spends its own allowance, not your ForeverLM key. In ChatGPT (or any assistant with scheduled tasks and the ForeverLM connector), create a daily task with this instruction:

> Prepare my ForeverLM card review: call `get_due_cards` and follow its `review_method` for a scheduled run.

Each morning the task goes through today's cards and gives every card that needs one a picture: the figure from the card's own source when there is one, otherwise a drawing made with the assistant's own image generation. The pictures are kept on the cards in ForeverLM. It asks nothing and records nothing, and it ends with a note saying what it prepared.

Then take the review wherever you like:

- **In that chat**: say "go". The assistant asks the cards one at a time, a picture first, and corrects a miss with narrower questions before it tells you.
- **In ForeverLM**: **Review cards** in Prof, or **Start Review** in Memory. The same cards wait there with the pictures the task gave them.
- **On your iPhone**: start the card review in Memory. Each card opens on its picture. The pictures arrive once your Mac has synced them, so let the task run a while before you leave.
- On iPhone, open the Home menu and tap **Review Cards** → **Start Review**. Let the library sync when you switch devices.

An answer counts once wherever you give it, so you can start in one place and finish in the other. Your Mac has to be on with ForeverLM open when the task runs: the figures come from the library on your Mac.

For extra practice with a particular picture, open its deck in **Slides** and choose **Review** → **Quiz**. Each **Missed**, **Partly** or **Got It** schedules that part of the picture separately. If iPhone shows **Grade not saved**, tap **Retry** before leaving the quiz. Those grades stay private even when you share the picture.

## Socratic dialogue

Beyond structured review sessions, you can have free-form Socratic dialogue with your AI about any source:

- *"I just read this paper on diffusion models. Challenge my understanding — ask me hard questions."*
- *"I think I understand how RLHF works, but test me. Don't go easy."*
- *"Play devil's advocate on the claims in this source about longevity interventions."*

The AI has full access to your source text, so it can cite specific passages, catch misunderstandings, and push you to think more precisely.

## Tips

- **Name the sources or the notebook.** A connected assistant searches your whole library unless you name a notebook or particular sources; ask about "the notebook I have open" and it reads that one.
- **Be specific about topics.** "Quiz me on attention" is less effective than "Quiz me on multi-head attention scaling and why we divide by sqrt(d_k)."
- **Don't just answer — explain.** Explaining works because it forces you to articulate mechanisms, not just recall facts.
- **Review past sessions.** Ask *"Show me my past review sessions on [topic]"* to see how your understanding has progressed.
- **Use across sources.** The best learning happens when you connect ideas: *"I've read papers on both CRISPR and base editing — quiz me on the differences in their mechanisms."*

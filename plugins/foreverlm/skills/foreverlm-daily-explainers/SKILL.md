---
name: foreverlm-daily-explainers
description: Make the day's concept cards (one idea as one picture) for what came into ForeverLM since yesterday, on this client's own model, and save them to the library, learning from the learner's thumbs and notes. Use it on a daily schedule, or when the user asks for concept cards or visual explainers of their new sources, of what they added yesterday, or for their morning explainers; when they ask to draw the cards in their Concept image prompts Doc; and when they ask you to take, do or pick up their concept card requests (changes they left in ForeverLM while offline).
---

# Daily concept cards

Every morning the learner wants the new sources in their library made visual first: a few concept
cards for each, every card one idea as one picture they take in and can then see in their head,
animated where something moves. A few words make the point: labels, a short headline, a few plain
words under each part, and the card's `description`, one or two sentences that ForeverLM shows
beside the picture. Never a wall of text. Each card carries a short quiz:
ForeverLM covers the parts the card marks, asks each part's question and uncovers it on a tap,
and schedules each part from the learner's grade. The learner sees the cards on Home and under
Concepts, one by one, picturing each from its title first, or as a Quiz. This client draws them, on its own model and
the learner's own plan, not ForeverLM's AI credit. ForeverLM keeps them, lists them in Prof's
morning, and asks the learner for a thumb on each. The thumbs, notes and asked-for changes come
back to the next run, which keeps the learner's taste up to date.

1. Call `get_mcp_status`. The explainers are read from and saved to the learner's Mac. If the Mac
   is not reachable, say so and stop.
2. Call `get_explainer_digest`. Follow its `instructions` for the whole run. They come from the app,
   so every client makes the explainers the same way.
   When `change_requests` is not empty, take those first, the oldest first, whether or not there
   are new sources: each is a change the learner asked for on their cards while no assistant could
   take it, in their words, with the cards it is about (a link
   `https://foreverlm.com/open/site/<animation_id>` in the text names a card, and every site and
   animation tool takes the link as given). Make the change with `edit_site_file` or
   `save_animation`, passing their words as `change_note` (a change to the order of a source's
   cards is `reorder_concept_cards`; grouping cards, or putting cards from several sources in the
   order to learn them in, is `save_concept_set`, one set per theme, never a Page of links to
   cards), then call `finish_concept_request` with
   the `request_id` and a sentence on what you changed. A request you cannot make stays waiting;
   say why when you finish.
3. Read `taste` and `feedback` before drawing anything. The taste is what the learner said they
   like, and it outranks everything else, these steps included.
4. For each source whose `needs_explainer` is true, read it, pick its ideas, draw each, mark its 2–5
   quiz parts (an id and `data-recall` question on each, or `picture_parts` for a lone picture) and
   save it with `save_animation`, its `description` and its `quiz_intro`, as the instructions say. Save a
   source's cards in the order they explain it: that is the order Concepts lists and reviews them in.
   Never call ForeverLM's paid generation tools for this.
   Link the cards whose ideas work together with `save_animation`'s `links` (builds on, leads to,
   works with, close-up of), to each other and to earlier cards `list_animations` lists, so the
   learner can walk from card to card.
5. When there is feedback the taste has not taken in yet (`unfolded_feedback` above zero), rewrite
   the taste with `set_memory_review_settings` `explainer_taste`.
6. End with a short list of what you made, linked as the instructions show.

Give every part of a card that carries meaning its own `id`, and show a control's state in the
markup (`aria-selected`, `aria-pressed`, real inputs), so a part can be pointed at and changed alone
and the card can come back where the learner left it.

## Cards from the learner's prompt bank

The learner keeps concept cards still to be drawn as written prompts in a ForeverLM Doc titled
**Concept image prompts** (find it with `list_docs`; read it in parts with `read_doc`'s `start` and
`length`). Each card there has its idea, sources, picture prompt and quiz. When the learner asks
you to draw cards from it, follow the instructions at the top of that Doc: one picture per card on
your own model, saved with `save_animation` as a lone picture file with the card's `sources`,
`description`, `quiz_intro`, `picture_parts` and `links` (the card's **Links:** line, by title),
skipping a card whose title is already under Concepts. Draw from it only when asked, not on the
daily run.

The learner also draws new cards from old ones in the app: on an open card they circle a part and
say what to show, and ForeverLM draws the new card on their chat model, linked to the old one as
its close-up. Leave those cards to the app.

When the learner reacts to an explainer in a chat, record it with `rate_explainer`. When they ask
for a change, typed or out loud, call `get_app_context` if they say "this" without naming it: it
gives the card open in ForeverLM, the part their pointer rests on and that part's source. Make the
change with `edit_site_file`, passing their words as `change_note`; the open card redraws in place.
`restore_site_version` undoes it. Use `save_animation` only for a new file or a whole rewrite.

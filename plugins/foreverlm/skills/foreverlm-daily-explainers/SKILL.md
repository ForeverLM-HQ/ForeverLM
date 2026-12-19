---
name: foreverlm-daily-explainers
description: Make the day's concept cards (one idea as one picture) for what came into ForeverLM since yesterday, on this client's own model, and save them to the library, learning from the learner's thumbs and notes. Use it on a daily schedule, or when the user asks for concept cards or visual explainers of their new sources, of what they added yesterday, or for their morning explainers.
---

# Daily concept cards

Every morning the learner wants the new sources in their library made visual first: a few concept
cards for each, every card one idea as one picture they take in and can then see in their head,
animated where something moves, with words only as labels. Each card carries a short quiz:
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
3. Read `taste` and `feedback` before drawing anything. The taste is what the learner said they
   like, and it outranks everything else, these steps included.
4. For each source whose `needs_explainer` is true, read it, pick its ideas, draw each, mark its 2–5
   quiz parts (an id and `data-recall` question on each, or `picture_parts` for a lone picture) and
   save it with `save_animation` and its `quiz_intro`, as the instructions say. Never call ForeverLM's paid generation tools for this.
5. When there is feedback the taste has not taken in yet (`unfolded_feedback` above zero), rewrite
   the taste with `set_memory_review_settings` `explainer_taste`.
6. End with a short list of what you made, linked as the instructions show.

Give every part of a card that carries meaning its own `id`, and show a control's state in the
markup (`aria-selected`, `aria-pressed`, real inputs), so a part can be pointed at and changed alone
and the card can come back where the learner left it.

When the learner reacts to an explainer in a chat, record it with `rate_explainer`. When they ask
for a change, typed or out loud, call `get_app_context` if they say "this" without naming it: it
gives the card open in ForeverLM, the part their pointer rests on and that part's source. Make the
change with `edit_site_file`, passing their words as `change_note`; the open card redraws in place.
`restore_site_version` undoes it. Use `save_animation` only for a new file or a whole rewrite.

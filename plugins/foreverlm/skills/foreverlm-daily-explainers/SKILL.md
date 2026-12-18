---
name: foreverlm-daily-explainers
description: Make the day's visual explainers for what came into ForeverLM since yesterday, on this client's own model, and save them to the library, learning from the learner's thumbs and notes. Use it on a daily schedule, or when the user asks for visual explainers of their new sources, of what they added yesterday, or for their morning explainers.
---

# Daily visual explainers

Every morning the learner wants a visual explainer for each new source in their library: mostly
figures, animated where something moves, little text. This client draws them, on its own model and
the learner's own plan, not ForeverLM's AI credit. ForeverLM keeps them, lists them in Prof's
morning, and asks the learner for a thumb on each. The thumbs, notes and asked-for changes come
back to the next run, which keeps the learner's taste up to date.

1. Call `get_mcp_status`. The explainers are read from and saved to the learner's Mac. If the Mac
   is not reachable, say so and stop.
2. Call `get_explainer_digest`. Follow its `instructions` for the whole run. They come from the app,
   so every client makes the explainers the same way.
3. Read `taste` and `feedback` before drawing anything. The taste is what the learner said they
   like, and it outranks everything else, these steps included.
4. For each source whose `needs_explainer` is true, read it, plan it, draw it and save it with
   `save_animation`, as the instructions say. Never call ForeverLM's paid generation tools for this.
5. When there is feedback the taste has not taken in yet (`unfolded_feedback` above zero), rewrite
   the taste with `set_memory_review_settings` `explainer_taste`.
6. End with a short list of what you made, linked as the instructions show.

When the learner reacts to an explainer in a chat, record it with `rate_explainer`. When they ask
for a change, make it with `save_animation`, passing their words as `change_note`.

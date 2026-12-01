const comparisonRows = [
  "Population",
  "Task",
  "Comparison",
  "Outcome",
  "When measured",
];
const readingPair = [
  {
    title: "Concept mapping study · 2011",
    quote:
      "Study summary — Learners studied a science passage. Retrieval practice led to greater later learning than constructing a concept map with the text available.",
    url: "https://doi.org/10.1126/science.1199327",
  },
  {
    title: "Retrieval-based concept mapping · 2014",
    quote:
      "Study summary — Learners recalled ideas as paragraphs or as concept maps. Both retrieval formats outperformed additional study on a one-week test, with no reliable difference between the two formats.",
    url: "https://doi.org/10.1037/a0035934",
  },
];
const unresolvedPair = [
  {
    title: "Orchard trial A · illustrative",
    quote:
      "In a randomized planting trial, shaded saplings grew taller after six weeks than saplings in full sun. The summary gives the direction but omits uncertainty and watering records.",
  },
  {
    title: "Orchard trial B · illustrative",
    quote:
      "A second randomized trial used the same species, nominal shade level and six-week endpoint. Saplings in full sun grew taller. The summary also omits uncertainty and watering records.",
  },
];
const evidence = {
  initial: () => ({
    left: readingPair[0],
    right: readingPair[1],
    example: "reading",
    first: "",
    prior: null,
    judgment: "",
    revision: "",
    future: "",
    history: [],
  }),
  view() {
    const s = data();
    const side = (key, name) =>
      `<section class="card"><div class="row"><h3>${name}</h3>${libraryButton("Choose passage", key)}</div>${citation(s[key])}</section>`;
    const table = `<div class="table-wrap"><table><thead><tr><th>Condition</th><th>First source</th><th>Second source</th></tr></thead><tbody>${comparisonRows.map((name, i) => `<tr><th>${name}</th>${["a", "b"].map((col) => `<td><textarea aria-label="${name}, ${col === "a" ? "first" : "second"} source" data-field="cell${i}${col}" placeholder="Unknown">${esc(s["cell" + i + col] || "")}</textarea></td>`).join("")}</tr>`).join("")}</tbody></table></div>`;
    return `<p class="lead">Decide whether two findings disagree. Which condition would change your answer?</p><div class="pair">${side("left", "First source")}${side("right", "Second source")}</div>
        ${
          s.prior === null
            ? `${field("Your initial judgment", "first")}${btn("Compare conditions", "align", true)}`
            : `<div class="box"><strong>Your initial judgment</strong><p>${esc(s.prior)}</p></div>${table}
        ${s.example ? `<details><summary>Check the study conditions</summary><p>${s.example === "reading" ? "The first study compared retrieval with an open-text map. The second varied access to the text and the form of the answer. Both measured subsequent learning." : "Both summaries report the same nominal population, comparison and endpoint. Neither reports uncertainty or whether exposure and watering were comparable."}</p></details>` : ""}
        <label class="field">How do the findings fit?<select id="judgment">${["", "Compatible under different conditions", "Still in tension", "Evidence is insufficient", "Support the same conclusion"].map((v) => `<option value="${v}" ${v === s.judgment ? "selected" : ""}>${v || "Choose a judgment"}</option>`).join("")}</select></label>${field("Which detail is decisive?", "revision")}${field("What further evidence would change your mind?", "future")}${btn("Keep revised judgment", "revise", true)}`
        }
        ${s.history.length ? `<div class="box"><h3>Judgment history</h3>${s.history.map((record) => `<p><strong>${esc(record.judgment)}</strong> · ${esc(record.revision)}</p>${record.future ? `<p class="minor">Next evidence · ${esc(record.future)}</p>` : ""}`).join("")}</div>` : ""}
        <div class="buttons">${btn("Try the reading studies", "reading")}${btn("Try an unresolved pair", "orchard")}</div>`;
  },
  input(el) {
    if (el.id === "judgment") {
      data().judgment = el.value;
      void persist();
    }
  },
  attach(s, slot, ref) {
    const pair = {
      left: s.example ? null : s.left,
      right: s.example ? null : s.right,
      [slot]: ref,
    };
    Object.keys(s).forEach((k) => delete s[k]);
    Object.assign(s, this.initial(), pair, { example: "" });
  },
  act(act) {
    const s = data();
    if (act === "align" && (!s.left || !s.right)) {
      notify("Choose both sources first.");
      return;
    }
    if (act === "align" && !s.first.trim()) {
      notify("Write your provisional answer before aligning the studies.");
      return;
    }
    if (act === "revise" && (!s.judgment || !s.revision.trim())) {
      notify("Choose a judgment and name the decisive evidence.");
      return;
    }
    change((state) => {
      if (act === "align") state.prior = state.first.trim();
      if (act === "revise")
        state.history.push({
          judgment: state.judgment,
          revision: state.revision,
          future: state.future,
        });
      if (act === "reading" || act === "orchard") {
        Object.keys(state).forEach((k) => delete state[k]);
        const pair = act === "reading" ? readingPair : unresolvedPair;
        Object.assign(state, this.initial(), {
          left: pair[0],
          right: pair[1],
          example: act,
        });
      }
    });
  },
};

const tankCase = {
  title: "Water in a tank",
  quote:
    "A tank receives 20 litres each minute and drains 8. The inflow drops to 12 litres a minute.",
};
const accountCase = {
  title: "Money in an account",
  quote:
    "Deposits drop from $20 to $12 per day. Withdrawals continue at $8 per day.",
};
const queueCase = {
  title: "A queue at a station",
  quote:
    "Arrivals slow from 18 to 10 people per minute. The counter still serves 7 per minute. What happens to the queue, and why?",
};
function casePicture(tank) {
  const ink = "#276a57",
    line = "#73897f";
  const picture = tank
    ? `<path d="M75 33v50q0 6 6 6h132q6 0 6-6V33" fill="none" stroke="${line}" stroke-width="4"/><path d="M80 62q17-5 34 0t34 0t34 0t31 0v22H80z" fill="#84bfa6"/><path d="M23 24h77v27m-7-8 7 8 7-8m107 26h45m-7-7 8 7-8 7" fill="none" stroke="${ink}" stroke-width="3"/>`
    : `<rect x="59" y="19" width="177" height="69" rx="6" fill="#f6f7f0" stroke="${line}" stroke-width="2"/><path d="M80 47h33m-17-14v28m60-14h33" stroke="${ink}" stroke-width="4"/><path d="M76 70h132" stroke="${line}"/>`;
  return `<svg class="chart" viewBox="0 0 280 104" role="img" aria-label="${tank ? "Inflow and drain of a water tank" : "Deposits and withdrawals in an account"}">${picture}</svg>`;
}
const transfer = {
  initial: () => ({
    left: tankCase,
    right: accountCase,
    third: queueCase,
    example: true,
    mapping: "",
    principle: "",
    answer: "",
    stage: 0,
    customQuestion: "",
    due: null,
    previous: "",
  }),
  view() {
    const s = data(),
      isBuiltIn = (key) => s[key] && !s[key].id;
    const side = (key, label) =>
      `<div class="card"><div class="row"><h3>${label}</h3>${libraryButton("Choose case", key)}</div>${isBuiltIn(key) ? casePicture(key === "left") : ""}${citation(s[key])}</div>`;
    if (s.stage === 0)
      return `<p class="lead">Compare the roles in two examples, then use the same idea on a third.</p><div class="pair">${side("left", "First case")}${side("right", "Second case")}</div>${field("Which parts play the same role?", "mapping")}${field("What rule carries from one to the other?", "principle")}
            ${!s.example ? field("New case or question to try", "customQuestion", { placeholder: "Describe a different situation where the rule might apply." }) : ""}<div class="buttons">${btn("Try a new case", "challenge", true)}${libraryButton("Choose a third case", "third")}${s.example ? "" : btn("Use stock-and-flow example", "sample")}</div>`;
    return `<p class="lead">Apply your rule to a fresh case without the earlier examples in view.</p><div class="box">${citation(s.third)}${!s.example ? `<p>${esc(s.customQuestion || "What would your rule predict here, and why?")}</p>` : ""}${field("Your answer and reasoning", "answer")}${s.stage === 1 ? btn("Compare reasoning", "check", true) : `<div class="feedback"><strong>Your original rule</strong><p>${esc(s.principle)}</p>${s.example ? `<p>The queue still grows by 3 people per minute. The sign of arrivals minus departures determines whether it grows. Falling arrivals alone cannot tell you that.</p>` : `<p>Check the rule against the new case. Which assumption holds, and which part of the case could break it?</p>`}</div>`}</div>
            ${s.stage === 2 ? `<div class="buttons">${btn("Revisit in one week", "later")}${btn("Practice again now", "practice")}</div>${s.due ? `<p class="feedback">${new Date(s.due) <= new Date() ? "Ready to revisit" : "Revisit on " + esc(new Date(s.due).toLocaleDateString())}. Your previous explanation is kept for comparison.</p>` : ""}` : ""}
            ${s.previous && s.stage === 2 ? `<details><summary>Previous explanation</summary><p>${esc(s.previous)}</p></details>` : ""}<div class="buttons">${btn("Back to the comparison", "back")}</div>`;
  },
  attach(s, slot, ref) {
    if (s.example && slot !== "third")
      s[slot === "left" ? "right" : "left"] = null;
    Object.assign(s, {
      [slot]: ref,
      example: false,
      stage: 0,
      answer: "",
      due: null,
      previous: "",
    });
    if (slot !== "third") {
      if (!s.third?.id) s.third = null;
      s.mapping = "";
      s.principle = "";
    }
  },
  act(act) {
    const s = data();
    if (act === "challenge" && (!s.left || !s.right)) {
      notify("Choose two cases to compare first.");
      return;
    }
    if (act === "challenge" && !s.third && !s.customQuestion.trim()) {
      notify("Choose a third source or describe a new case first.");
      return;
    }
    if (act === "challenge" && (!s.principle.trim() || !s.mapping.trim())) {
      notify("Map the roles and write the shared rule first.");
      return;
    }
    if (act === "check" && !s.answer.trim()) {
      notify("Try the new case in your own words.");
      return;
    }
    change((state) => {
      if (act === "sample") Object.assign(state, this.initial());
      if (act === "challenge") state.stage = 1;
      if (act === "check") state.stage = 2;
      if (act === "back") state.stage = 0;
      if (act === "later") {
        const date = new Date();
        date.setDate(date.getDate() + 7);
        state.due = date.toISOString();
        state.previous = state.answer;
      }
      if (act === "practice") {
        state.previous = state.answer;
        state.answer = "";
        state.due = null;
        state.stage = 1;
      }
    });
  },
};

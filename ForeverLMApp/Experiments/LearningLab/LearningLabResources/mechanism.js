const pumpParts = [
  "Piston rises",
  "Barrel pressure",
  "Inlet valve",
  "Outside air",
];
function diagram(parts, edges, positions) {
  const W = 640,
    H = 230,
    n = parts.length;
  const nodes = parts.map((label, i) => ({
    label,
    x: positions[i]?.x ?? 115 + (i % 2) * 410,
    y: positions[i]?.y ?? 42 + Math.floor(i / 2) * 76,
  }));
  const height = Math.max(H, Math.ceil(n / 2) * 76 + 10);
  const lines = edges
    .map((edge) => {
      const a = nodes[edge.from],
        b = nodes[edge.to];
      if (!a || !b) return "";
      const dx = b.x - a.x,
        dy = b.y - a.y;
      const inset = Math.min(
        0.46,
        dx === 0 ? 1e4 : 92 / Math.abs(dx),
        dy === 0 ? 1e4 : 20 / Math.abs(dy),
      );
      const x1 = a.x + dx * inset,
        y1 = a.y + dy * inset,
        x2 = b.x - dx * inset,
        y2 = b.y - dy * inset;
      return `<line x1="${x1}" y1="${y1}" x2="${x2}" y2="${y2}" stroke="var(--accent)" stroke-width="2" marker-end="url(#end)"/><text x="${(x1 + x2) / 2 + 5}" y="${(y1 + y2) / 2 - 5}" font-size="12" stroke="var(--panel)" stroke-width="4" paint-order="stroke">${esc(edge.verb.slice(0, 24))}</text>`;
    })
    .join("");
  return `<svg class="diagram" viewBox="0 0 ${W} ${height}" role="img" aria-label="Mechanism with ${n} parts and ${edges.length} arrows"><defs><marker id="end" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="6" markerHeight="6" orient="auto"><path d="M0 0L10 5L0 10" fill="var(--accent)"/></marker></defs>${lines}${nodes.map((p, i) => `<g data-node="${i}"><rect x="${p.x - 90}" y="${p.y - 18}" width="180" height="36" rx="9" fill="var(--tint)" stroke="var(--line)"/><text x="${p.x}" y="${p.y + 5}" text-anchor="middle" font-size="14"><title>${esc(p.label)}</title>${esc(p.label.length > 23 ? p.label.slice(0, 22) + "…" : p.label)}</text></g>`).join("")}</svg>`;
}
const mechanism = {
  initial: () => ({
    parts: pumpParts,
    edges: [],
    positions: {},
    ref: null,
    setup: false,
    shown: false,
    focus: "Why does air enter a bicycle pump on the upstroke?",
    terms: "",
    verb: "",
    explain: "",
    reflection: "",
    from: 0,
    to: 1,
  }),
  view() {
    const s = data(),
      options = (selected) =>
        s.parts
          .map(
            (p, i) =>
              `<option value="${i}" ${i === selected ? "selected" : ""}>${esc(p)}</option>`,
          )
          .join("");
    if (s.setup)
      return `<p class="lead">Choose the parts of the mechanism. The source folds away while you rebuild it.</p><div class="box">${s.ref ? citation(s.ref) : ""}${field("Focus question", "focus", { single: true })}${field("Parts, one per line (2–8)", "terms")}${btn("Start reconstruction", "start", true)} ${btn("Use pump example", "sample")}</div>`;
    return `<p class="lead">Arrange the parts, connect them from memory and name what each arrow means.</p><div class="box"><div class="row"><h3>${esc(s.focus)}</h3>${libraryButton("Use a library passage", "mechanism")}</div><div id="board">${diagram(s.parts, s.edges, s.positions)}</div>
        ${s.edges.map((e, i) => `<div class="connection"><span class="pill">${esc(s.parts[e.from])}</span><span class="rel">${esc(e.verb)} →</span><span class="pill">${esc(s.parts[e.to])}</span><button data-act="remove" data-index="${i}" aria-label="Remove arrow ${i + 1}">Remove</button></div>`).join("")}
        ${!s.shown ? `<div class="pair"><label class="field">From<select id="edge-from">${options(s.from)}</select></label><label class="field">To<select id="edge-to">${options(s.to)}</select></label></div>${field("Relationship", "verb", { single: true, placeholder: "e.g. lowers, opens, moves into" })}${btn("Add arrow", "add")}` : ""}
        ${field("Explain the mechanism", "explain")}<div class="buttons">${btn(s.shown ? "Rebuild again" : "Compare with source", s.shown ? "again" : "check", true)}${s.ref ? btn("Edit parts", "setup") : ""}</div>
        ${s.shown ? `<div class="feedback">${s.ref ? citation(s.ref) : `The rising piston increases the barrel volume. Pressure inside falls below outside pressure, so the inlet valve opens and air enters. Which of your arrows explains the pressure difference?`}</div>${field("Which connection would you revise?", "reflection")}` : ""}</div>`;
  },
  input(el) {
    if (el.id === "edge-from" || el.id === "edge-to") {
      data()[el.id === "edge-from" ? "from" : "to"] = Number(el.value);
      void persist();
    }
  },
  mount() {
    const board = $("#board"),
      state = data();
    if (!board || state.shown) return;
    let index = null;
    board.onpointerdown = (event) => {
      const node = event.target.closest("[data-node]");
      if (!node || !event.isPrimary || event.button !== 0) return;
      index = Number(node.dataset.node);
      board.setPointerCapture(event.pointerId);
    };
    board.onpointermove = (event) => {
      if (index === null || !event.isPrimary) return;
      const svg = board.querySelector("svg");
      const p = new DOMPoint(event.clientX, event.clientY).matrixTransform(
        svg.getScreenCTM().inverse(),
      );
      const bounds = svg.viewBox.baseVal;
      state.positions[index] = {
        x: Math.max(91, Math.min(bounds.width - 91, p.x)),
        y: Math.max(19, Math.min(bounds.height - 19, p.y)),
      };
      board.innerHTML = diagram(state.parts, state.edges, state.positions);
    };
    board.onpointerup = board.onpointercancel = () => {
      if (index !== null) void persist();
      index = null;
    };
  },
  attach(s, slot, ref) {
    Object.assign(s, this.initial(), {
      ref,
      setup: true,
      focus: "",
      terms: "",
    });
  },
  act(act, target) {
    const s = data();
    if (act === "add" && (!s.verb.trim() || s.from === s.to)) {
      notify("Choose two different parts and name their relationship.");
      return;
    }
    if (act === "check" && !s.edges.length && !s.explain.trim()) {
      notify("Add an arrow or explain the mechanism first.");
      return;
    }
    const parts = [
      ...new Set(
        s.terms
          .split("\n")
          .map((x) => x.trim())
          .filter(Boolean),
      ),
    ];
    if (
      act === "start" &&
      (parts.length < 2 || parts.length > 8 || !s.focus.trim())
    ) {
      notify("Enter a focus question and two to eight distinct parts.");
      return;
    }
    change((state) => {
      if (act === "add") {
        state.edges.push({
          from: state.from,
          to: state.to,
          verb: state.verb.trim(),
        });
        state.verb = "";
      }
      if (act === "remove") state.edges.splice(Number(target.dataset.index), 1);
      if (act === "check") state.shown = true;
      if (act === "again")
        Object.assign(state, {
          edges: [],
          shown: false,
          explain: "",
          reflection: "",
        });
      if (act === "setup") {
        state.terms = state.parts.join("\n");
        state.setup = true;
      }
      if (act === "start")
        Object.assign(state, {
          parts,
          positions: {},
          setup: false,
          edges: [],
          shown: false,
          from: 0,
          to: 1,
          explain: "",
          reflection: "",
        });
      if (act === "sample") Object.assign(state, this.initial());
    });
  },
};

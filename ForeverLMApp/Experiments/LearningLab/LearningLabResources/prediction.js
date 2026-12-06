const pictureCache = new Map();
function pictureKey(ref) {
  return JSON.stringify([ref.id, ref.figure || "", ref.page]);
}
function rememberPicture(ref, image) {
  pictureCache.set(pictureKey(ref), image);
  if (pictureCache.size > 4)
    pictureCache.delete(pictureCache.keys().next().value);
}
const studyChart = (revealed) => {
  const X = [142, 405, 665],
    y = (value) => 192 - value * 1.55;
  const line = (values, color, dashed) =>
    `<polyline points="${values.map((v, i) => `${X[i]},${y(v)}`).join(" ")}" fill="none" stroke="${color}" stroke-width="3" ${dashed ? 'stroke-dasharray="7 4"' : ""}/>${values.map((v, i) => `<circle cx="${X[i]}" cy="${y(v)}" r="4" fill="${color}"/>`).join("")}`;
  return `<svg class="base" viewBox="0 0 760 230" role="img" aria-label="Percent of ideas recalled after five minutes, two days, or one week"><rect width="760" height="230" fill="#fff"/><g font-family="system-ui" font-size="13" fill="#35443e"><text x="12" y="19">Ideas recalled (%)</text>${[0, 25, 50, 75, 100].map((v) => `<line x1="65" x2="715" y1="${y(v)}" y2="${y(v)}" stroke="#d7dfda"/><text x="33" y="${y(v) + 4}">${v}</text>`).join("")}${["5 minutes", "2 days", "1 week"].map((v, i) => `<text text-anchor="middle" x="${X[i]}" y="215">${v}</text>`).join("")}</g>${line(revealed ? [81, 54, 42] : [81], "#15745c", false)}${line(revealed ? [75, 68, 56] : [75], "#a64626", true)}</svg>`;
};
const prediction = {
  initial: () => ({
    ref: null,
    strokes: [],
    mask: [0.3, 0.08, 0.66, 0.78],
    revealed: false,
    mode: "draw",
    written: "",
    reflection: "",
  }),
  view() {
    const s = data(),
      ref = s.ref,
      img = ref && pictureCache.get(pictureKey(ref));
    const position = s.mask;
    const mask =
      ref && !s.revealed
        ? `<rect x="${position[0] * 1000}" y="${position[1] * 1000}" width="${position[2] * 1000}" height="${position[3] * 1000}" fill="#e8ece9"/>`
        : "";
    const strokes = s.strokes
      .map((points) => prediction.stroke(points))
      .join("");
    const visual =
      ref && !img
        ? `<p id="picture-loading" role="status">Loading source figure…</p>`
        : `<div class="figure-wrap">${ref ? `<img src="${img}" alt="Source figure from ${esc(ref.title)}">` : studyChart(s.revealed)}<svg class="overlay" id="drawing" role="img" aria-label="Prediction drawing surface" viewBox="0 0 1000 1000" preserveAspectRatio="none">${mask}<g id="strokes">${strokes}</g><g id="live"></g></svg></div>`;
    return `<p class="lead">Sketch the result you expect, then compare it with the original.</p><div class="box"><div class="row"><h3>${esc(ref ? ref.label : "What will readers remember in a week?")}</h3>${libraryButton("Choose a library figure", "figure", "figure")}</div>${ref ? `<p class="minor">${esc(ref.title)} · page ${ref.page + 1}</p>` : `<p>At five minutes, readers recalled 81% of ideas after rereading and 75% after retrieval practice. Extend either curve.</p><div class="legend"><span>Rereading</span><span class="varied">Retrieval practice</span></div>`}
        ${visual}<div class="buttons">${!s.revealed ? btn("Undo stroke", "undo", false, !s.strokes.length) : ""}${ref && !s.revealed ? btn(s.mode === "mask" ? "Draw prediction" : "Set hidden region", "mask") : ""}${ref ? btn("Use example", "example") : ""}</div>${ref && !s.revealed && s.mode === "mask" ? `<p class="minor">Drag a rectangle over the area to hide.</p>` : ""}${field("Your prediction in words", "written")}${btn(s.revealed ? "Try again" : "Reveal and compare", s.revealed ? "retry" : "reveal", true)}
        ${s.revealed ? `<div class="feedback">${ref ? esc(ref.caption || "Compare the original marks with your prediction.") : `At one week, retrieval practice reached 56% and rereading reached 42%. <a href="https://doi.org/10.1111/j.1467-9280.2006.01693.x">Original experiment</a>`}</div>${field("Where did the result differ from your expectation?", "reflection")}` : ""}</div>`;
  },
  attach(state, slot, ref) {
    Object.assign(state, this.initial(), { ref });
  },
  stroke(points) {
    if (!points.length) return "";
    if (points.length === 1)
      return `<circle cx="${points[0][0]}" cy="${points[0][1]}" r="5" fill="#7348c7"/>`;
    return `<polyline points="${points.map((p) => p.join(",")).join(" ")}" stroke="#7348c7" stroke-width="3" vector-effect="non-scaling-stroke" fill="none" stroke-linecap="round" stroke-linejoin="round"/>`;
  },
  act(act) {
    const s = data();
    if (act === "reveal" && !s.strokes.length && !s.written.trim()) {
      notify("Draw a prediction or enter it in words first.");
      return;
    }
    change((state) => {
      if (act === "reveal") state.revealed = true;
      if (act === "retry")
        Object.assign(state, {
          revealed: false,
          strokes: [],
          written: "",
          reflection: "",
          mode: "draw",
        });
      if (act === "undo") state.strokes.pop();
      if (act === "mask") state.mode = state.mode === "mask" ? "draw" : "mask";
      if (act === "example") Object.assign(state, this.initial());
    });
  },
  mount() {
    const s = data(),
      ref = s.ref;
    if (ref && !pictureCache.has(pictureKey(ref))) {
      const key = pictureKey(ref);
      native("picture", { id: ref.id, figure: ref.figure, offset: ref.page })
        .then((result) => {
          rememberPicture(ref, result.image);
          if (
            active === "predict" &&
            data().ref &&
            pictureKey(data().ref) === key
          )
            show();
        })
        .catch((e) => {
          if (
            active === "predict" &&
            data().ref &&
            pictureKey(data().ref) === key &&
            $("#picture-loading")
          )
            $("#picture-loading").textContent = e.message || String(e);
        });
      return;
    }
    const svg = $("#drawing");
    if (!svg || s.revealed) return;
    let points = null;
    const point = (e) => {
      const b = svg.getBoundingClientRect();
      return [
        Math.round(
          Math.max(0, Math.min(1, (e.clientX - b.left) / b.width)) * 1000,
        ),
        Math.round(
          Math.max(0, Math.min(1, (e.clientY - b.top) / b.height)) * 1000,
        ),
      ];
    };
    function rect(a, b) {
      return [
        Math.min(a[0], b[0]),
        Math.min(a[1], b[1]),
        Math.abs(a[0] - b[0]),
        Math.abs(a[1] - b[1]),
      ];
    }
    svg.onpointerdown = (e) => {
      if (!e.isPrimary || e.button !== 0) return;
      points = [point(e)];
      svg.setPointerCapture(e.pointerId);
    };
    svg.onpointermove = (e) => {
      if (!points || !e.isPrimary) return;
      const p = point(e);
      if (s.mode === "mask") {
        const [x, y, w, h] = rect(points[0], p);
        $("#live").innerHTML =
          `<rect x="${x}" y="${y}" width="${w}" height="${h}" fill="#b7c7bf" stroke="#274e40"/>`;
      } else {
        if (points.length < 1500) points.push(p);
        $("#live").innerHTML = this.stroke(points);
      }
    };
    svg.onpointerup = (e) => {
      if (!points || !e.isPrimary) return;
      const p = point(e),
        trace = points;
      points = null;
      change((state) => {
        if (state.mode === "mask") {
          const box = rect(trace[0], p);
          if (box[2] > 5 && box[3] > 5) state.mask = box.map((n) => n / 1000);
          state.mode = "draw";
        } else if (state.strokes.length < 60) state.strokes.push(trace);
      });
    };
    svg.onpointercancel = () => {
      points = null;
      $("#live").replaceChildren();
    };
  },
};

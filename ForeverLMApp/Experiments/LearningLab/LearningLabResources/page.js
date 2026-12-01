// A Page keeps the learner's words, source links and the diagram as it looked on save.
function exercisePage(id, s) {
  const lines = [],
    ids = new Set();
  function section(title, text) {
    if (text?.trim()) lines.push("## " + title, text.trim());
  }
  function source(label, ref) {
    if (!ref) return;
    const name = ref.title.replace(/[\\[\]]/g, "\\$&");
    const suffix = ref.page != null ? " · p. " + (ref.page + 1) : "";
    let link = ref.url;
    if (ref.id) {
      ids.add(ref.id);
      link = "foreverlm://source/" + encodeURIComponent(ref.id);
      if (ref.page != null) link += "?page=" + (ref.page + 1);
    }
    section(
      label,
      (link ? "[" + name + "](" + link + ")" : name) +
        suffix +
        (ref.label ? "\n\n" + ref.label : "") +
        (ref.quote ? "\n\n> " + ref.quote.replace(/\n/g, "\n> ") : ""),
    );
  }
  switch (id) {
    case "predict":
      source("Figure", s.ref);
      if (!s.ref)
        section(
          "Figure",
          "[Recall after retrieval practice and rereading](https://doi.org/10.1111/j.1467-9280.2006.01693.x)",
        );
      section("Prediction", s.written);
      section("What differed", s.reflection);
      break;
    case "rebuild":
      source("Source", s.ref);
      section("Focus question", s.focus);
      section("Parts", s.setup ? s.terms : s.parts.join(", "));
      section(
        "Connections",
        s.edges
          .map((e) => s.parts[e.from] + " → " + e.verb + " → " + s.parts[e.to])
          .join("\n\n"),
      );
      section("Explanation", s.explain);
      section("Revision", s.reflection);
      break;
    case "compare":
      source("First source", s.left);
      source("Second source", s.right);
      section("Initial judgment", s.prior ?? s.first);
      comparisonRows.forEach((label, i) => {
        const cells = ["a", "b"]
          .map(
            (col, j) =>
              s["cell" + i + col] &&
              (j ? "Second: " : "First: ") + s["cell" + i + col],
          )
          .filter(Boolean);
        section(label, cells.join("\n\n"));
      });
      s.history.forEach((entry, i) =>
        section(
          "Kept judgment " + (i + 1),
          [entry.judgment, entry.revision, entry.future]
            .filter(Boolean)
            .join("\n\n"),
        ),
      );
      section("Current judgment", s.judgment);
      section("Decisive evidence", s.revision);
      section("What would change my mind", s.future);
      break;
    case "transfer":
      source("First case", s.left);
      source("Second case", s.right);
      source("Third case", s.third);
      section("Roles", s.mapping);
      section("Shared rule", s.principle);
      section("New question", s.customQuestion);
      section("Previous explanation", s.previous);
      section("My reasoning", s.answer);
      if (s.due) section("Revisit", new Date(s.due).toLocaleDateString());
      break;
    case "model":
      source("Evidence", s.ref);
      section(
        "Thermostat",
        "Sensor delay " +
          s.delay +
          " min. " +
          (s.feedback ? "Heater switches at 20 °C." : "Heater stays on."),
      );
      section("Prediction", s.prediction);
      section("Measurements (minutes, °C)", s.measured);
      section("Explanation", s.reflection);
      break;
  }
  return { value: lines.join("\n\n"), sourceIDs: [...ids] };
}

async function exerciseIllustration(id) {
  const frame = $(
    id === "predict"
      ? ".figure-wrap"
      : id === "rebuild"
        ? "#board svg"
        : "#thermo-chart svg",
  );
  if (id === "predict" && !frame)
    throw Error("Wait for the source figure to load before saving the Page.");
  if (!["predict", "rebuild", "model"].includes(id) || !frame) return null;
  const bounds = frame.getBoundingClientRect();
  if (!bounds.width || !bounds.height) return null;
  const scale = Math.min(2, 1500 / Math.max(bounds.width, bounds.height));
  const canvas = document.createElement("canvas");
  canvas.width = Math.ceil(bounds.width * scale);
  canvas.height = Math.ceil(bounds.height * scale);
  const ctx = canvas.getContext("2d");
  ctx.scale(scale, scale);
  const style = getComputedStyle(document.documentElement);
  ctx.fillStyle = style.getPropertyValue("--panel").trim();
  ctx.fillRect(0, 0, bounds.width, bounds.height);
  const layers = frame.matches("svg")
    ? [frame]
    : frame.querySelectorAll(":scope > svg,:scope > img");
  for (const layer of layers) {
    const r = layer.getBoundingClientRect();
    let image = layer;
    if (layer instanceof SVGSVGElement) {
      const svg = layer.cloneNode(true);
      svg.setAttribute("width", r.width);
      svg.setAttribute("height", r.height);
      svg.setAttribute("fill", style.getPropertyValue("--ink").trim());
      const xml = new XMLSerializer()
        .serializeToString(svg)
        .replace(/var\((--[a-z-]+)\)/g, (_, v) =>
          style.getPropertyValue(v).trim(),
        );
      image = new Image();
      image.src = "data:image/svg+xml;charset=utf-8," + encodeURIComponent(xml);
    }
    await image.decode();
    ctx.drawImage(
      image,
      r.left - bounds.left,
      r.top - bounds.top,
      r.width,
      r.height,
    );
  }
  return canvas.toDataURL("image/png").split(",")[1];
}

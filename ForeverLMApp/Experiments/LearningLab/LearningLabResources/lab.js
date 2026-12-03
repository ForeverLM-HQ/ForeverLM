"use strict";
const titles = {
  predict: "Predict a figure",
  rebuild: "Rebuild a mechanism",
  compare: "Compare evidence",
  transfer: "Transfer an idea",
  model: "Change a model",
};
const icons = {
  predict: "↗",
  rebuild: "⇄",
  compare: "≍",
  transfer: "⇢",
  model: "∿",
};
const tasks = {
  predict: prediction,
  rebuild: mechanism,
  compare: evidence,
  transfer: transfer,
  model: model,
};
const attempts = {};
let active = "predict";
let ready = false;
let context = {};
const offered = new Set();
const saveQueues = new Map();
const $ = (selector) => document.querySelector(selector);
const esc = (value) =>
  String(value ?? "").replace(
    /[&<>"']/g,
    (char) =>
      ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[
        char
      ],
  );
const data = () => attempts[active];
async function native(op, args = {}) {
  const message = await window.webkit.messageHandlers.learningLab.postMessage({
    op,
    ...args,
  });
  return JSON.parse(message);
}
function notify(message, error = false) {
  $("#notice").textContent = message;
  $("#notice").classList.toggle("error", error);
}
function persist(id = active) {
  const value = JSON.stringify(attempts[id]);
  const queue = (saveQueues.get(id) || Promise.resolve())
    .catch(() => {})
    .then(() => native("save", { id, value }));
  saveQueues.set(id, queue);
  queue.catch((error) =>
    notify(`Couldn’t save progress. ${error.message || error}`, true),
  );
  return queue;
}
function field(label, key, { placeholder = "", single = false } = {}) {
  const text = esc(data()[key] ?? "");
  return `<label class="field">${esc(label)}${single ? `<input type="text" data-field="${key}" value="${text}" placeholder="${esc(placeholder)}">` : `<textarea data-field="${key}" placeholder="${esc(placeholder)}">${text}</textarea>`}</label>`;
}
function btn(label, act, primary = false, disabled = false) {
  return `<button type="button" data-act="${act}"${primary ? ' class="primary"' : ""}${disabled ? " disabled" : ""}>${esc(label)}</button>`;
}
function libraryButton(label, slot, purpose = "passage") {
  return `<button type="button" data-pick="${slot}" data-purpose="${purpose}">${esc(label)}</button>`;
}
function citation(ref) {
  if (!ref) return "";
  const label = esc(ref.title);
  const anchor = ref.id
    ? `<button type="button" data-inspect="${esc(JSON.stringify(ref))}">View source</button>`
    : ref.url
      ? `<a href="${esc(ref.url)}">Read study</a>`
      : "";
  const figure = ref.isFigure
    ? `<div class="attached-figure" data-ref="${esc(JSON.stringify({ id: ref.id, figure: ref.figure, page: ref.page, label: ref.label }))}"></div>`
    : "";
  return `<div class="row"><span class="source-title">${label}</span>${anchor}</div>${figure}${ref.quote ? `<blockquote>${esc(ref.quote)}</blockquote>` : ""}`;
}
function offerContext() {
  if ((!context.source && !context.notebookID) || offered.has(active)) return;
  offered.add(active);
  const slot = {
    predict: "figure",
    rebuild: "mechanism",
    compare: "left",
    transfer: "left",
    model: "evidence",
  }[active];
  if (active !== "predict" && context.source?.quote) {
    handleLibraryChoice(slot, context.source);
  } else {
    openLibrary(
      slot,
      active === "predict" ? "figure" : "passage",
      context.source,
    );
  }
}
function show() {
  if (!ready) return;
  $("#nav").innerHTML = Object.keys(titles)
    .map(
      (id) =>
        `<button data-tab="${id}" aria-current="${id === active}"><span class="nav-icon" aria-hidden="true">${icons[id]}</span>${titles[id]}</button>`,
    )
    .join("");
  $("#title").textContent = titles[active];
  $("#exercise").innerHTML = tasks[active].view();
  tasks[active].mount?.();
  for (const holder of document.querySelectorAll(".attached-figure")) {
    const ref = JSON.parse(holder.dataset.ref);
    const draw = (image) => {
      const img = document.createElement("img");
      img.className = "evidence-picture";
      img.src = image;
      img.alt = ref.label;
      holder.replaceChildren(img);
    };
    const cached = pictureCache.get(pictureKey(ref));
    if (cached) {
      draw(cached);
      continue;
    }
    holder.textContent = "Loading source figure…";
    native("picture", { id: ref.id, figure: ref.figure, offset: ref.page })
      .then((picture) => {
        rememberPicture(ref, picture.image);
        if (holder.isConnected) draw(picture.image);
      })
      .catch((error) => {
        holder.textContent = error.message || String(error);
      });
  }
}
function change(fn) {
  fn(data());
  notify("");
  void persist();
  show();
}
function handleLibraryChoice(slot, ref) {
  change((state) => tasks[active].attach(state, slot, ref));
}
document.addEventListener("input", (event) => {
  const el = event.target;
  if (!ready || !el.closest("#exercise")) return;
  if (el.dataset.field) {
    data()[el.dataset.field] = el.value;
    void persist();
  }
  tasks[active].input?.(el);
});
document.addEventListener("click", (event) => {
  const target = event.target.closest("button,a");
  if (!ready || !target) return;
  if (target.dataset.tab) {
    if (active === "model") model.stop();
    active = target.dataset.tab;
    if (
      active === "transfer" &&
      data().due &&
      new Date(data().due) <= new Date()
    ) {
      data().stage = 1;
      data().answer = "";
      data().due = null;
      void persist();
    }
    notify("");
    show();
    offerContext();
    return;
  }
  if (target.dataset.pick) {
    const nextSource = ["right", "third"].includes(target.dataset.pick)
      ? null
      : context.source;
    openLibrary(target.dataset.pick, target.dataset.purpose, nextSource);
    return;
  }
  if (target.dataset.inspect) {
    inspectSource(JSON.parse(target.dataset.inspect));
    return;
  }
  if (target.dataset.act) tasks[active].act(target.dataset.act, target);
});
$("#save").onclick = async () => {
  try {
    await persist();
    notify("Progress saved on this Mac.");
  } catch {}
};
async function leave(action) {
  const controls = ["#done", "#page", "#save"].map($);
  if (controls[0].disabled) return;
  controls.forEach((button) => {
    button.disabled = true;
  });
  document.getElementById("shell").inert = true;
  try {
    await Promise.all(saveQueues.values());
    await action();
  } catch (err) {
    notify(err.message || String(err), true);
  } finally {
    document.getElementById("shell").inert = false;
    controls.forEach((button) => {
      button.disabled = false;
    });
  }
}
$("#done").onclick = () => leave(() => native("done"));
$("#page").onclick = () =>
  leave(async () => {
    const report = exercisePage(active, data());
    const illustration = await exerciseIllustration(active);
    await native("createPage", { id: active, ...report, illustration });
  });
async function initialize() {
  $("#save").disabled = true;
  try {
    context = await native("context");
    active = context.exercise || "predict";
    lastNotebook = context.notebookID || "";
    const scope = context.source?.title || context.notebookTitle;
    if (scope) {
      $("#scope").hidden = false;
      $("#scope").textContent = scope;
    }
    for (const id of Object.keys(tasks)) {
      const draft = await native("load", { id });
      attempts[id] = { ...tasks[id].initial(), ...draft };
      if (draft) offered.add(id);
    }
    ready = true;
    $("#save").disabled = false;
    show();
    offerContext();
  } catch (error) {
    $("#page").disabled = true;
    notify(
      `Couldn’t open your practice drafts. ${error.message || error}`,
      true,
    );
    return;
  }
  try {
    const { count } = await native("search", {
      query: "",
      id: context.notebookID || "",
      offset: 0,
    });
    $("#status").textContent =
      `${context.notebookTitle ? "This notebook" : "Your library"} · ${count.toLocaleString()} ${count === 1 ? "source" : "sources"}`;
  } catch (error) {
    $("#status").textContent =
      `Library unavailable · ${error.message || error}`;
  }
}
document.addEventListener("DOMContentLoaded", initialize);

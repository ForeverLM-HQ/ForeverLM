let pickerGeneration = 0,
  requestGeneration = 0,
  pickerState = null,
  searchTimer = null;
const dialog = $("#library");
function isCurrent(generation, request) {
  return (
    dialog.open &&
    generation === pickerGeneration &&
    request === requestGeneration
  );
}
function displayPickerError(err) {
  const node = $("#picker-status");
  if (node) {
    node.textContent = err.message || String(err);
    node.classList.add("error");
  }
}
let lastNotebook = "";
function searchForm() {
  const s = pickerState;
  $("#library-title").textContent =
    s.purpose === "figure" ? "Choose a figure" : "Choose a source";
  $("#picker").innerHTML =
    `<label class="field">Search your library<input id="search" type="search" placeholder="Source title" value="${esc(s.query)}"></label><label class="field">Notebook<select id="notebook" aria-label="Notebook"><option value="">Whole library</option></select></label><label><input type="checkbox" id="only-figures" ${s.figures ? "checked" : ""}> With indexed figures</label><p class="minor" id="picker-status" aria-live="polite"></p><div class="results" id="results"></div><div class="buttons" id="pages"></div>`;
  const scope = $("#notebook");
  native("notebooks")
    .then((notebooks) => {
      if (!scope.isConnected) return;
      for (const book of notebooks) scope.add(new Option(book.title, book.id));
      scope.value = s.notebook;
      if (scope.value !== s.notebook) {
        s.notebook = lastNotebook = "";
        void list();
      }
    })
    .catch((e) => {
      if (scope.isConnected) displayPickerError(e);
    });
  scope.onchange = () => {
    s.notebook = lastNotebook = scope.value;
    s.offset = 0;
    void list();
  };
  $("#search").oninput = (e) => {
    s.query = e.target.value;
    s.offset = 0;
    ++requestGeneration;
    clearTimeout(searchTimer);
    searchTimer = setTimeout(list, 180);
  };
  $("#only-figures").onchange = (e) => {
    s.figures = e.target.checked;
    s.offset = 0;
    void list();
  };
  $("#search").focus();
  void list();
}
async function list() {
  const s = pickerState,
    g = pickerGeneration,
    req = ++requestGeneration;
  $("#picker-status").textContent = "Searching…";
  try {
    const result = await native("search", {
      query: s.query,
      id: s.notebook,
      offset: s.offset,
      figures: s.figures,
    });
    if (!isCurrent(g, req)) return;
    s.results = result.sources;
    $("#results").innerHTML = result.sources
      .map(
        (item, i) =>
          `<button data-result="${i}"><strong>${esc(item.title)}</strong><small>${esc(item.kind)}${item.status === "archived" ? " · Archived" : ""}${item.figures ? ` · ${item.figures} figures` : ""}</small></button>`,
      )
      .join("");
    $("#picker-status").textContent = result.count
      ? `${s.offset + 1}–${s.offset + result.sources.length} of ${result.count.toLocaleString()} sources`
      : "No matching sources.";
    $("#pages").innerHTML =
      `<button id="prev-results" ${s.offset === 0 ? "disabled" : ""}>Previous</button><button id="next-results" ${s.offset + result.sources.length >= result.count ? "disabled" : ""}>Next</button>`;
    $("#prev-results").onclick = () => {
      s.offset = Math.max(0, s.offset - 30);
      void list();
    };
    $("#next-results").onclick = () => {
      s.offset += 30;
      void list();
    };
    for (const button of $("#results").querySelectorAll("button"))
      button.onclick = () => {
        s.source = s.results[Number(button.dataset.result)];
        s.textOffset = 0;
        void detail();
      };
  } catch (e) {
    if (isCurrent(g, req)) displayPickerError(e);
  }
}
function openLibrary(slot, purpose, source = null) {
  clearTimeout(searchTimer);
  ++pickerGeneration;
  pickerState = {
    slot,
    purpose,
    query: "",
    notebook: lastNotebook,
    offset: 0,
    figures: purpose === "figure",
    source,
    textOffset: 0,
  };
  dialog.showModal();
  if (source) void detail();
  else searchForm();
}
function inspectSource(reference) {
  const { id, title, offset = 0 } = reference;
  ++pickerGeneration;
  pickerState = {
    purpose: "inspect",
    reference,
    source: { id, title },
    textOffset: Math.floor(offset / 8000) * 8000,
  };
  dialog.showModal();
  void detail();
}
function highlightPassage(node, reference) {
  if (!node || !reference?.quote) return;
  const text = node.textContent;
  const start = text.indexOf(reference.quote);
  if (start < 0) return;
  const mark = document.createElement("mark");
  mark.textContent = reference.quote;
  node.replaceChildren(
    text.slice(0, start),
    mark,
    text.slice(start + reference.quote.length),
  );
  mark.scrollIntoView({ block: "nearest" });
}
function choose(ref) {
  const slot = pickerState.slot;
  dialog.close();
  handleLibraryChoice(slot, ref);
}
async function detail() {
  const s = pickerState,
    g = pickerGeneration,
    req = ++requestGeneration,
    source = s.source;
  $("#library-title").textContent = source.title;
  $("#picker").innerHTML =
    '<p id="picker-status" role="status">Loading source…</p>';
  try {
    const result = await native("passage", {
      id: source.id,
      offset: s.textOffset,
    });
    if (!isCurrent(g, req)) return;
    const canSelect = s.purpose !== "inspect",
      figureRequired = s.purpose === "figure";
    $("#picker").innerHTML =
      `${s.purpose === "inspect" ? "" : '<button id="back-results">Back to search</button>'}<p id="picker-status" role="status" class="minor"></p>
        ${!figureRequired ? `<div class="spaced"><h3>Passage</h3>${result.text ? `<p class="minor">${canSelect ? "Select the exact passage to use, or take its first paragraph." : "Source text"}</p><div id="source-text" class="passage" tabindex="0">${esc(result.text)}</div><div class="buttons"><button id="text-prev" ${s.textOffset === 0 ? "disabled" : ""}>Earlier text</button><button id="text-next" ${s.textOffset + 8000 >= result.length ? "disabled" : ""}>Later text</button>${canSelect ? '<button id="use-text" class="primary">Use passage</button>' : ""}</div>` : `<p class="minor">This source has no stored text.${result.hasPDF ? " Open a PDF page below to read its text." : ""}</p>`}</div>` : ""}
        ${result.hasPDF ? `<div class="box"><h3>Figures and PDF pages</h3>${result.figures.length ? `<label class="field">Indexed figure<select id="pick-figure"><option value="">Choose by page instead</option>${result.figures.map((f, i) => `<option value="${i}" ${i === 0 ? "selected" : ""}>${esc(f.label)} · page ${f.page + 1}</option>`).join("")}</select></label>` : ""}<label class="field">PDF page<input id="pick-page" type="number" min="1" step="1" value="${result.figures.length ? result.figures[0].page + 1 : 1}"></label><div class="buttons"><button id="use-figure" class="primary">${figureRequired ? "Use for prediction" : canSelect ? "Use figure as evidence" : "Show page"}</button>${!figureRequired && canSelect ? '<button id="read-page">Read PDF page</button>' : ""}</div><div id="pdf-preview"></div></div>` : figureRequired ? "<p>No local PDF is recorded for this source.</p>" : ""}`;
    const back = $("#back-results");
    if (back)
      back.onclick = () => {
        ++requestGeneration;
        s.source = null;
        searchForm();
      };
    const text = $("#source-text");
    if (text) {
      if (s.reference?.page == null) highlightPassage(text, s.reference);
      $("#text-prev").onclick = () => {
        s.textOffset = Math.max(0, s.textOffset - 8000);
        void detail();
      };
      $("#text-next").onclick = () => {
        s.textOffset += 8000;
        void detail();
      };
      if (canSelect) {
        let selection = null;
        text.onmouseup = text.onkeyup = () => {
          selection = selectedPassage(text);
        };
        $("#use-text").onpointerdown = (e) => e.preventDefault();
        $("#use-text").onclick = () =>
          takePassage(text, selection || selectedPassage(text), s.textOffset);
      }
    }
    if (canSelect && !figureRequired && source.quote) {
      const useSelection = document.createElement("button");
      useSelection.textContent = "Use selected passage";
      useSelection.onclick = () => choose(source);
      $("#picker").prepend(useSelection);
    }
    const reader = document.createElement("button");
    reader.textContent = result.archived
      ? "Unarchive and open in Reader"
      : "Open in Reader";
    reader.onclick = async () => {
      reader.disabled = true;
      try {
        await Promise.all(saveQueues.values());
        const ref = s.reference || source;
        await native("openReader", {
          id: source.id,
          unarchive: result.archived === true,
          quote: ref.quote,
          page: ref.page == null ? null : ref.page + 1,
        });
      } catch (error) {
        displayPickerError(error);
      } finally {
        reader.disabled = false;
      }
    };
    $("#picker").append(reader);
    if (!result.hasPDF) return;
    const figure = $("#pick-figure"),
      page = $("#pick-page");
    if (source.page != null && s.purpose !== "inspect") {
      page.value = source.page + 1;
      if (figure) {
        const match = result.figures.findIndex((f) => f.page === source.page);
        figure.value = match < 0 ? "" : String(match);
      }
    }
    if (figure)
      figure.onchange = () => {
        const f = result.figures[figure.value];
        if (f) page.value = f.page + 1;
      };
    page.oninput = () => {
      if (figure) figure.value = "";
    };
    const use = async (readText) => {
      const pageIndex = Number(page.value) - 1;
      if (!Number.isInteger(pageIndex) || pageIndex < 0) {
        displayPickerError(Error("Enter a positive PDF page number."));
        return;
      }
      const f =
        figure && figure.value !== ""
          ? result.figures[Number(figure.value)]
          : null;
      const ref = {
        id: source.id,
        title: source.title,
        figure: f?.id || "",
        page: pageIndex,
        label: f?.label || `PDF page ${pageIndex + 1}`,
        caption: f?.caption || "",
        isFigure: true,
      };
      const imageRequest = ++requestGeneration;
      $("#picker-status").textContent = "Opening PDF page…";
      try {
        const picture = await native("picture", {
          id: source.id,
          figure: readText ? "" : ref.figure,
          offset: pageIndex,
        });
        if (!isCurrent(g, imageRequest)) return;
        $("#picker-status").textContent =
          `Page ${picture.page + 1} of ${picture.pages}`;
        if (readText || !canSelect) {
          $("#pdf-preview").innerHTML =
            `<img style="max-width:100%;max-height:340px" alt="Source PDF page" src="${picture.image}">${picture.text ? `<div id="pdf-text" class="passage" tabindex="0">${esc(picture.text)}</div>${canSelect ? '<button id="take-pdf-text">Use passage from this page</button>' : ""}` : '<p class="minor">This page has no selectable text.</p>'}`;
          highlightPassage($("#pdf-text"), s.reference);
          if ($("#take-pdf-text")) {
            let selected = null;
            const t = $("#pdf-text");
            t.onmouseup = t.onkeyup = () => {
              selected = selectedPassage(t);
            };
            $("#take-pdf-text").onpointerdown = (e) => e.preventDefault();
            $("#take-pdf-text").onclick = () =>
              takePassage(t, selected, 0, pageIndex);
          }
        } else {
          rememberPicture(ref, picture.image);
          if (!figureRequired) ref.quote = ref.caption;
          choose(ref);
        }
      } catch (e) {
        if (isCurrent(g, imageRequest)) displayPickerError(e);
      }
    };
    if (s.reference?.page != null) {
      const index = result.figures.findIndex(
        (f) => f.id === s.reference.figure,
      );
      if (figure) figure.value = index >= 0 ? String(index) : "";
      page.value = s.reference.page + 1;
      await use(!s.reference.isFigure);
    }
    $("#use-figure").onclick = () => void use(false);
    if ($("#read-page")) $("#read-page").onclick = () => void use(true);
  } catch (e) {
    if (isCurrent(g, req)) {
      displayPickerError(e);
      if (s.purpose !== "inspect") {
        const b = document.createElement("button");
        b.textContent = "Back to search";
        b.onclick = searchForm;
        $("#picker").append(b);
      }
    }
  }
}
function selectedPassage(node) {
  const selection = window.getSelection();
  if (
    !selection?.rangeCount ||
    !node.contains(selection.anchorNode) ||
    !node.contains(selection.focusNode)
  )
    return null;
  const range = selection.getRangeAt(0);
  if (range.collapsed) return null;
  const prefix = range.cloneRange();
  prefix.selectNodeContents(node);
  prefix.setEnd(range.startContainer, range.startOffset);
  return { text: range.toString(), start: [...prefix.toString()].length };
}
function takePassage(node, selection, offset, page) {
  const s = pickerState,
    quote = (
      selection?.text ||
      node.textContent.trim().split(/\n\s*\n/)[0] ||
      ""
    ).slice(0, 8000);
  if (!quote.trim()) {
    displayPickerError(Error("Select a passage first."));
    return;
  }
  choose({
    id: s.source.id,
    title: s.source.title,
    quote,
    offset: offset + (selection?.start || 0),
    page,
  });
}
$("#close-library").onclick = () => dialog.close();
dialog.addEventListener("close", () => {
  if (dialog.open) return;
  $("#picker").replaceChildren();
  $("#library-title").textContent = "Choose a source";
  pickerState = null;
  ++pickerGeneration;
  clearTimeout(searchTimer);
});

// A briefing stays readable Markdown in storage. Its explicit marker gives the
// shared Mac/web renderer permission to lay it out as compact, interactive
// sections. Identity is always the saved source link, never the printed title.
export function profAction(href) {
  let url;
  try { url = new URL(href); } catch { return null; }
  if (url.protocol !== "foreverlm:" || url.hostname !== "prof-action" || url.search || url.hash) return null;
  const parts = url.pathname.split("/").filter(Boolean);
  if (parts.length === 1) {
    const prompt = {
    begin: "Let's take my morning one step at a time.",
    plan: "Help me plan today from my plan and calendar. Propose the first block and wait for me.",
    review: "Let's review my due cards one at a time.",
    check: "Let's check my new card drafts, a few at a time.",
    }[parts[0]];
    return prompt ? { prompt, sourceID: null } : null;
  }
  if (parts.length !== 2 || parts[0] !== "explain") return null;
  let id;
  try { id = decodeURIComponent(parts[1]); } catch { return null; }
  if (!id) return null;
  return { prompt: "Ask me to explain the selected paper from memory. Read it first, then ask one question and wait for my answer.", sourceID: id };
}

export function profActionPrompt(href) { return profAction(href)?.prompt ?? null; }

export function renderProfBriefing(content, { onAction = null, onLayoutChange = null } = {}) {
  content.classList.remove("prof-briefing");
  const marker = content.querySelector('a[href^="foreverlm://prof-briefing/"]');
  if (!marker) return;
  content.classList.add("prof-briefing");
  // The date names the briefing; it is not a navigation target.
  const date = content.ownerDocument.createElement("span");
  date.className = "prof-date";
  date.textContent = marker.textContent;
  marker.replaceWith(date);

  // Each section is a disclosure widget. Three rows show at first; opening it
  // exposes the remaining rows without making the whole morning a wall of text.
  for (const heading of [...content.querySelectorAll(":scope > h3")]) {
    const section = content.ownerDocument.createElement("section");
    section.className = "prof-section";
    heading.before(section);
    section.append(heading);
    let next = section.nextElementSibling;
    while (next && next.tagName !== "H3") {
      // The final action bar belongs to the briefing, outside disclosures.
      if (next.tagName === "P" && next.querySelector('a[href^="foreverlm://prof-action/"]') && !next.querySelector('a[href^="foreverlm://source/"]')) break;
      const following = next.nextElementSibling;
      section.append(next);
      next = following;
    }
    for (const item of section.querySelectorAll(":scope > ul > li")) shapeRow(item);
    // A section of plain words (the cards' counts) reads as figures.
    if (!section.querySelector(":scope > ul")) {
      section.classList.add("prof-figures");
      for (const paragraph of section.querySelectorAll(":scope > p")) boldNumbers(paragraph);
    }
    const list = section.querySelector(":scope > ul");
    if (list && list.children.length > 3) {
      const more = content.ownerDocument.createElement("details");
      const summary = content.ownerDocument.createElement("summary");
      const hidden = list.children.length - 3;
      summary.textContent = `Show ${hidden} more`;
      const rest = content.ownerDocument.createElement("ul");
      while (list.children.length > 3) rest.append(list.children[3]);
      more.append(summary, rest);
      more.addEventListener("toggle", () => {
        summary.textContent = more.open ? "Show fewer" : `Show ${hidden} more`;
        onLayoutChange?.();
      });
      section.append(more);
    }
  }
  for (const link of content.querySelectorAll('a[href^="foreverlm://prof-action/"]')) {
    const action = profAction(link.getAttribute("href"));
    if (!action) { link.removeAttribute("href"); continue; }
    const button = content.ownerDocument.createElement("button");
    button.type = "button";
    button.className = "prof-action";
    button.textContent = link.textContent;
    button.disabled = !onAction;
    if (onAction) button.addEventListener("click", () => onAction(action));
    link.replaceWith(button);
  }
  // The closing bar: its buttons side by side, the first (the whole morning)
  // the one to press, with no separators written between them.
  for (const bar of content.querySelectorAll(":scope > p")) {
    if (!bar.querySelector(".prof-action")) continue;
    bar.classList.add("prof-actions");
    for (const node of [...bar.childNodes]) {
      if (node.nodeType === TEXT_NODE && !node.nodeValue.replace(/[\s·]/g, "")) node.remove();
    }
    bar.querySelector(".prof-action")?.classList.add("prof-action-primary");
  }
}

const TEXT_NODE = 3;
const ROW_JOINER = /^\s*(?:[\u2014\u2013:|·,;]|-{1,2})?\s*/;
const ROW_TRAILER = /\s*·\s*$/;
const TIME_SPAN = /^(\d{1,2}:\d{2}\s*[\u2013-]\s*\d{1,2}:\d{2}|\d{1,2}:\d{2})\s+/;

/// One row of a section: what it names (a source, a chat), a quiet line of why
/// it is here, and its action at the row's end. A day's entry leads with its
/// time in a column of its own. The source link stays the row's first child,
/// so the shared renderer still draws it as the source's entry.
function shapeRow(item) {
  const document_ = item.ownerDocument;
  const action = [...item.children].reverse().find((child) => child.matches('a[href^="foreverlm://prof-action/"]'));
  const lead = item.firstElementChild?.matches("a[href]") && item.firstChild === item.firstElementChild
    ? item.firstElementChild
    : null;
  if (lead) {
    item.classList.add("prof-row");
    const note = document_.createElement("span");
    note.className = "prof-note";
    let node = lead.nextSibling;
    while (node && node !== action) {
      const following = node.nextSibling;
      note.append(node);
      node = following;
    }
    const first = note.firstChild;
    if (first?.nodeType === TEXT_NODE) first.nodeValue = first.nodeValue.replace(ROW_JOINER, "");
    const last = note.lastChild;
    if (last?.nodeType === TEXT_NODE) last.nodeValue = last.nodeValue.replace(ROW_TRAILER, "");
    if (note.textContent.trim()) lead.after(note);
    if (action) {
      action.previousSibling?.nodeType === TEXT_NODE && action.previousSibling.remove();
      item.append(action);
    }
    return;
  }
  const first = item.firstChild;
  const time = first?.nodeType === TEXT_NODE ? first.nodeValue.match(TIME_SPAN) : null;
  if (time) {
    item.classList.add("prof-timed");
    const label = document_.createElement("span");
    label.className = "prof-time";
    label.textContent = time[1];
    first.nodeValue = first.nodeValue.slice(time[0].length);
    item.prepend(label);
  }
}

/// The figures in a line of counts, set in bold: "30 cards due today".
function boldNumbers(paragraph) {
  for (const node of [...paragraph.childNodes]) {
    if (node.nodeType !== TEXT_NODE) continue;
    const parts = node.nodeValue.split(/(\d[\d,]*)/);
    if (parts.length < 2) continue;
    const fragment = paragraph.ownerDocument.createDocumentFragment();
    parts.forEach((part, index) => {
      if (!part) return;
      if (index % 2) {
        const figure = paragraph.ownerDocument.createElement("strong");
        figure.textContent = part;
        fragment.append(figure);
      } else {
        fragment.append(part);
      }
    });
    node.replaceWith(fragment);
  }
}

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
    const list = section.querySelector(":scope > ul");
    if (list && list.children.length > 3) {
      const more = content.ownerDocument.createElement("details");
      const summary = content.ownerDocument.createElement("summary");
      summary.textContent = `Show ${list.children.length - 3} more`;
      const rest = content.ownerDocument.createElement("ul");
      while (list.children.length > 3) rest.append(list.children[3]);
      more.append(summary, rest);
      more.addEventListener("toggle", () => onLayoutChange?.());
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
}

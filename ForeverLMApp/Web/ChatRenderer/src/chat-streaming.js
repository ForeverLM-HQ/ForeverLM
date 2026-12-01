// How a reply's words come in while it streams, drawn the way Codex draws them.
//
// Codex's chat text (its shared `SmoothedMarkdown`) does two things, and this
// does the same two:
//
//   • Words, on a clock. Whatever the network delivers, the reply shows one
//     more word every frame (16 ms), staying 20 characters behind the stream so
//     there is always a word to show next. A burst of tokens is spread out
//     instead of popping in, and a stall lets the reply catch up to the last
//     20 characters. Once the stream ends the rest comes in three words a
//     frame. A step never stops inside markdown syntax: a heading's `## `, a
//     list marker or a fence line goes with the word after it, and an open
//     `**` or `` ` `` is closed for the paint, so no raw markup flashes.
//   • Lines, wiped in. Each time the reply grows by a line, that line is
//     uncovered left to right behind a soft edge one column wide, at the speed
//     the stream is arriving (a column of characters at about 8 px each, at the
//     measured characters per second, held between 0.8 and 4 ms per px of
//     width). A line that a newer one follows finishes at the fastest speed.
//     Codex lays a background-coloured gradient over the line; this page is
//     transparent over the window, so the same gradient is a mask instead.
//
// A hidden page shows the whole text at once (no frames run there), and with
// Reduce Motion on, words still come in on the clock but lines are not wiped.

const FRAME_MS = 16;
const TAIL_CHARACTERS = 20;
const WORDS_PER_FRAME_LIVE = 1;
const WORDS_PER_FRAME_FINISHING = 3;
const PIXELS_PER_CHARACTER = 8;
const RATE_SAMPLES = 30;

const reducedMotion = () => globalThis.matchMedia?.("(prefers-reduced-motion: reduce)").matches ?? false;
const pageHidden = () => globalThis.document?.visibilityState === "hidden";

const active = new Set();
globalThis.document?.addEventListener("visibilitychange", () => {
  if (!pageHidden()) return;
  for (const stream of [...active]) stream.finishNow();
});

/// Markdown that a line starting here opens with: a heading, a list or task
/// marker, a quote, or a whole fence line. They go with the word after them.
const LINE_PREFIX = /(?:#{1,6}[ \t]+|[-+*][ \t]+(?:\[[ xX]\][ \t]+)?|\d{1,9}[.)][ \t]+|>[ \t]?|[ \t]*`{3,}[^\n]*\n)/y;

/// Where the next word ends: past any whitespace, any line-opening markdown,
/// and then the word itself.
export function nextWordEnd(text, cursor) {
  let index = cursor;
  while (index < text.length && /\s/.test(text[index])) index += 1;
  for (;;) {
    const atLineStart = index === 0 || text[index - 1] === "\n";
    if (!atLineStart) break;
    LINE_PREFIX.lastIndex = index;
    const match = LINE_PREFIX.exec(text);
    if (!match || match[0].length === 0) break;
    index += match[0].length;
  }
  while (index < text.length && !/\s/.test(text[index])) index += 1;
  return Math.min(index, text.length);
}

/// The revealed text, with an emphasis or inline code it leaves open closed
/// for this paint. Inside an unfinished fence the renderer already closes it.
export function closeOpenMarkup(text) {
  const fences = text.match(/^[ \t]*`{3,}/gm)?.length ?? 0;
  if (fences % 2 === 1) return text;
  const paragraph = text.slice(text.lastIndexOf("\n\n") + 1);
  let closers = "";
  const ticks = paragraph.replace(/```+/g, "").match(/`/g)?.length ?? 0;
  const outsideCode = paragraph.replace(/`[^`]*`/g, "").replace(/`[^`]*$/, "");
  if ((outsideCode.match(/\*\*/g)?.length ?? 0) % 2 === 1) closers = `**${closers}`;
  if (ticks % 2 === 1) closers = `\`${closers}`;
  if (!closers) return text;
  // A closer after trailing spaces closes nothing in markdown.
  return text.replace(/\s+$/, "") + closers;
}

/// The stream's arrival rate in characters a second: the mean of the last 30
/// gaps, leaving out any more than two deviations from it (Codex's measure).
function charactersPerSecond(samples) {
  if (!samples.length) return 0;
  const mean = samples.reduce((sum, value) => sum + value, 0) / samples.length;
  const deviation = Math.sqrt(samples.reduce((sum, value) => sum + (value - mean) ** 2, 0) / samples.length);
  const kept = samples.filter((value) => Math.abs(value - mean) <= 2 * deviation);
  return kept.length ? kept.reduce((sum, value) => sum + value, 0) / kept.length : mean;
}

/// One streaming prose body: paces its words and wipes in its lines.
/// `paint(text)` draws markdown into `body`; `startAt` is how much of the text
/// the learner has already seen (0 for a reply that starts streaming here).
export function createProseStream(body, { paint, startAt = 0 }) {
  let target = "";
  let cursor = startAt;
  let live = false;
  let frame = 0;
  let lastStep = 0;
  let painted = null;
  const samples = [];
  let lastLength = null;
  let lastArrival = 0;
  const wipe = reducedMotion()
    ? null
    : createLineWipe(body, { ratePerSecond: () => charactersPerSecond(samples), fresh: startAt === 0 });

  function paintText(text) {
    if (text === painted) return;
    painted = text;
    paint(text);
  }

  function schedule() {
    if (frame || pageHidden()) return;
    frame = requestAnimationFrame(step);
  }

  function step(now) {
    frame = 0;
    if (!lastStep) lastStep = now - FRAME_MS;
    const elapsed = now - lastStep;
    if (elapsed < FRAME_MS - 1) {
      schedule();
      return;
    }
    lastStep = now;
    // A slow frame (a long reply's paint) reveals the words it fell behind by.
    const frames = Math.max(1, Math.min(8, Math.floor(elapsed / FRAME_MS)));
    const limit = live ? target.length - TAIL_CHARACTERS : target.length;
    if (cursor >= limit) {
      // Waiting on the stream: the next word comes one frame after it does.
      lastStep = 0;
      if (!live) finish();
      return;
    }
    let words = frames * (live ? WORDS_PER_FRAME_LIVE : WORDS_PER_FRAME_FINISHING);
    while (words > 0 && cursor < target.length) {
      cursor = nextWordEnd(target, cursor);
      words -= 1;
    }
    if (cursor >= target.length && !live) {
      finish();
      return;
    }
    paintText(closeOpenMarkup(target.slice(0, cursor)));
    schedule();
  }

  function finish() {
    cursor = target.length;
    paintText(target);
    active.delete(stream);
    wipe?.streamEnded();
  }

  const stream = {
    /// The text so far and whether it is still arriving.
    update(text, isLive) {
      const now = performance.now();
      if (isLive && lastLength !== null && text.length > lastLength && now - lastArrival >= 10) {
        samples.push((text.length - lastLength) / ((now - lastArrival) / 1000));
        if (samples.length > RATE_SAMPLES) samples.shift();
      }
      if (lastLength === null || text.length !== lastLength) {
        lastLength = text.length;
        lastArrival = now;
      }
      // Text rewritten before the cursor keeps what was already shown shown.
      if (cursor > text.length) cursor = text.length;
      target = text;
      live = isLive;
      active.add(stream);
      if (pageHidden()) {
        finish();
        return;
      }
      schedule();
    },
    /// Draws the citations or anything else the paint depends on again.
    repaint() {
      const text = painted;
      painted = null;
      if (text !== null) paintText(text);
    },
    finishNow() {
      if (frame) cancelAnimationFrame(frame);
      frame = 0;
      finish();
      wipe?.stop();
    },
    stop() {
      if (frame) cancelAnimationFrame(frame);
      frame = 0;
      active.delete(stream);
      wipe?.stop();
    },
    get finished() {
      return !live && cursor >= target.length;
    },
  };
  return stream;
}

/// Uncovers each line the body grows by, left to right, with a CSS mask.
/// `fresh` is a body that starts empty; any other starts with what the learner
/// has already seen, which stays uncovered.
function createLineWipe(body, { ratePerSecond, fresh }) {
  // Each strip is a band of the body's height the body grew by at one time.
  const strips = [];
  let known = null;
  let width = 0;
  let frame = 0;
  let ended = false;
  let stopped = false;

  function totalHeight() {
    return strips.reduce((sum, strip) => sum + strip.height, 0);
  }

  function measure(height, newWidth) {
    if (known && known.height === height && known.width === newWidth) return;
    known = { height, width: newWidth };
    width = newWidth;
    const grown = height - totalHeight();
    if (grown > 0) {
      const rate = ratePerSecond();
      const travel = rate > 0 ? (width / PIXELS_PER_CHARACTER / rate) * 1000 : Infinity;
      const duration = Math.floor(Math.min(Math.max(travel, 0.8 * width), 4 * width));
      if (strips.length === 0 && !fresh) {
        strips.push({ offset: 0, height: grown, start: 0, duration: 0, done: true });
        paintMask(performance.now());
        return;
      }
      strips.push({ offset: totalHeight(), height: grown, start: performance.now(), duration, done: false });
    } else if (grown < 0) {
      let shrink = grown;
      for (let index = strips.length - 1; index >= 0; index -= 1) {
        const strip = strips[index];
        if (strip.height + shrink > 0) {
          strip.height += shrink;
          break;
        }
        shrink += strip.height;
        strips.splice(index, 1);
      }
    }
    paintMask(performance.now());
  }

  function paintMask(now) {
    if (stopped) return;
    const fastest = 0.8 * width;
    const layers = [];
    let solidFrom = null;
    let solidTo = 0;
    const flushSolid = () => {
      if (solidFrom === null) return;
      layers.push({ image: "linear-gradient(#000, #000)", offset: solidFrom, height: solidTo - solidFrom });
      solidFrom = null;
    };
    strips.forEach((strip, index) => {
      if (!strip.done) {
        const duration = index === strips.length - 1 ? strip.duration : fastest;
        const progress = duration > 0 ? (now - strip.start) / duration : 1;
        if (progress >= 1) strip.done = true;
        else {
          flushSolid();
          // Codex's overlay: a three-column gradient sliding from -66% to 0.
          // Its soft edge starts at 100% - 198% × (1 - progress) of the line.
          const edge = 100 - 198 * (1 - Math.max(0, progress));
          layers.push({
            image: `linear-gradient(90deg, #000 ${edge.toFixed(2)}%, transparent ${(edge + 100).toFixed(2)}%)`,
            offset: strip.offset,
            height: strip.height,
          });
          return;
        }
      }
      if (solidFrom === null) solidFrom = strip.offset;
      solidTo = strip.offset + strip.height;
    });
    const running = strips.some((strip) => !strip.done);
    if (!running && ended) {
      clearMask();
      stop();
      return;
    }
    // Below the last strip: anything taller than the body (a figure's shadow)
    // and the last line before a measure lands stay drawn.
    if (solidFrom !== null) solidTo = Math.max(solidTo, 100000);
    flushSolid();
    if (!running && layers.length === 1) {
      clearMask();
    } else {
      setMask(layers);
    }
    if (running && !frame) frame = requestAnimationFrame(tick);
  }

  function tick(now) {
    frame = 0;
    paintMask(now);
  }

  function setMask(layers) {
    const images = layers.map((layer) => layer.image).join(", ");
    const positions = layers.map((layer) => `0 ${layer.offset}px`).join(", ");
    const sizes = layers.map((layer) => `100% ${Math.max(0, layer.height)}px`).join(", ");
    for (const prefix of ["-webkit-", ""]) {
      body.style.setProperty(`${prefix}mask-image`, images);
      body.style.setProperty(`${prefix}mask-position`, positions);
      body.style.setProperty(`${prefix}mask-size`, sizes);
      body.style.setProperty(`${prefix}mask-repeat`, "no-repeat");
    }
  }

  function clearMask() {
    for (const prefix of ["-webkit-", ""]) {
      for (const property of ["mask-image", "mask-position", "mask-size", "mask-repeat"]) {
        body.style.removeProperty(`${prefix}${property}`);
      }
    }
  }

  const observer = new ResizeObserver((entries) => {
    const entry = entries.at(-1);
    if (!entry) return;
    // The border box: the body's own padding is part of what is uncovered.
    const box = entry.borderBoxSize?.[0];
    const height = box ? box.blockSize : body.offsetHeight;
    const boxWidth = box ? box.inlineSize : body.offsetWidth;
    measure(height, boxWidth);
  });
  observer.observe(body);

  function stop() {
    stopped = true;
    observer.disconnect();
    if (frame) cancelAnimationFrame(frame);
    frame = 0;
    clearMask();
  }

  return {
    streamEnded() {
      ended = true;
      paintMask(performance.now());
    },
    stop,
  };
}

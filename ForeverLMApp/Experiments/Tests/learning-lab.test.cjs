const { test, before, after } = require("node:test");
const assert = require("node:assert/strict");
const { readFile } = require("node:fs/promises");
const path = require("node:path");
const http = require("node:http");
const { webkit } = require("../../Web/ArtifactEditor/node_modules/playwright");

const directory = path.resolve(
  __dirname,
  "../LearningLab/LearningLabResources",
);
let server, browser, base;
before(async () => {
  server = http.createServer(async (request, response) => {
    const name = path.basename(request.url) || "index.html";
    try {
      const data = await readFile(path.join(directory, name));
      const type = {
        ".js": "text/javascript",
        ".css": "text/css",
        ".html": "text/html",
      }[path.extname(name)];
      response.writeHead(200, { "Content-Type": type });
      response.end(data);
    } catch {
      response.writeHead(404);
      response.end();
    }
  });
  await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
  base = "http://127.0.0.1:" + server.address().port + "/index.html";
  browser = await webkit.launch();
});
after(async () => {
  await browser?.close();
  server?.close();
});

async function fixture(t, context = {}, requests = []) {
  const page = await browser.newPage({
    viewport: { width: 1070, height: 800 },
  });
  t.after(() => page.close());
  const errors = [],
    drafts = new Map();
  page.on("pageerror", (error) => errors.push(error.message));
  t.after(() => assert.deepEqual(errors, []));
  const source = {
    id: "source-a",
    title: "The coastal water study",
    kind: "paper",
    status: "archived",
    figures: 1,
  };
  await page.exposeFunction("bridge", (message) => {
    const { op, id, value } = message;
    requests.push(message);
    switch (op) {
      case "context":
        return JSON.stringify(context);
      case "openReader":
      case "createPage":
      case "done":
        return "true";
      case "notebooks":
        return JSON.stringify([
          { id: "book-a", title: "Coastal observations" },
        ]);
      case "load":
        return drafts.get(id) || "null";
      case "save":
        drafts.set(id, value);
        return "true";
      case "search":
        return JSON.stringify({ count: 1, sources: [source] });
      case "passage":
        return JSON.stringify({
          text: "The inlet opens when the pressure drops.\n\nThe second passage.",
          length: 62,
          hasPDF: true,
          figures: [
            {
              id: "f1",
              label: "Figure 1",
              page: 0,
              caption: "Measured water level",
            },
          ],
        });
      case "picture":
        return JSON.stringify({
          image:
            "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aAkQAAAAASUVORK5CYII=",
          page: 0,
          pages: 2,
          text: "The measured level rose.",
        });
      default:
        throw Error("Unrecognized operation");
    }
  });
  await page.addInitScript(() => {
    window.webkit = {
      messageHandlers: {
        learningLab: { postMessage: (args) => window.bridge(args) },
      },
    };
  });
  await page.goto(base);
  await page.locator("#status").filter({ hasText: "1 source" }).waitFor();
  return page;
}
const press = (page, name) =>
  page.getByRole("button", { name, exact: true }).click();
const navigate = (page, name) =>
  page
    .getByRole("navigation")
    .getByRole("button", { name, exact: true })
    .click();
async function pick(page, button, index = 0, figure = false) {
  await page
    .getByRole("button", { name: button, exact: true })
    .nth(index)
    .click();
  await page.getByRole("button", { name: /The coastal water study/ }).click();
  await press(page, figure ? "Use for prediction" : "Use passage");
}
test("Draw, reveal, restore progress, and predict on a library figure", async (t) => {
  const page = await fixture(t);
  const box = await page.locator("#drawing").boundingBox();
  await page.mouse.move(box.x + 60, box.y + 25);
  await page.mouse.down();
  await page.mouse.move(box.x + 180, box.y + 70, { steps: 7 });
  await page.mouse.up();
  await press(page, "Reveal and compare");
  await page.getByText(/At one week, retrieval practice reached 56%/).waitFor();
  await press(page, "Save progress");
  await page.reload();
  await press(page, "Try again");
  await pick(page, "Choose a library figure", 0, true);
  assert.equal(await page.locator("#drawing rect").count(), 1);
  await page
    .getByLabel("Your prediction in words")
    .fill("The level will increase.");
  await press(page, "Reveal and compare");
  assert.equal(await page.locator("#drawing rect").count(), 0);
  await page.getByText("Measured water level").waitFor();
});
test("Build a causal arrow, move a node, and build from a chosen passage", async (t) => {
  const page = await fixture(t);
  await navigate(page, "Rebuild a mechanism");
  await page.getByLabel("Relationship").fill("lowers");
  await press(page, "Add arrow");
  assert.equal(await page.locator(".diagram line").count(), 1);
  const node = await page.locator("[data-node='0']").boundingBox();
  await page.mouse.move(node.x + 10, node.y + 10);
  await page.mouse.down();
  await page.mouse.move(node.x + 35, node.y + 50, { steps: 3 });
  await page.mouse.up();
  assert.notEqual(
    (await page.locator("[data-node='0']").boundingBox()).y,
    node.y,
  );
  await press(page, "Compare with source");
  await page.getByText(/rising piston increases/).waitFor();
  await pick(page, "Use a library passage");
  await page.getByLabel("Focus question").fill("Why does the valve open?");
  await page.getByLabel(/Parts, one per line/).fill("Pressure\nValve");
  await press(page, "Start reconstruction");
  assert.equal(await page.getByText(/The inlet opens when/).count(), 0);
  await page
    .getByLabel("Explain the mechanism")
    .fill("A pressure drop opens the valve.");
  await press(page, "Compare with source");
  await page.getByText(/The inlet opens when/).waitFor();
});
test("Align evidence, retain a revision, and change the sources", async (t) => {
  const page = await fixture(t);
  await navigate(page, "Compare evidence");
  await page.getByLabel("Your initial judgment").fill("They may disagree.");
  await press(page, "Compare conditions");
  await page.getByLabel("Task, first source").fill("Open-text mapping");
  await page
    .getByLabel("How do the findings fit?")
    .selectOption("Compatible under different conditions");
  await page
    .getByLabel("Which detail is decisive?")
    .fill("Text access differed.");
  await press(page, "Keep revised judgment");
  await page.getByText("Judgment history").waitFor();
  await press(page, "Try an unresolved pair");
  await page.getByText(/Orchard trial A/).waitFor();
  await pick(page, "Choose passage", 1);
  await page.getByText("The coastal water study").waitFor();
});
test("Compare roles, attempt a held-back case, and reopen when due", async (t) => {
  const page = await fixture(t);
  await navigate(page, "Transfer an idea");
  await page
    .getByLabel("Which parts play the same role?")
    .fill("A withdrawal is the drain.");
  await page
    .getByLabel("What rule carries from one to the other?")
    .fill("Accumulation equals inflow minus outflow.");
  await press(page, "Try a new case");
  assert.equal(await page.getByText("Money in an account").count(), 0);
  await page
    .getByLabel("Your answer and reasoning")
    .fill("Grows by three per minute.");
  await press(page, "Compare reasoning");
  await page.getByText(/queue still grows by 3/).waitFor();
  await press(page, "Revisit in one week");
  await page.clock.setFixedTime(new Date(Date.now() + 8 * 86400000));
  await navigate(page, "Change a model");
  await navigate(page, "Transfer an idea");
  assert.equal(
    await page.getByLabel("Your answer and reasoning").inputValue(),
    "",
  );
  assert.equal(await page.getByText(/queue still grows by 3/).count(), 0);
});
test("Run and scrub both models, then add sourced observations", async (t) => {
  const page = await fixture(t);
  await navigate(page, "Change a model");
  await page
    .getByLabel(/How will this trace/)
    .fill("Delay increases overshoot.");
  await press(page, "Run comparison");
  const curves = await page
    .locator("#thermo-chart polyline")
    .evaluateAll((nodes) => nodes.map((n) => n.getAttribute("points")));
  assert.notEqual(curves[0], curves[1]);
  await press(page, "Step");
  assert.equal(await page.locator("#frame").inputValue(), "0");
  await press(page, "Play");
  await page.waitForFunction(() => +document.querySelector("#frame").value > 0);
  await press(page, "Pause");
  await pick(page, "Attach source evidence");
  await page.getByText("Add measured temperatures from this source").click();
  await page.getByLabel(/Minutes, °C/).fill("0, 18\n5, 20");
  await press(page, "Apply measurements");
  await press(page, "Run comparison");
  assert.equal(await page.locator("#thermo-chart circle").count(), 2);
  await page.setViewportSize({ width: 480, height: 800 });
  assert.equal(
    await page.evaluate(
      () => document.documentElement.scrollWidth <= innerWidth,
    ),
    true,
  );
});
test("Keep an exact PDF passage and reopen its page from the comparison", async (t) => {
  const page = await fixture(t);
  await navigate(page, "Compare evidence");
  await page
    .getByRole("button", { name: "Choose passage", exact: true })
    .first()
    .click();
  await page.getByLabel("Notebook", { exact: true }).selectOption("book-a");
  await page.getByRole("button", { name: /The coastal water study/ }).click();
  await press(page, "Read PDF page");
  await press(page, "Use passage from this page");
  await page
    .locator("#exercise blockquote")
    .filter({ hasText: "The measured level rose." })
    .waitFor();
  await press(page, "View source");
  await page
    .locator("#pdf-text mark")
    .filter({ hasText: "The measured level rose." })
    .waitFor();
  await press(page, "Close library");
});

test("Start with the Reader selection and save a source-linked Page", async (t) => {
  const requests = [];
  const context = {
    exercise: "rebuild",
    notebookID: "book-a",
    notebookTitle: "Coast",
    source: {
      id: "source-a",
      title: "The coastal water study",
      quote: "The inlet opens when the pressure drops.",
      page: 2,
    },
  };
  const page = await fixture(t, context, requests);
  await page.getByLabel("Focus question").fill("Why does the inlet open?");
  await page.getByLabel("Parts, one per line (2–8)").fill("Pressure\nInlet");
  await press(page, "Start reconstruction");
  await page.getByLabel("Relationship").fill("opens");
  await press(page, "Add arrow");
  await press(page, "Save as Page");
  await page.waitForFunction(() => !document.querySelector("#shell").inert);
  const write = requests.find((m) => m.op === "createPage");
  assert.deepEqual(write.sourceIDs, ["source-a"]);
  assert.match(write.value, /foreverlm:\/\/source\/source-a\?page=3/);
  assert.match(write.value, /Pressure → opens → Inlet/);
  assert.ok(
    Buffer.from(write.illustration, "base64")
      .subarray(1, 4)
      .equals(Buffer.from("PNG")),
  );
  assert.ok(requests.some((m) => m.op === "search" && m.id === "book-a"));
});

test("Open the Reader at the cited PDF page and save the prediction sketch", async (t) => {
  const requests = [];
  const page = await fixture(t, {}, requests);
  await pick(page, "Choose a library figure", 0, true);
  await page.getByLabel("Your prediction in words").fill("The water will rise");
  await press(page, "Reveal and compare");
  await press(page, "Save as Page");
  await page.waitForFunction(() => !document.querySelector("#shell").inert);
  const write = requests.find((m) => m.op === "createPage");
  assert.ok(write?.illustration?.startsWith("iVBOR"));
  assert.match(write.value, /The water will rise/);
  await navigate(page, "Compare evidence");
  await page
    .getByRole("button", { name: "Choose passage", exact: true })
    .first()
    .click();
  await page.getByRole("button", { name: /The coastal water study/ }).click();
  await press(page, "Read PDF page");
  await press(page, "Use passage from this page");
  await press(page, "View source");
  await press(page, "Open in Reader");
  const opened = requests.find((m) => m.op === "openReader");
  assert.equal(opened.id, "source-a");
  assert.equal(opened.page, 1);
  assert.equal(opened.quote, "The measured level rose.");
});

test("Evidence, transfer, and model Pages carry the learner's reasoning", async (t) => {
  const requests = [];
  const page = await fixture(t, {}, requests);
  for (const [name, label, thought, id] of [
    [
      "Compare evidence",
      "Your initial judgment",
      "Their starting conditions differ.",
      "compare",
    ],
    [
      "Transfer an idea",
      "What rule carries from one to the other?",
      "Compare rates of flow.",
      "transfer",
    ],
    [
      "Change a model",
      "How will this trace differ from an immediate thermostat?",
      "A delayed signal should overshoot.",
      "model",
    ],
  ]) {
    await navigate(page, name);
    await page.getByLabel(label).fill(thought);
    if (id === "model") await press(page, "Run comparison");
    await press(page, "Save as Page");
    await page.waitForFunction(() => !document.querySelector("#shell").inert);
    const saved = requests.find((m) => m.op === "createPage" && m.id === id);
    assert.ok(saved?.value.includes(thought));
    assert.equal(Boolean(saved.illustration), id === "model");
  }
});

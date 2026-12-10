import assert from "node:assert/strict";
import test from "node:test";
import { HANDLED_FILES, PENDING_FILES, runVectorFile, vectorFileNames } from "./sync-vectors.mjs";

const names = vectorFileNames();

test("every shared vector file has a JavaScript check", () => {
  assert.deepEqual(names, [...HANDLED_FILES, ...Object.keys(PENDING_FILES)].sort());
});

for (const name of names) {
  const scope = Object.hasOwn(PENDING_FILES, name) ? "fixture shape" : "sync behavior";
  test(`${name} ${scope}`, async () => {
    const report = await runVectorFile(name);
    assert.ok(report.cases > 0);
    assert.deepEqual(report.failures, []);
  });
}

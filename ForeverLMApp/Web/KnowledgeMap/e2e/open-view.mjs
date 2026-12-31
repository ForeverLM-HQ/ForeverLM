// A canvas opens on its cards, also when stacks stand too far apart to show
// whole, and Back to Content comes back to them.
//
//   npm run e2e:open-view            # needs Playwright's Chromium
import assert from 'node:assert/strict'
import { createRequire } from 'node:module'

const { chromium } = createRequire(import.meta.url)('playwright')
const url = new URL('../../../App/KnowledgeMapResources/knowledge-map.html', import.meta.url).href
const nodes = [], placements = {}
const put = (ref, x, y) => { nodes.push({ ref, kind: 'figure', type: 'figure', slide: true, title: ref, sub: '', detail: [], shore: '', h: 135 }); placements[ref] = { x, y, w: 720, h: 405, at: 1 } }
for (let i = 0; i < 60; i++) put('a' + i, (i % 10) * 4000, Math.floor(i / 10) * 4000)
for (let i = 0; i < 7; i++) put('b' + i, 514680 + i * 3000, 0)

const browser = await chromium.launch()
try {
  const page = await browser.newPage({ viewport: { width: 1400, height: 900 } })
  const errors = []
  page.on('pageerror', (error) => errors.push(String(error)))
  await page.addInitScript(() => { window.posts = []; window.webkit = { messageHandlers: { knowledgeMap: { postMessage: (message) => window.posts.push(JSON.parse(JSON.stringify(message))) } } } })
  await page.goto(url)
  const view = () => page.evaluate(() => window.posts.filter((p) => p.type === 'view').pop())
  await page.evaluate(({ nodes, layout }) => { const map = window.knowledgeMap; map.setContent({ nodes, links: [], notebooks: [] }); map.setLayout(layout) }, { nodes, layout: { version: 1, placements, regions: {}, edges: {}, removed: {} } })
  await page.waitForTimeout(700)
  const opened = await view()
  assert.equal(opened.empty, false, 'opens on cards')
  assert.equal(opened.visibleRefs.filter((ref) => ref[0] === 'a').length, 60, 'where most of them are')

  // Out into the gap, then back.
  await page.evaluate(() => { window.posts.length = 0; window.knowledgeMap.focus(['b3']) })
  await page.waitForTimeout(900)
  assert.ok((await view()).visibleRefs.includes('b3'))
  await page.evaluate(() => { window.posts.length = 0; window.knowledgeMap.fit() })
  await page.waitForTimeout(900)
  assert.equal((await view()).visibleRefs.filter((ref) => ref[0] === 'a').length, 60)
  assert.deepEqual(errors, [])
  console.log('ok: a canvas opens on its cards, and Back to Content finds them')
} finally { await browser.close() }

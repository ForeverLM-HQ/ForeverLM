// ⌘C, ⌘X and ⌘V on the canvas: what the page asks the Mac for, and what it does
// with the cards the Mac set down.
//
//   npm run e2e:copy-paste            # needs Playwright's Chromium
import assert from 'node:assert/strict'
import { createRequire } from 'node:module'

const { chromium } = createRequire(import.meta.url)('playwright')
const url = new URL('../../../App/KnowledgeMapResources/knowledge-map.html', import.meta.url).href
const idea = (n) => ({ ref: 'idea:' + n, kind: 'idea', type: 'idea', title: 'Card ' + n, sub: 'Idea', detail: [], shore: '' })
const spots = { 'idea:1': { x: 0, y: 0, at: 1 }, 'idea:2': { x: 400, y: 0, at: 1 } }
const region = { r1: { name: 'Group', x: -60, y: 400, w: 400, h: 300, color: '#1D9E75', at: 1 } }
const layout = (placements) => ({ version: 1, regions: region, removed: {}, edges: {}, placements })

const browser = await chromium.launch()
try {
  const page = await browser.newPage({ viewport: { width: 1000, height: 700 } })
  const posts = [], errors = []
  page.on('pageerror', (error) => errors.push(String(error)))
  await page.exposeFunction('__mac', (message) => { posts.push(message) })
  await page.addInitScript(() => { window.webkit = { messageHandlers: { knowledgeMap: { postMessage: (message) => window.__mac(JSON.parse(JSON.stringify(message))) } } } })
  await page.goto(url)
  const call = (method, ...args) => page.evaluate(([name, values]) => window.knowledgeMap[name](...values), [method, args])
  const asked = (type) => posts.filter((post) => post.type === type)
  await call('setContent', { nodes: [idea(1), idea(2), idea(3)], links: [], notebooks: [] })
  await call('setLayout', layout(spots))
  await page.waitForTimeout(600)

  // Nothing chosen: nothing is asked for.
  await page.locator('canvas').first().focus()
  await page.keyboard.press('Meta+c')
  assert.equal(asked('copyRequested').length, 0)

  await page.keyboard.press('Meta+a')
  await page.keyboard.press('Meta+c')
  await page.keyboard.press('Meta+x')
  await page.waitForTimeout(100)
  assert.deepEqual(asked('copyRequested').map(({ refs, cut }) => [refs.sort(), cut]), [[['idea:1', 'idea:2'], false], [['idea:1', 'idea:2'], true]])

  await call('selectRegion', 'r1')
  await page.keyboard.press('Meta+c')
  await page.waitForTimeout(100)
  assert.deepEqual([asked('copyRequested').at(-1).refs, asked('copyRequested').at(-1).region], [[], 'r1'])

  // ⌘V says where the pointer is on the plane.
  await page.mouse.move(300, 200)
  await page.keyboard.press('Meta+v')
  await page.waitForTimeout(100)
  const { camera } = await call('drawn')
  const spot = asked('pasteRequested').at(-1)
  assert.ok(Math.abs(spot.wx - (300 - camera.ox) / camera.scale) < 1 && Math.abs(spot.wy - (200 - camera.oy) / camera.scale) < 1)

  // What was pasted out of view is selected and brought into it.
  await call('setLayout', layout({ ...spots, 'idea:3': { x: 6000, y: 4000, at: 2 } }))
  await call('landed', ['idea:3', 'idea:gone'])
  await page.waitForTimeout(900)
  assert.deepEqual(asked('selection').at(-1).refs, ['idea:3'])
  const after = await call('drawn'), card = after.cards['idea:3']
  const x = card.x * after.camera.scale + after.camera.ox, y = card.y * after.camera.scale + after.camera.oy
  assert.ok(x >= 0 && y >= 0 && x < 1000 && y < 700, `in view, not at ${Math.round(x)}, ${Math.round(y)}`)
  assert.deepEqual(errors, [])
  console.log('copy and paste: ok')
} finally {
  await browser.close()
}

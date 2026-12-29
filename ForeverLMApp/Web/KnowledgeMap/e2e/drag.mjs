// Dragging a slide with its stack on a canvas of hundreds of slides: each move
// of the pointer is answered at once, and the stack lands where it is let go
// with every slide in it.
//
//   npm run e2e:drag                 # needs Playwright's Chromium
import assert from 'node:assert/strict'
import { createRequire } from 'node:module'

const { chromium } = createRequire(import.meta.url)('playwright')
const url = new URL('../../../App/KnowledgeMapResources/knowledge-map.html', import.meta.url).href
// Far above what a move takes (about 5 ms), far below what it took when every
// card asked again which cards its stack holds (about 300 ms).
const LIMIT = 60

const nodes = [], placements = {}, regions = {}
// `within`: the slide whose box it stands in, as the app writes it down.
const put = (ref, x, y, w, within) => { nodes.push({ ref, kind: 'figure', type: 'figure', slide: true, title: ref, sub: '', detail: [], shore: '', h: 135 }); placements[ref] = { x, y, w, h: w * 9 / 16, at: 1, ...(within ? { box: 'r' + within } : {}) } }
const box = (slide, x, y, w, h, collapsed) => { regions['r' + slide] = { id: 'r' + slide, name: '', color: '#888780', slide, x, y, w, h, ...(collapsed ? { collapsed } : {}) } }
for (let t = 0; t < 20; t++) {
  const X = (t % 5) * 2400, Y = Math.floor(t / 5) * 2600
  put('s' + t, X, Y, 720); box('s' + t, X, Y + 465, 2200, 1500, t % 3 === 2)
  for (let i = 0; i < 6; i++) {
    const x = X + 50 + i * 355, y = Y + 525, ref = 's' + t + '-' + i
    put(ref, x, y, 295, 's' + t); box(ref, x, y + 226, 330, 1000, i % 2 === 1)
    for (let j = 0; j < 4; j++) put(ref + '-' + j, x + 20, y + 286 + j * 190, 295, ref)
  }
}

const browser = await chromium.launch()
try {
  const page = await browser.newPage({ viewport: { width: 1400, height: 900 } })
  const errors = []
  page.on('pageerror', (error) => errors.push(String(error)))
  await page.addInitScript(() => { window.posts = []; window.webkit = { messageHandlers: { knowledgeMap: { postMessage: (message) => window.posts.push(JSON.parse(JSON.stringify(message))) } } } })
  await page.goto(url)
  const got = await page.evaluate(async ({ nodes, layout }) => {
    const map = window.knowledgeMap, canvas = document.getElementById('map')
    const rest = (ms) => new Promise((done) => setTimeout(done, ms))
    map.setContent({ nodes, links: [], notebooks: [] }); map.setLayout(layout); map.fit(); await rest(900)
    const { cards, camera } = map.drawn(), card = cards.s0
    const x = (card.x + card.w / 2) * camera.scale + camera.ox, y = (card.y + card.h / 2) * camera.scale + camera.oy
    const send = (type, px, py) => canvas.dispatchEvent(new PointerEvent(type, { clientX: px, clientY: py, pointerId: 1, bubbles: true, button: 0, metaKey: true }))
    const times = []
    send('pointerdown', x, y)
    for (let i = 1; i <= 12; i++) {
      const start = performance.now()
      send('pointermove', x - i * 4, y - i * 3)
      times.push(performance.now() - start)
      await rest(16)
    }
    send('pointerup', x - 48, y - 36)
    const post = window.posts.filter((p) => p.type === 'branchMoved').pop()
    return { median: times.sort((a, b) => a - b)[6], items: post && post.items, by: [-48 / camera.scale, -36 / camera.scale] }
  }, { nodes, layout: { version: 1, placements, regions, edges: {}, removed: {} } })
  assert.deepEqual(errors, [])
  assert.equal(got.items.length, 31, 'the slide and the 30 under it')
  for (const { ref, x, y } of got.items) {
    assert.ok(/^s0(-|$)/.test(ref), ref + ' is of this stack')
    assert.ok(Math.abs(x - placements[ref].x - got.by[0]) < 1 && Math.abs(y - placements[ref].y - got.by[1]) < 1, ref + ' came along')
  }
  assert.ok(got.median < LIMIT, 'a move took ' + got.median.toFixed(1) + ' ms')
  console.log('Dragging a stack: ' + got.median.toFixed(1) + ' ms a move')
} finally { await browser.close() }

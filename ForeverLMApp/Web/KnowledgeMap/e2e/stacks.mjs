// A stack keeps its own slides wherever it is dropped: a folded one takes none
// of the slides it is let go over, and loses none to an open stack there.
//
//   npm run e2e:stacks               # needs Playwright's Chromium
import assert from 'node:assert/strict'
import { createRequire } from 'node:module'

const { chromium } = createRequire(import.meta.url)('playwright')
const url = new URL('../../../App/KnowledgeMapResources/knowledge-map.html', import.meta.url).href

const build = (says) => {
  const nodes = [], placements = {}, regions = {}
  const put = (ref, x, y, w, within) => { nodes.push({ ref, kind: 'figure', type: 'figure', slide: true, title: ref, sub: '', detail: [], shore: '', h: 135 }); placements[ref] = { x, y, w, h: w * 9 / 16, at: 1, ...(says && within ? { box: 'r' + within } : {}) } }
  const box = (slide, x, y, w, h, collapsed) => { regions['r' + slide] = { id: 'r' + slide, name: '', color: '#888780', slide, x, y, w, h, ...(collapsed ? { collapsed } : {}) } }
  // An open stack, and a folded one that opens far wider, with a level more.
  put('a', 0, 0, 720); box('a', 0, 465, 1400, 700)
  for (let i = 0; i < 6; i++) put('a' + i, 50 + (i % 3) * 325, 525 + Math.floor(i / 3) * 200, 295, 'a')
  put('b', 6000, 0, 720); box('b', 6000, 465, 3000, 1600, true)
  for (let i = 0; i < 6; i++) {
    put('b' + i, 6050 + i * 480, 525, 295, 'b'); box('b' + i, 6050 + i * 480, 751, 450, 1000, true)
    for (let j = 0; j < 4; j++) put('b' + i + j, 6100 + i * 480, 811 + j * 200, 295, 'b' + i)
  }
  put('free', 2600, 900, 720)
  return { nodes, layout: { version: 1, placements, regions, edges: {}, removed: {} } }
}
const under = (layout, slide) => Object.keys(layout.placements).filter((ref) => ref !== slide && ref[0] === slide).sort()

const browser = await chromium.launch()
try {
  for (const says of [true, false]) {
    const page = await browser.newPage({ viewport: { width: 1400, height: 900 } })
    const errors = []
    page.on('pageerror', (error) => errors.push(String(error)))
    await page.addInitScript(() => { window.posts = []; window.webkit = { messageHandlers: { knowledgeMap: { postMessage: (message) => window.posts.push(JSON.parse(JSON.stringify(message))) } } } })
    await page.goto(url)
    const { nodes, layout } = build(says)
    // Drags a slide by (dx, dy) in the plane's points, writes what the page
    // posts into the layout as the app does, and gives the page the result.
    const drag = async (ref, dx, dy) => {
      const post = await page.evaluate(async ({ ref, dx, dy }) => {
        const map = window.knowledgeMap, canvas = document.getElementById('map')
        const rest = (ms) => new Promise((done) => setTimeout(done, ms))
        map.fit(); await rest(700)
        const { cards, camera } = map.drawn(), card = cards[ref]
        const x = (card.x + card.w / 2) * camera.scale + camera.ox, y = (card.y + card.h / 2) * camera.scale + camera.oy
        const send = (type, px, py) => canvas.dispatchEvent(new PointerEvent(type, { clientX: px, clientY: py, pointerId: 1, bubbles: true, button: 0, metaKey: true }))
        window.posts.length = 0
        send('pointerdown', x, y)
        for (let i = 1; i <= 8; i++) { send('pointermove', x + dx * camera.scale * i / 8, y + dy * camera.scale * i / 8); await rest(16) }
        send('pointerup', x + dx * camera.scale, y + dy * camera.scale)
        return window.posts.filter((p) => p.type === 'branchMoved').pop()
      }, { ref, dx, dy })
      assert.ok(post, ref + ' was moved')
      for (const { ref: card, ...item } of post.items) {
        const { box, ...spot } = item
        Object.assign(layout.placements[card], spot)
        if (box === '') delete layout.placements[card].box; else if (box) layout.placements[card].box = box
      }
      for (const r of post.regions) layout.regions[r.id] = r
      await page.evaluate((layout) => window.knowledgeMap.setLayout(layout), layout)
      return post
    }
    const drawn = () => page.evaluate(() => Object.keys(window.knowledgeMap.drawn().cards).sort())
    await page.evaluate(({ nodes, layout }) => { const map = window.knowledgeMap; map.setContent({ nodes, links: [], notebooks: [] }); map.setLayout(layout) }, { nodes, layout })
    const open = ['a', ...under(layout, 'a'), 'b', 'free'].sort()
    assert.deepEqual(await drawn(), open)

    // Left of the open stack, so the room it opens in covers all of it and the free slide.
    const first = await drag('b', -7000, 300)
    const moved = first.items.filter((item) => item.x !== undefined && ('x' in item)).map((item) => item.ref)
    for (const ref of ['b', ...under(layout, 'b')]) assert.ok(moved.includes(ref), ref + ' came along')
    assert.deepEqual(await drawn(), open, 'no slide it lies over is folded away with it')
    for (const ref of under(layout, 'a')) assert.equal(layout.placements[ref].box, 'ra', ref + ' stays under a')
    for (const ref of under(layout, 'b')) assert.equal(layout.placements[ref].box, ref.length === 2 ? 'rb' : 'r' + ref.slice(0, 2), ref + ' stays under its slide')
    assert.equal(layout.placements.free.box, undefined)

    // And away again: its own slides come, and nothing else.
    const was = structuredClone(layout.placements)
    await drag('b', 0, 3000)
    for (const ref of Object.keys(was)) {
      const by = layout.placements[ref].y - was[ref].y
      assert.ok(Math.abs(by - (ref[0] === 'b' ? 3000 : 0)) < 1, ref + ' moved by ' + by)
    }
    assert.deepEqual(await drawn(), open)

    // A slide taken out of its stack is under it no more.
    await drag('a5', 4000, -300)
    assert.equal(layout.placements.a5.box, undefined)
    assert.deepEqual(errors, [])
    await page.close()
  }
  console.log('ok: a stack keeps its own slides wherever it is dropped')
} finally { await browser.close() }

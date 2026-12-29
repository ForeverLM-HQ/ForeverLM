// A link to one card (`foreverlm.com/open/canvas/<id>#<card>`): the Mac opens
// the canvas and asks the page to show the card, often before its cards are here.
//
//   npm run e2e:card-link            # needs Playwright's Chromium
import assert from 'node:assert/strict'
import { createRequire } from 'node:module'

const { chromium } = createRequire(import.meta.url)('playwright')
const url = new URL('../../../App/KnowledgeMapResources/knowledge-map.html', import.meta.url).href
const idea = (n) => ({ ref: 'idea:' + n, kind: 'idea', type: 'idea', title: 'Card ' + n, sub: 'Idea', detail: [], shore: '' })
const cards = Array.from({ length: 12 }, (_, i) => idea(i + 1))
const content = { nodes: cards, links: [], notebooks: [] }
const layout = () => ({
  version: 1, regions: {}, removed: {}, edges: {},
  placements: Object.fromEntries(cards.map((card, i) => [card.ref, { x: (i % 4) * 1500, y: Math.floor(i / 4) * 1200, at: 1 }])),
})

const browser = await chromium.launch()
try {
  const open = async () => {
    const page = await browser.newPage({ viewport: { width: 1000, height: 700 } })
    const posts = [], errors = []
    page.on('pageerror', (error) => errors.push(String(error)))
    await page.exposeFunction('__mac', (message) => { posts.push(message) })
    await page.addInitScript(() => { window.webkit = { messageHandlers: { knowledgeMap: { postMessage: (message) => window.__mac(JSON.parse(JSON.stringify(message))) } } } })
    await page.goto(url)
    const call = (method, ...args) => page.evaluate(([name, values]) => window.knowledgeMap[name](...values), [method, args])
    // Whether the card is whole and in the middle of the window, near enough to read.
    const shown = async (ref) => {
      await page.waitForTimeout(900)
      const { cards: at, camera } = await call('drawn')
      assert.ok(at[ref], `${ref} is drawn`)
      const x = (at[ref].x + at[ref].w / 2) * camera.scale + camera.ox, y = (at[ref].y + at[ref].h / 2) * camera.scale + camera.oy
      assert.ok(Math.abs(x - 500) < 60 && Math.abs(y - 350) < 60, `${ref} is in the middle, not at ${Math.round(x)}, ${Math.round(y)}`)
      assert.ok(camera.scale > 0.5, `${ref} is near enough to read, at ${camera.scale}`)
      assert.deepEqual(errors, [])
    }
    return { page, posts, call, shown }
  }

  // The canvas was open already.
  let map = await open()
  await map.call('setContent', content); await map.call('setLayout', layout())
  await map.page.waitForTimeout(300)
  await map.call('focus', ['idea:12'], null)
  await map.shown('idea:12')

  // Asked before the canvas has anything on it, whichever half comes first.
  for (const order of [['setContent', 'setLayout'], ['setLayout', 'setContent']]) {
    map = await open()
    await map.call('focus', ['idea:7'], null)
    for (const half of order) { await map.call(half, half === 'setLayout' ? layout() : content); await map.page.waitForTimeout(100) }
    await map.shown('idea:7')
    // It happens once: the view is the learner's from here.
    await map.call('fit'); await map.page.waitForTimeout(900)
    const { camera } = await map.call('drawn')
    await map.call('setLayout', layout()); await map.page.waitForTimeout(500)
    assert.deepEqual((await map.call('drawn')).camera, camera, 'the view stays')
  }

  // The window takes its size after the flight has begun, or after it landed.
  for (const wait of [100, 900]) {
    map = await open()
    await map.page.setViewportSize({ width: 520, height: 400 })
    await map.call('setContent', content); await map.call('setLayout', layout())
    await map.page.waitForTimeout(300)
    await map.call('focus', ['idea:7'], null); await map.page.waitForTimeout(wait)
    await map.page.setViewportSize({ width: 1000, height: 700 })
    await map.shown('idea:7')
  }

  // The canvas comes back over two displays: the view it was left at does not
  // take the place of the card, and the host is told the view as it is.
  for (const wait of [100, 900]) {
    map = await open()
    await map.call('setContent', content); await map.call('setLayout', layout())
    await map.page.waitForTimeout(300)
    await map.call('focus', ['idea:7'], null); await map.page.waitForTimeout(wait)
    await map.call('setLink', { edge: 'right', gap: 0, keepsView: true, peer: { x: 1000, y: 0, w: 1000, h: 700 } })
    await map.call('setCamera', { scale: 0.2, ox: 0, oy: 0, restores: true })
    await map.shown('idea:7')
    const { camera } = await map.call('drawn')
    const told = map.posts.filter((post) => post.type === 'camera').at(-1)
    assert.ok(told && told.scale === camera.scale && told.ox === camera.ox && told.oy === camera.oy, 'the host has the view')
    // The other window's own pan still leads.
    await map.call('setCamera', { scale: 0.2, ox: 5, oy: 6 }); await map.page.waitForTimeout(300)
    assert.deepEqual((await map.call('drawn')).camera, { scale: 0.2, ox: 5, oy: 6 })
  }

  // The card moves as its layout settles: the view goes with it, until the
  // learner moves the view.
  map = await open()
  await map.call('setContent', content); await map.call('setLayout', layout())
  await map.page.waitForTimeout(300)
  await map.call('focus', ['idea:7'], null); await map.page.waitForTimeout(900)
  const moved = layout(); moved.placements['idea:7'].x += 4000
  await map.call('setLayout', moved); await map.page.waitForTimeout(600)
  await map.shown('idea:7')
  await map.page.mouse.click(200, 200)
  const pressed = (await map.call('drawn')).camera
  await map.call('setLayout', layout()); await map.page.waitForTimeout(700)
  assert.deepEqual((await map.call('drawn')).camera, pressed, 'a press ends it')
  await map.call('focus', ['idea:7'], null); await map.page.waitForTimeout(900)
  await map.call('pinch', 0.5, 300, 300); await map.page.waitForTimeout(100)
  const own = (await map.call('drawn')).camera
  await map.call('setLayout', layout()); await map.page.waitForTimeout(700)
  assert.deepEqual((await map.call('drawn')).camera, own, 'the view is the learner\u2019s')

  // In a folded region: the region opens.
  map = await open()
  const folded = layout()
  folded.regions.r = { x: 2900, y: 1100, w: 700, h: 600, name: 'Folded', collapsed: true, at: 1 }
  await map.call('setContent', content); await map.call('setLayout', folded)
  await map.page.waitForTimeout(300)
  await map.call('focus', ['idea:7'], null)
  await map.shown('idea:7')
  assert.ok(map.posts.some((post) => post.type === 'regionCollapsed' && post.collapsed === false), 'the region is opened')

  // Under a card that is shut: that card opens, and the one above it.
  map = await open()
  const shut = layout()
  shut.edges = { a: { from: 'idea:1', to: 'idea:2', tree: true, at: 1 }, b: { from: 'idea:2', to: 'idea:7', tree: true, at: 1 } }
  shut.placements['idea:1'].closed = true; shut.placements['idea:2'].closed = true
  await map.call('setContent', content); await map.call('setLayout', shut)
  await map.page.waitForTimeout(300)
  await map.call('focus', ['idea:7'], null)
  await map.shown('idea:7')
  console.log('ok: a link to a card shows it')
} finally {
  await browser.close()
}

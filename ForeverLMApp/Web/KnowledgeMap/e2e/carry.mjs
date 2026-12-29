// Slides dragged out of one canvas and let go on another in another window: two
// pages, with a stand-in for the Mac between them (`KnowledgeMapCarriedCards`).
//
//   npm run e2e:carry                 # needs Playwright's Chromium
import assert from 'node:assert/strict'
import { createRequire } from 'node:module'

const { chromium } = createRequire(import.meta.url)('playwright')
const url = new URL('../../../App/KnowledgeMapResources/knowledge-map.html', import.meta.url).href
const W = 1000, H = 700
const slide = (n) => ({ ref: 'slide:' + n, kind: 'figure', type: 'figure', title: 'Slide ' + n, sub: '', detail: [], shore: '', slide: true, h: 135 })
const put = (x, y, more) => ({ x, y, w: 240, h: 135, at: 1, ...more })
const spots = { 'slide:1': put(0, 0), 'slide:2': put(0, 180, { box: 'r1' }), 'slide:3': put(900, 0) }
const regions = { r1: { name: '', slide: 'slide:1', x: 0, y: 160, w: 240, h: 180, color: '#888888', at: 1 } }

const browser = await chromium.launch()
try {
  const errors = []
  const open = async (layout, answer) => {
    const page = await browser.newPage({ viewport: { width: W, height: H } })
    const posts = []
    page.on('pageerror', (error) => errors.push(String(error)))
    await page.exposeFunction('__mac', (message) => { posts.push(message); answer?.(message) })
    await page.addInitScript(() => { window.webkit = { messageHandlers: { knowledgeMap: { postMessage: (message) => window.__mac(JSON.parse(JSON.stringify(message))) } } } })
    await page.goto(url)
    const call = (method, ...args) => page.evaluate(([name, values]) => window.knowledgeMap[name](...values), [method, args])
    await call('setContent', { nodes: [slide(1), slide(2), slide(3)], links: [], notebooks: [] })
    await call('setLayout', { version: 1, regions: {}, removed: {}, edges: {}, placements: {}, ...layout })
    await page.waitForTimeout(700)
    return { page, posts, call, asked: (type) => posts.filter((post) => post.type === type) }
  }
  // The other canvas is in a window right of the first: page point x - W there.
  const pointer = { x: 0, y: 0 }
  let from
  const to = await open({ placements: {} })
  from = await open({ placements: spots, regions }, (message) => {
    if (message.type === 'carryMoved') {
      const over = pointer.x > W
      from.call('carriedAway', over)
      to.call('carriedOver', over ? { x: pointer.x - W, y: pointer.y } : null)
    }
    if (message.type === 'carryPicture') to.call('carriedOver', message)
  })
  const move = async (x, y) => { Object.assign(pointer, { x, y }); await from.page.mouse.move(x, y); await from.page.waitForTimeout(60) }
  const before = await from.call('drawn')
  const at = (ref, d = before) => { const c = d.cards[ref]; return [(c.x + 50) * d.camera.scale + d.camera.ox, (c.y + 40) * d.camera.scale + d.camera.oy] }
  const blank = await to.page.screenshot()

  const [x, y] = at('slide:1')
  await move(x, y)
  await from.page.mouse.down()
  await move(x + 40, y + 10)
  assert.notEqual((await from.call('drawn')).cards['slide:1'].x, before.cards['slide:1'].x, 'carried here first')
  await move(W + 300, 300)
  await move(W + 500, 350)
  await from.page.waitForTimeout(200)

  // Over the other canvas: back in place here, a picture under the pointer there.
  assert.deepEqual((await from.call('drawn')).cards, before.cards)
  const shown = from.asked('carryPicture')
  assert.equal(shown.length, 1)
  assert.ok(shown[0].picture.startsWith('data:image/png') && shown[0].w > 0 && shown[0].gx > 0)
  assert.ok(!(await to.page.screenshot({ path: process.env.SHOT })).equals(blank), 'the other canvas shows what is carried')

  await from.page.mouse.up()
  await from.page.waitForTimeout(100)
  const drop = from.asked('carryDropped')
  assert.equal(drop.length, 1)
  assert.deepEqual([drop[0].refs.sort(), drop[0].chosen, drop[0].region, drop[0].move], [['slide:1', 'slide:2'], ['slide:1'], null, false])
  assert.ok(Math.abs(drop[0].grab.x - 50) < 1 && Math.abs(drop[0].grab.y - 40) < 1, 'held where it was pressed')
  assert.deepEqual([from.asked('placed').length, from.asked('regionChanged').length], [0, 0], 'nothing is written here')
  await to.call('carriedOver', null)
  await to.page.waitForTimeout(100)
  assert.ok((await to.page.screenshot()).equals(blank), 'and it is gone again')

  // Back over its own canvas it is an ordinary drag, and ⌘ at the end moves.
  await move(x, y)
  await from.page.mouse.down()
  await move(x + 40, y + 10)
  await move(W + 300, 300)
  await move(W + 320, 300)
  await move(x + 200, y + 20)
  await from.page.waitForTimeout(60)
  assert.equal(from.asked('carryEnded').length, 1)
  assert.notEqual((await from.call('drawn')).cards['slide:1'].x, before.cards['slide:1'].x)
  await move(W + 300, 300)
  await move(W + 310, 300)
  await from.page.keyboard.down('Meta')
  await from.page.mouse.up()
  await from.page.keyboard.up('Meta')
  await from.page.waitForTimeout(100)
  assert.equal(from.asked('carryDropped').at(-1).move, true)
  assert.deepEqual((await from.call('drawn')).cards, before.cards)
  assert.deepEqual(errors, [])
  console.log('carry to another canvas: ok')
} finally {
  await browser.close()
}

// Two people on one shared canvas: the page the Mac loads, twice, each with a
// stand-in for its Mac (the layout merged entry by entry, as
// KnowledgeMapLayout.merged does) and a relay with live.foreverlm.com's rules.
//
//   npm run e2e                 # needs Playwright's Chromium
//   npm run e2e -- <folder>     # also saves what each of them sees
//   FOREVERLM_RELAY=wss://live.foreverlm.com npm run e2e   # through the real relay, in a room of its own
import assert from 'node:assert/strict'
import { createRequire } from 'node:module'
import { join } from 'node:path'

const { chromium } = createRequire(import.meta.url)('playwright')
const page = new URL('../../../App/KnowledgeMapResources/knowledge-map.html', import.meta.url).href
const pictures = process.argv[2]
const realRelay = process.env.FOREVERLM_RELAY
const relayURL = realRelay ?? 'wss://live.test'
const spaceKey = Buffer.from(realRelay ? crypto.getRandomValues(new Uint8Array(32)) : new Uint8Array(32).fill(9)).toString('base64url')
const sockets = new Set()

function relay(route) {
  const members = sockets.size
  for (const other of sockets) other.send(JSON.stringify({ t: 'joined' }))
  sockets.add(route)
  route.onMessage((data) => { if (typeof data !== 'string') for (const other of sockets) if (other !== route) other.send(data) })
  route.onClose(() => sockets.delete(route))
  route.send(JSON.stringify({ t: 'hello', epoch: 'e', seed: members === 0, peers: members }))
}

const FAMILIES = { placements: 'p:', regions: 'r:', edges: 'e:' }
function merge(mine, theirs) {
  const out = { version: 1, placements: {}, regions: {}, edges: {}, removed: {} }
  for (const layout of [mine, theirs]) for (const [key, at] of Object.entries(layout.removed || {})) out.removed[key] = Math.max(at, out.removed[key] || 0)
  for (const [family, mark] of Object.entries(FAMILIES)) {
    for (const layout of [mine, theirs]) for (const [id, entry] of Object.entries(layout[family] || {})) {
      if ((out.removed[mark + id] || 0) >= entry.at) continue
      if (!out[family][id] || entry.at > out[family][id].at) out[family][id] = entry
    }
    for (const id of Object.keys(out[family])) delete out.removed[mark + id]
  }
  return out
}

class Mac {
  constructor(name, layout, cards) { Object.assign(this, { name, layout, cards, posts: [], peers: [], clock: 100 }) }
  async open(browser) {
    this.page = await browser.newPage({ viewport: { width: 1000, height: 700 }, deviceScaleFactor: pictures ? 2 : 1 })
    this.page.on('pageerror', (error) => this.posts.push({ type: 'error', message: String(error) }))
    if (!realRelay) await this.page.routeWebSocket(/live\.test/, relay)
    await this.page.exposeFunction('__mac', (message) => this.hear(message))
    await this.page.addInitScript(() => { window.webkit = { messageHandlers: { knowledgeMap: { postMessage: (message) => window.__mac(JSON.parse(JSON.stringify(message))) } } } })
    await this.page.goto(page)
    await this.show()
  }
  call(method, ...args) { return this.page.evaluate(([name, values]) => window.knowledgeMap[name](...values), [method, args]) }
  async show() {
    await this.call('setContent', { nodes: this.cards, links: [], notebooks: [] })
    await this.call('setLayout', this.layout)
  }
  join() { return this.call('liveJoin', { spaceKey, roomName: 'canvas:c1', relayURL, me: { id: this.name, name: this.name } }) }
  async write(change) {
    const at = ++this.clock
    const delta = { placements: {}, regions: {}, edges: {}, removed: {} }
    change(delta, at)
    this.layout = merge(this.layout, delta)
    await this.call('liveLayout', delta, false)
    await this.call('setLayout', this.layout)
  }
  async hear(message) {
    this.posts.push(message)
    if (message.type === 'placed') await this.write((delta, at) => { for (const { ref, x, y } of message.items) delta.placements[ref] = { ...this.layout.placements[ref], x, y, at } })
    if (message.type === 'liveWanted') { await this.call('liveCards', this.cards); await this.call('liveLayout', this.layout, true) }
    if (message.type === 'liveCards') {
      const known = new Set(this.cards.map((card) => card.ref))
      this.cards = this.cards.concat(JSON.parse(message.cards).filter((card) => !known.has(card.ref)))
      await this.show()
    }
    if (message.type === 'liveLayout') {
      const theirs = JSON.parse(message.layout)
      this.layout = merge(this.layout, theirs)
      await this.call('setLayout', this.layout)
      if (message.last) await this.call('liveLayout', this.layout, false)
    }
    if (message.type === 'livePeers') this.peers = message.peers
  }
  drawn() { return this.call('drawn') }
  async at(ref) {
    const { cards, camera } = await this.drawn(), card = cards[ref]
    return { x: (card.x + 60) * camera.scale + camera.ox, y: (card.y + 60) * camera.scale + camera.oy }
  }
  picture(name) { return pictures ? this.page.screenshot({ path: join(pictures, name + '.png') }) : null }
}

async function until(what, check) {
  const end = Date.now() + 5000
  for (;;) {
    if (await check()) return
    if (Date.now() > end) assert.fail('Never happened: ' + what)
    await new Promise((resolve) => setTimeout(resolve, 25))
  }
}
const near = (a, b) => Math.abs(a - b) < 1.5
const idea = (ref, title) => ({ ref, kind: 'idea', type: 'idea', title, sub: 'Idea', detail: [], shore: '' })

const browser = await chromium.launch()
try {
  const ana = new Mac('Ana', { version: 1, placements: { 'idea:1': { x: 0, y: 0, at: 1 }, 'idea:2': { x: 320, y: 0, at: 1 }, 'idea:3': { x: 0, y: 260, at: 1 } }, regions: {}, edges: {}, removed: {} },
    [idea('idea:1', 'Energy per heartbeat'), idea('idea:2', 'Bats break the rule'), idea('idea:3', 'What about birds?')])
  // Ben wrote a card on his copy while he was away.
  const ben = new Mac('Ben', { version: 1, placements: { 'idea:9': { x: 320, y: 260, at: 2 } }, regions: {}, edges: {}, removed: {} }, [idea('idea:9', 'Written on the train')])
  await ana.open(browser); await ben.open(browser)
  await ana.join(); await ben.join()

  await until('Ben has Ana’s cards', async () => Object.keys((await ben.drawn()).cards).length === 4)
  await until('Ana has the card Ben wrote away', () => !!ana.layout.placements['idea:9'])
  await ben.call('liveCards', ben.cards)
  await until('Ana draws it', async () => !!(await ana.drawn()).cards['idea:9'])
  await ben.call('fit')
  await until('each sees the other', () => ana.peers.length === 1 && ben.peers.length === 1)
  assert.deepEqual([ana.peers[0].name, ben.peers[0].name], ['Ben', 'Ana'])

  // Ana drags a card; Ben sees it move before she lets go.
  const from = await ana.at('idea:1')
  await ana.page.mouse.move(from.x, from.y); await ana.page.mouse.down()
  await ana.page.mouse.move(from.x + 40, from.y + 30, { steps: 4 })
  await ana.page.mouse.move(from.x + 90, from.y + 60, { steps: 4 })
  await until('Ben sees the drag', async () => (await ben.drawn()).cards['idea:1'].x > 20)
  assert.equal(ben.layout.placements['idea:1'].x, 0, 'nothing is written before the drop')
  await ben.picture('ben-sees-ana-drag')

  // Ben moves another card meanwhile.
  const his = await ben.at('idea:9')
  await ben.page.mouse.move(his.x, his.y); await ben.page.mouse.down()
  await ben.page.mouse.move(his.x + 60, his.y + 40, { steps: 5 }); await ben.page.mouse.up()
  await ana.page.mouse.up()

  await until('both have both moves', async () => {
    const [a, b] = [ana.layout.placements, ben.layout.placements]
    return a['idea:1'].x > 20 && a['idea:9'].x > 330 && JSON.stringify(Object.entries(a).sort()) === JSON.stringify(Object.entries(b).sort())
  })
  await until('both draw the same', async () => {
    const [a, b] = [(await ana.drawn()).cards, (await ben.drawn()).cards]
    return Object.keys(a).every((ref) => near(a[ref].x, b[ref].x) && near(a[ref].y, b[ref].y))
  })
  // No card goes back while its write is on the way.
  await ana.picture('ana-after')

  await ben.call('liveLeave')
  await until('Ben is gone for Ana', () => ana.peers.length === 0)
  const errors = [...ana.posts, ...ben.posts].filter((post) => post.type === 'error')
  assert.deepEqual(errors, [])
  console.log('ok: two people on one canvas')
} finally {
  await browser.close()
}

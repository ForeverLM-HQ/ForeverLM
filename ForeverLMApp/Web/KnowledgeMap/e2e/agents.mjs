// An agent editing the canvas the learner is using: the page the Mac loads,
// told of the agent's edits as the Mac tells it (`setLayout`, `setAgents`)
// while the mouse and the keyboard are in the learner's hands.
//
//   npm run e2e:agents               # needs Playwright's Chromium
//   npm run e2e:agents -- <folder>   # also saves what the learner sees
import assert from 'node:assert/strict'
import { createRequire } from 'node:module'
import { join } from 'node:path'

const { chromium } = createRequire(import.meta.url)('playwright')
const url = new URL('../../../App/KnowledgeMapResources/knowledge-map.html', import.meta.url).href
const pictures = process.argv[2]
const idea = (ref, title) => ({ ref, kind: 'idea', type: 'idea', title, sub: 'Idea', detail: [], shore: '' })
const cards = [idea('idea:1', 'Energy per heartbeat'), idea('idea:2', 'Bats break the rule'), idea('idea:3', 'What about birds?')]
const layout = { version: 1, placements: { 'idea:1': { x: 0, y: 0, at: 1 }, 'idea:2': { x: 320, y: 0, at: 1 }, 'idea:3': { x: 0, y: 260, at: 1 } }, regions: {}, edges: {}, removed: {} }

const browser = await chromium.launch()
try {
  const page = await browser.newPage({ viewport: { width: 1000, height: 700 }, deviceScaleFactor: pictures ? 2 : 1 })
  const posts = [], errors = []
  page.on('pageerror', (error) => errors.push(String(error)))
  await page.exposeFunction('__mac', (message) => { posts.push(message) })
  await page.addInitScript(() => { window.webkit = { messageHandlers: { knowledgeMap: { postMessage: (message) => window.__mac(JSON.parse(JSON.stringify(message))) } } } })
  await page.goto(url)
  const call = (method, ...args) => page.evaluate(([name, values]) => window.knowledgeMap[name](...values), [method, args])
  const drawn = () => call('drawn')
  const rest = (ms = 60) => page.waitForTimeout(ms)
  const at = async (ref) => { const { cards: c, camera } = await drawn(); return { x: (c[ref].x + 60) * camera.scale + camera.ox, y: (c[ref].y + 60) * camera.scale + camera.oy } }
  const cursor = () => page.evaluate(() => document.getElementById('map').style.cursor)
  let act = 0, made = 3
  // One step of the agent's: a new card, and the last one moved.
  const agentEdits = async () => {
    const ref = 'idea:' + ++made
    cards.push(idea(ref, 'Card ' + made))
    layout.placements[ref] = { x: 640 + (made % 3) * 270, y: (made % 4) * 150, at: made }
    layout.placements['idea:3'].x += 4
    await call('setContent', { nodes: cards, links: [], notebooks: [] })
    await call('setLayout', layout)
    await call('setAgents', [{ id: 'a', name: 'Claude', color: '#6B4FC8', refs: ['idea:3', ref], act: ++act }])
    return ref
  }
  await call('setContent', { nodes: cards, links: [], notebooks: [] })
  await call('setLayout', layout)
  await rest(500)

  // Pointing: the mouse rests on a card while the agent makes six edits.
  const one = await at('idea:1')
  await page.mouse.move(one.x, one.y); await page.mouse.move(one.x + 2, one.y)
  assert.equal(await cursor(), 'pointer')
  await page.evaluate(() => {
    window.cursors = []
    new MutationObserver(() => window.cursors.push(document.getElementById('map').style.cursor)).observe(document.getElementById('map'), { attributes: true, attributeFilter: ['style'] })
  })
  const camera = (await drawn()).camera
  let last
  for (let i = 0; i < 6; i++) { last = await agentEdits(); await rest() }
  assert.deepEqual(await page.evaluate(() => window.cursors), [], 'the cursor is never set again')
  assert.deepEqual((await drawn()).camera, camera, 'the view stays')
  assert.ok(!posts.some((post) => ['selection', 'regionSelected', 'edgeSelected', 'tool', 'placed'].includes(post.type)), 'nothing is said for the learner')

  // The agent's pointer is on the last card it touched, with its name.
  await rest(500)
  const seen = await drawn()
  assert.equal(seen.agents.length, 1)
  assert.equal(seen.agents[0].name, 'Claude')
  const box = seen.cards[last]
  assert.ok(seen.agents[0].x > box.x && seen.agents[0].x < box.x + box.w && seen.agents[0].y > box.y && seen.agents[0].y < box.y + box.h, 'on the card')
  if (pictures) { await call('fit'); await rest(600); await agentEdits(); await rest(600); await page.screenshot({ path: join(pictures, 'agent-at-work.png') }) }

  // Selecting, then dragging: a card in hand stays in hand, and lands where it is let go.
  const two = await at('idea:2')
  await page.mouse.click(two.x, two.y)
  await rest()
  await agentEdits(); await rest()
  assert.deepEqual(posts.filter((post) => post.type === 'selection').at(-1).refs, ['idea:2'], 'the selection stays')
  await page.mouse.move(two.x, two.y); await page.mouse.down()
  await page.mouse.move(two.x + 30, two.y + 60, { steps: 4 })
  await agentEdits(); await rest()
  await page.mouse.move(two.x + 40, two.y + 90, { steps: 4 })
  await agentEdits()
  await page.mouse.up(); await rest()
  const placed = posts.filter((post) => post.type === 'placed').at(-1).items
  assert.deepEqual(placed.map((item) => item.ref), ['idea:2'], 'only their own card is moved by the drop')
  assert.ok(placed[0].y > 60)
  for (const { ref, x, y } of placed) layout.placements[ref] = { ...layout.placements[ref], x, y }
  await call('setLayout', layout)

  // Typing: words being written are not lost, nor the keyboard taken.
  const three = await at('idea:1')
  await page.mouse.dblclick(three.x, three.y); await rest(500)
  const typing = () => page.evaluate(() => { const el = document.activeElement; return el && (el.value ?? el.textContent) })
  await page.keyboard.press('End'); await page.keyboard.type(' and')
  await agentEdits(); await rest()
  await page.keyboard.type(' mass')
  await agentEdits(); await rest()
  assert.match(await typing(), / and mass$/, 'the words stay in the field')
  await page.keyboard.press('Escape')

  // Among cards drawn small, the name shows only while the mouse is at the pointer.
  const small = { scale: 0.2, ox: 300, oy: 250 }
  await page.mouse.move(5, 5)
  await call('setCamera', small); await rest(600)
  const far = (await drawn()).agents[0]
  assert.equal(far.named, false, 'no name over small cards')
  if (pictures) await page.screenshot({ path: join(pictures, 'agent-far-out.png') })
  await page.mouse.move(far.x * small.scale + small.ox + 3, far.y * small.scale + small.oy + 5); await rest()
  assert.equal((await drawn()).agents[0].named, true, 'its name, with the mouse at it')
  await page.mouse.move(5, 5); await rest()
  assert.equal((await drawn()).agents[0].named, false)

  // The agent leaves; a picture never has its pointer.
  await call('setAgents', [])
  assert.equal((await drawn()).agents.length, 0)
  assert.deepEqual(errors, [])
  console.log('An agent’s edits left the pointer, view, selection, drag and typing alone.')
} finally {
  await browser.close()
}

// A canvas of thousands of slides: every slide has a picture at every zoom,
// and the page holds only so many large ones.
//
//   npm run e2e:many-slides          # needs Playwright's Chromium
import assert from 'node:assert/strict'
import { createRequire } from 'node:module'

const { chromium } = createRequire(import.meta.url)('playwright')
const url = new URL('../../../App/KnowledgeMapResources/knowledge-map.html', import.meta.url).href
const COUNT = Number(process.argv[2]) || 6000, COLUMNS = 100

const browser = await chromium.launch()
try {
  const page = await browser.newPage({ viewport: { width: 1400, height: 900 } })
  const errors = []
  page.on('pageerror', (error) => errors.push(String(error)))
  // Stands in for the Mac: answers each `pictures` with green ones as wide as asked.
  await page.addInitScript(() => {
    window.asked = []
    window.drawnAt = (tier) => {
      const c = document.createElement('canvas'), w = Math.min(tier, 2240)
      c.width = w; c.height = w * 9 / 16
      const g = c.getContext('2d'); g.fillStyle = '#00ff00'; g.fillRect(0, 0, c.width, c.height)
      return c.toDataURL('image/jpeg')
    }
    const made = {}
    window.picture = (ref, tier) => ({ ref, tier, live: 'about:blank?' + ref, src: made[tier] ??= window.drawnAt(tier) })
    window.answers = true
    window.webkit = { messageHandlers: { knowledgeMap: { postMessage: (m) => {
      if (m.type !== 'pictures') return
      window.asked.push(m.wants)
      if (window.answers) setTimeout(() => window.knowledgeMap.setPictures(m.wants.map(([ref, tier]) => window.picture(ref, tier))), 5)
    } } } }
  })
  await page.goto(url)
  const rest = (ms) => page.waitForTimeout(ms)
  const look = async (scale, i = 0) => {
    await page.evaluate(([scale, x, y]) => window.knowledgeMap.setCamera({ scale, ox: 100 - x * scale, oy: 100 - y * scale }), [scale, (i % COLUMNS) * 340, Math.floor(i / COLUMNS) * 200])
  }
  const counts = () => page.evaluate(() => window.knowledgeMap.pictureCounts())
  // The share of the slides at least partly in view whose middle is green.
  const green = () => page.evaluate(() => {
    const canvas = document.getElementById('map'), g = canvas.getContext('2d'), { cards, camera } = window.knowledgeMap.drawn()
    let seen = 0, ok = 0
    for (const c of Object.values(cards)) {
      const x = (c.x + c.w / 2) * camera.scale + camera.ox, y = (c.y + c.h / 2) * camera.scale + camera.oy
      if (x < 2 || y < 2 || x > canvas.width - 2 || y > canvas.height - 2) continue
      seen++
      const [r, gr, b] = g.getImageData(x, y, 1, 1).data
      if (gr > 200 && r < 90 && b < 90) ok++
    }
    return { seen, ok }
  })
  await page.evaluate(([COUNT, COLUMNS]) => {
    const nodes = [], placements = {}
    for (let i = 0; i < COUNT; i++) {
      const ref = 'slide:s' + i
      nodes.push({ ref, kind: 'figure', type: 'figure', slide: true, live: 'about:blank?' + ref, title: 'Slide ' + i, sub: '', detail: [], shore: '', h: 166 })
      placements[ref] = { x: (i % COLUMNS) * 340, y: Math.floor(i / COLUMNS) * 200, w: 295, at: 1 }
    }
    window.refs = nodes.map((n) => n.ref); window.nodes = nodes
    window.knowledgeMap.setContent({ nodes: nodes.map((n) => ({ ...n })), links: [], notebooks: [] })
    window.knowledgeMap.setLayout({ version: 1, placements, regions: {}, edges: {}, removed: {} })
  }, [COUNT, COLUMNS])

  // What is on screen is asked for before the Mac has sent anything by itself.
  await look(0.6, 2550); await rest(600)
  assert.ok((await page.evaluate(() => window.asked.flat().length)) > 0, 'the slides in view are asked for')
  assert.deepEqual(await green().then(({ seen, ok }) => seen - ok), 0, 'and drawn')

  // The small pictures of all of them, as the Mac sends them.
  await page.evaluate(() => { for (let i = 0; i < window.refs.length; i += 48) window.knowledgeMap.setPictures(window.refs.slice(i, i + 48).map((ref) => window.picture(ref, 160))) })
  await rest(1500)
  assert.equal((await counts()).small, COUNT)
  await page.evaluate(() => window.knowledgeMap.fit()); await rest(900)
  let all = await green()
  assert.equal(all.seen, COUNT); assert.equal(all.ok, COUNT, 'every slide is its picture from far out')
  const far = await page.evaluate(() => window.knowledgeMap.measureDraw(10))

  // Looked through up close from end to end, no more are held than the limit.
  let most = 0
  for (let i = 0; i < COUNT; i += 163) {
    await look(1.5, i); await rest(130)
    most = Math.max(most, (await counts()).pixels)
    const { seen, ok } = await green()
    assert.equal(ok, seen, 'a picture on every slide in view at ' + i)
  }
  await rest(300)
  assert.ok(most < 110e6, 'the large pictures stay within bounds: ' + most)
  assert.equal((await counts()).small, COUNT, 'the small ones all stay')

  // The Mac says nothing: the small picture is drawn larger, never the title.
  await page.evaluate(() => { window.answers = false })
  await look(2, 5050); await rest(300)
  assert.deepEqual(await green().then(({ seen, ok }) => seen > 0 && seen === ok), true, 'the small picture stands in')

  // An export asks for what it draws, and has it.
  const exported = await page.evaluate(async () => {
    const map = window.knowledgeMap, refs = window.refs.slice(5800, 5803)
    const wants = map.picturesForExport(2, refs)
    await map.setExportPictures(wants.map(([ref, tier]) => window.picture(ref, tier)))
    const left = map.picturesForExport(2, refs).length, url = map.exportImage(2, refs)
    map.endExport()
    return { wants, left, ok: url.startsWith('data:image/png') }
  })
  assert.ok(exported.wants.length >= 3 && exported.wants.every(([, tier]) => tier === 640), 'as sharp as it draws them')
  assert.ok(exported.left === 0 && exported.ok)

  // A changed page drops its picture, a late one of the page before is not taken.
  const late = await page.evaluate(async () => {
    const map = window.knowledgeMap, before = window.picture(window.refs[0], 160)
    window.nodes[0].live += '&v=2'
    map.setContent({ nodes: window.nodes.map((n) => ({ ...n })), links: [], notebooks: [] })
    const dropped = map.pictureCounts().small
    map.setPictures([before]); await new Promise((done) => setTimeout(done, 200))
    return [dropped, map.pictureCounts().small]
  })
  assert.deepEqual(late, [COUNT - 1, COUNT - 1])

  // Only what changed is sent: the other slides keep their pictures and places.
  const changed = await page.evaluate(async () => {
    const map = window.knowledgeMap, [first, second] = window.refs, count = () => Object.keys(map.drawn().cards).length
    const before = map.pictureCounts().small
    map.changeContent({ nodes: [{ ...window.nodes[1], live: window.nodes[1].live + '&v=2' }], gone: [first], partial: false })
    const after = map.pictureCounts().small
    map.fit(); await new Promise((done) => setTimeout(done, 900))
    const without = [count(), !!map.drawn().cards[first], !!map.drawn().cards[second]]
    map.changeContent({ nodes: [{ ...window.nodes[0] }], gone: [], order: window.refs, partial: false })
    await new Promise((done) => setTimeout(done, 300))
    return { dropped: before - after, without, whole: count() }
  })
  assert.deepEqual(changed, { dropped: 1, without: [COUNT - 1, false, true], whole: COUNT })
  assert.deepEqual(errors, [])
  console.log('many slides: ok', { COUNT, farFrameMs: far.median, mostPixels: Math.round(most / 1e6) + 'M' })
} finally {
  await browser.close()
}

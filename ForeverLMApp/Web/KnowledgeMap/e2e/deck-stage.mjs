// The stage of a deck's page (`deck-stage.html`): the slide before stays up
// until the next one is drawn, and the app is told which one is, once it is.
//
//   npm run e2e:deck-stage            # needs Playwright's Chromium
import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'
import { createRequire } from 'node:module'

const { chromium } = createRequire(import.meta.url)('playwright')
const stage = await readFile(new URL('../../../App/KnowledgeMapResources/deck-stage.html', import.meta.url), 'utf8')
const grab = (await readFile(new URL('../../../App/LibraryDeckStage.swift', import.meta.url), 'utf8'))
  .match(/static let grabScript = """\n([\s\S]*?)\n    """/)[1]
const keys = (await readFile(new URL('../../../App/LibraryDeckStage.swift', import.meta.url), 'utf8'))
  .match(/static let keyScript = """\n([\s\S]*?)\n    """/)[1]
const held = `<!doctype html><style>body{margin:0;font:40px sans-serif}div,button{position:absolute;height:60px}</style>
  <body><div style="left:50px;top:50px;width:600px">Words</div><button style="left:50px;top:200px;width:200px">Press</button>
  <div style="left:50px;top:350px;width:200px;cursor:grab;background:#ccc"></div><input style="position:absolute;left:300px;top:350px"><script>${grab}${keys}
  setTimeout(() => parent.postMessage({ foreverlmLive: { h: 646, ready: true } }, '*'), 50)</script>`
const slide = name => name === 'held' ? held : `<!doctype html><body>${name}<script>
  setTimeout(() => parent.postMessage({ foreverlmLive: { h: 646, ready: true } }, '*'), 200)</script>`

const browser = await chromium.launch()
try {
  const page = await browser.newPage({ viewport: { width: 800, height: 500 } })
  await page.addInitScript(() => {
    window.told = []
    if (window === top) window.webkit = { messageHandlers: { deckStage: { postMessage: m => told.push(m) } } }
  })
  await page.route('http://deck.test/**', route => {
    const name = new URL(route.request().url()).pathname.slice(1)
    return route.fulfill({ contentType: 'text/html', body: name ? slide(name) : stage })
  })
  await page.goto('http://deck.test/')
  const shown = () => page.evaluate(() => told.filter(m => 'shown' in m).map(m => m.shown.split('/').pop()))
  const show = name => page.evaluate(name => showSlide(name && 'http://deck.test/' + name, name), name)
  const until = last => page.waitForFunction(last => told.findLast(m => 'shown' in m)?.shown.endsWith(last), last)

  await show('one')
  assert.deepEqual(await shown(), [], 'not told before it is drawn')
  await until('one')
  // Gone past before it was drawn: never told of, and the last one is.
  await show('two')
  await show('three')
  assert.equal(await page.locator('.slide.shown iframe').getAttribute('title'), 'one')
  await until('three')
  assert.deepEqual(await shown(), ['one', 'three'])
  assert.equal(await page.locator('.slide').count(), 1)
  // Only a press on nothing the slide uses picks the slide up.
  await show('held')
  await until('held')
  const grabs = async (x, y) => {
    const box = await page.locator('.slide.shown').boundingBox(), k = box.width / 1104
    await page.evaluate(() => { told = told.filter(m => !m.grab) })
    await page.mouse.move(box.x + (x - 8) * k, box.y + (y - 8) * k)
    await page.mouse.down()
    await page.waitForTimeout(50)
    await page.mouse.up()
    return page.evaluate(() => told.some(m => m.grab))
  }
  assert.equal(await grabs(800, 400), true, 'the slide itself')
  assert.equal(await grabs(500, 75), true, 'beside its words')
  assert.equal(await grabs(80, 75), false, 'its words, which are selected')
  assert.equal(await grabs(100, 230), false, 'a button')
  assert.equal(await grabs(100, 380), false, 'a part that moves')
  // Delete goes to the app, once however long it is held; in a field it is the field's.
  const deletes = async (x, y) => {
    const box = await page.locator('.slide.shown').boundingBox(), k = box.width / 1104
    await page.evaluate(() => { told = [] })
    await page.mouse.click(box.x + (x - 8) * k, box.y + (y - 8) * k)
    await page.keyboard.down('Backspace')
    await page.keyboard.down('Backspace')
    await page.keyboard.up('Backspace')
    await page.waitForTimeout(50)
    return page.evaluate(() => told.filter(m => m.key === 'Backspace').length)
  }
  assert.equal(await deletes(800, 400), 1, 'on the slide')
  assert.equal(await deletes(310, 360), 0, 'typing in a field')
  await show('')
  assert.equal((await shown()).at(-1), '')
  assert.equal(await page.locator('.slide').count(), 0)
  console.log('deck-stage: ok')
} finally {
  await browser.close()
}

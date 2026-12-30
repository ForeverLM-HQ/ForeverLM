// The stage of a deck's page (`deck-stage.html`): the slide before stays up
// until the next one is drawn, and the app is told which one is, once it is.
//
//   npm run e2e:deck-stage            # needs Playwright's Chromium
import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'
import { createRequire } from 'node:module'

const { chromium } = createRequire(import.meta.url)('playwright')
const stage = await readFile(new URL('../../../App/KnowledgeMapResources/deck-stage.html', import.meta.url), 'utf8')
const slide = name => `<!doctype html><body>${name}<script>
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
  await show('')
  assert.equal((await shown()).at(-1), '')
  assert.equal(await page.locator('.slide').count(), 0)
  console.log('deck-stage: ok')
} finally {
  await browser.close()
}

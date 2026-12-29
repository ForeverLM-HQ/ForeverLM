// Slides exported as one HTML file (`slide-deck.html`, filled in by
// `KnowledgeMapSlides.htmlDeck`): each slide's page finds its files with no
// folder and no network, its scripts run, and the keys go through the deck.
//
//   npm run e2e:slide-deck            # needs Playwright's Chromium
import assert from 'node:assert/strict'
import { mkdtemp, readFile, rm, writeFile } from 'node:fs/promises'
import { createRequire } from 'node:module'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { pathToFileURL } from 'node:url'

const { chromium } = createRequire(import.meta.url)('playwright')
const read = (path) => readFile(new URL(path, import.meta.url), 'utf8')
const swift = await read('../../../Shared/Utilities/LocalSiteServing.swift')
const focus = /static let figureFocusScript = """\n([\s\S]*?)\n {4}"""/.exec(swift)[1].replaceAll('\\(figureQueryName)', 'figure').replaceAll('\\\\', '\\')

const png = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=='
const files = []
const file = (body) => files.push(typeof body === 'string' ? Buffer.from(body).toString('base64') : body.toString('base64')) - 1
const picture = file(Buffer.from(png, 'base64'))
const page = (id, inside, head = '') => file(`<!doctype html><html><head><link rel="stylesheet" href="css/look.css?v=2">${head}</head><body><h1>Not on the slide</h1>
  <figure id="${id}" data-canvas="${id}" style="position:relative;aspect-ratio:16/9;width:100%;margin:0">${inside}</figure><script src="draw.js" defer></script></body></html>`)
const shared = {
  'css/look.css': file('@import "more.css"; figure{background-image:url(../dot.png)}'),
  'css/more.css': file('figure{color:rgb(1, 2, 3)}'),
  'dot.png': picture, 'made-2.png': picture, 'data.json': file('{"words":"from a file </script>"}'),
  'draw.js': file(`const f = document.querySelector('figure');
    fetch('data.json').then(r => r.json()).then(d => { f.querySelector('p').textContent = d.words });
    const i = new Image; i.src = 'made-' + 2 + '.png'; i.id = 'set'; f.append(i);
    f.insertAdjacentHTML('beforeend', '<img id="written" src="made-' + 2 + '.png"><span id="tile" style="--sprite:url(made-' + 2 + '.png);background:var(--sprite)">x</span>');
    f.dataset.asked = new URLSearchParams(location.search).get('figure')`),
}
const site = (id, inside, more = {}) => ({ title: id, hidden: false, figure: id, entry: 'index.html', files: { ...shared, 'index.html': page(id, inside) }, small: null, ...more })
const slides = [
  site('one', '<p></p><img id="still" src="dot.png"><button>Press</button><input type="range"><a href="https://example.com/">Out</a>'),
  site('under', '<p></p>', { hidden: true }),
  site('two', '<p></p>'),
  { title: 'A paper & its <words>', hidden: false, body: ['First', 'Second'], source: 'Someone 2026', picture, pictureType: 'image/png', whole: false, small: null },
]

const folder = await mkdtemp(join(tmpdir(), 'deck-'))
const browser = await chromium.launch()
try {
  const template = await read('../../../App/KnowledgeMapResources/slide-deck.html')
  const script = (id, type, words) => `<script type="${type}" id="${id}">${words}</script>`
  const json = JSON.stringify({ title: 'Try </script>', focus, slides }).replaceAll('<', '\\u003c')
  await writeFile(join(folder, 'deck.html'), template.replace('<!--DECK-->', () => script('deck', 'application/json', json) + files.map((body, i) => script('f' + i, 'text/plain', body)).join('')))

  const tab = await browser.newPage({ viewport: { width: 1000, height: 700 } })
  const errors = []
  tab.on('pageerror', (error) => errors.push(String(error)))
  await tab.goto(pathToFileURL(join(folder, 'deck.html')).href)
  const count = () => tab.textContent('#count')
  const slide = async (id) => {
    await tab.waitForSelector(`iframe.page:not(.coming)[title="${id}"]`)
    assert.equal(await tab.locator('iframe').count(), 1)
    return tab.frameLocator('iframe')
  }

  let frame = await slide('one')
  assert.equal(await tab.title(), 'Try </script>')
  assert.equal(await count(), '1 / 3')
  assert.equal(await frame.locator('h1').isVisible(), false, 'only the slide is shown')
  await frame.getByText('from a file </script>').waitFor()
  assert.deepEqual(await frame.locator('figure').evaluate((el) => ({
    asked: el.dataset.asked, color: getComputedStyle(el).color, back: getComputedStyle(el).backgroundImage.slice(0, 20),
    loaded: ['still', 'set', 'written'].map((id) => document.getElementById(id).naturalWidth),
    tile: getComputedStyle(document.getElementById('tile')).backgroundImage.slice(0, 20), at: el.getBoundingClientRect().toJSON(),
  })), {
    asked: 'one', color: 'rgb(1, 2, 3)', back: 'url("data:image/png;', loaded: [1, 1, 1], tile: 'url("data:image/png;',
    at: { x: 0, y: 0, width: 1120, height: 630, top: 0, right: 1120, bottom: 630, left: 0 },
  })
  const box = await tab.locator('iframe').boundingBox()
  assert.ok(Math.abs(box.width - 1000) < 1 && Math.abs(box.height - 562.5) < 1, 'it fills the window')

  // A slider keeps its arrow keys; the slide hands on the others.
  await frame.locator('input').focus()
  await tab.keyboard.press('ArrowRight')
  assert.equal(await count(), '1 / 3')
  await frame.locator('button').focus()
  await tab.keyboard.press('ArrowRight')
  await slide('two')
  assert.equal(await count(), '2 / 3', 'the hidden slide is passed over')
  await tab.keyboard.press('ArrowUp')
  await slide('under')
  assert.equal(await count(), 'Hidden')
  await tab.keyboard.press('End')
  assert.equal(await tab.textContent('.card h1'), 'A paper & its <words>')
  assert.equal(await tab.isDisabled('#next'), true)

  await tab.keyboard.press('o')
  assert.equal(await tab.locator('#all li').count(), 4)
  assert.equal(await tab.locator('#all li.off').count(), 1)
  await tab.keyboard.press('Escape')
  assert.equal(await tab.isVisible('#all'), false)
  await tab.keyboard.press('Home')
  await slide('one')
  assert.deepEqual(errors, [])
  console.log('The deck of slides works.')
} finally {
  await browser.close()
  await rm(folder, { recursive: true })
}

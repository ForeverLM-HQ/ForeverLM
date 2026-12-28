// The room of a shared canvas against a relay that follows live.foreverlm.com's
// rules (it names who is here and passes sealed frames on unread).
import assert from 'node:assert/strict'
import { test } from 'node:test'
import * as page from '../../ArtifactEditor/src/live-room.js'
import '../src/live-canvas.js'

const { CanvasRoom, open, pieces, roomKeys, seal } = globalThis.ForeverLMLiveCanvas
const spaceKey = Buffer.from(new Uint8Array(32).fill(7)).toString('base64url')
const wait = (ms) => new Promise((resolve) => setTimeout(resolve, ms))

class Relay {
  constructor() { this.sockets = new Set(); this.frames = [] }
  get Socket() {
    const relay = this
    return class {
      constructor(url) {
        this.url = url; this.readyState = 0
        setTimeout(() => {
          this.readyState = 1
          for (const other of relay.sockets) other.onmessage({ data: JSON.stringify({ t: 'joined' }) })
          this.onmessage({ data: JSON.stringify({ t: 'hello', epoch: 'e', seed: relay.sockets.size === 0, peers: relay.sockets.size }) })
          relay.sockets.add(this)
        }, 0)
      }
      send(data) {
        if (typeof data === 'string') return
        relay.frames.push(data)
        for (const other of relay.sockets) if (other !== this) setTimeout(() => other.onmessage({ data: data.buffer.slice(data.byteOffset, data.byteOffset + data.byteLength) }), 0)
      }
      close() { this.readyState = 3; relay.sockets.delete(this); this.onclose?.() }
    }
  }
}

async function member(relay, name, layout = {}, timing = {}) {
  const { roomID, key } = await roomKeys(spaceKey, 'canvas:c1')
  const seen = { layouts: [], cards: [], pictures: [], peers: [], statuses: [] }
  const room = new CanvasRoom({
    roomID, key, relayURL: 'wss://relay', me: { id: name, name, color: '#111111' }, WebSocketImpl: relay.Socket, timing: { askAgain: 60, ...timing },
    callbacks: {
      onLayout: (value, last) => seen.layouts.push({ value, last }), onCards: (value) => seen.cards.push(...value),
      onPicture: (ref, data) => seen.pictures.push([ref, data]), onPeers: (peers) => { seen.peers = peers },
      onStatus: (status) => seen.statuses.push(status), onWanted: () => room.sendLayout(layout, true),
    },
  })
  room.connect()
  await wait(20)
  return { room, seen }
}

test('a Page room and a canvas room share one seal', async () => {
  const canvas = await roomKeys(spaceKey, 'canvas:c1')
  const other = await page.pageRoomKeys(spaceKey, 'canvas:c1')
  assert.equal(canvas.roomID, other.roomID)
  const said = new TextEncoder().encode('hello')
  assert.deepEqual(await page.open(other.key, await seal(canvas.key, said)), said)
  assert.deepEqual(await open(canvas.key, await page.seal(other.key, said)), said)
})

test('a newcomer gets the whole canvas once, and later writes reach everyone', async (t) => {
  const relay = new Relay()
  const a = await member(relay, 'ana', { version: 1, placements: { 'idea:1': { x: 1, y: 2, at: 5 } } })
  const b = await member(relay, 'ben')
  const c = await member(relay, 'cai')
  t.after(() => [a, b, c].forEach(({ room }) => room.close()))
  await wait(60)
  assert.equal(b.seen.layouts.filter((l) => l.last).length, 1)
  assert.deepEqual(b.seen.layouts[0].value.placements, { 'idea:1': { x: 1, y: 2, at: 5 } })
  assert.deepEqual(a.seen.statuses, ['connecting', 'live'])
  c.room.sendLayout({ version: 1, placements: { 'idea:1': { x: 9, y: 9, at: 6 } } })
  c.room.sendCards([{ ref: 'idea:1' }])
  c.room.sendPicture('figure:s/p#f', 'data:image/jpeg;base64,AA')
  await wait(40)
  for (const { seen } of [a, b]) {
    assert.equal(seen.layouts.at(-1).value.placements['idea:1'].x, 9)
    assert.equal(seen.layouts.at(-1).last, false)
    assert.deepEqual(seen.cards, [{ ref: 'idea:1' }])
    assert.equal(seen.pictures.length, 1)
  }
})

test('nothing readable reaches the relay', async (t) => {
  const relay = new Relay()
  const a = await member(relay, 'ana'), b = await member(relay, 'ben')
  t.after(() => [a, b].forEach(({ room }) => room.close()))
  a.room.sendCards([{ ref: 'idea:1', title: 'Secret words' }])
  await wait(40)
  assert.ok(relay.frames.length > 0)
  for (const frame of relay.frames) assert.ok(!Buffer.from(frame).toString('latin1').includes('Secret'))
})

test('members are seen, leave, and a window of one’s own is nobody else', async (t) => {
  const relay = new Relay()
  const a = await member(relay, 'ana'), a2 = await member(relay, 'ana'), b = await member(relay, 'ben')
  t.after(() => [a, a2].forEach(({ room }) => room.close()))
  b.room.setPresence({ cursor: { x: 3, y: 4 }, selection: ['idea:1'], moving: null })
  await wait(120)
  assert.deepEqual(a.seen.peers.map((p) => [p.who, p.cursor.x]), [['ben', 3]])
  b.room.close()
  await wait(40)
  assert.deepEqual(a.seen.peers, [])
})

test('a dropped connection comes back and asks again', async (t) => {
  const relay = new Relay()
  const a = await member(relay, 'ana', { placements: { x: { x: 0, y: 0, at: 1 } } }), b = await member(relay, 'ben')
  t.after(() => [a, b].forEach(({ room }) => room.close()))
  await wait(40)
  b.room.socket.close()
  assert.equal(b.seen.statuses.at(-1), 'offline')
  await wait(900)
  assert.equal(b.seen.statuses.at(-1), 'live')
  assert.equal(b.seen.layouts.filter((l) => l.last).length, 2)
})

test('a large layout is cut into pieces that hold all of it', () => {
  const placements = Object.fromEntries(Array.from({ length: 25 }, (_, i) => [`idea:${i}`, { x: i, y: 0, at: 1 }]))
  const parts = pieces({ version: 1, name: { text: 'A', at: 1 }, placements, removed: { 'p:z': 3 } }, 10)
  assert.equal(parts.length, 3)
  assert.deepEqual(Object.assign({}, ...parts.map((p) => p.placements)), placements)
  assert.equal(parts.at(-1).removed['p:z'], 3)
  assert.equal(parts[1].name.text, 'A')
})

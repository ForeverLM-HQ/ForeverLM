// A shared canvas's live room (docs-site/teams.md, "Share a canvas"): the
// members who have the canvas open see each other's cards, pointers and drags
// at once. It is the room a live Page has (Web/ArtifactEditor/src/live-room.js):
// the same relay, which passes sealed frames on and never reads them, the same
// key (the space's live key stretched over an id, here `canvas:<canvasID>`) and
// the same seal, written again below because this page is a classic script;
// test/live-canvas.test.mjs opens the one's frames with the other.
//
// The room keeps nothing. A canvas's layout merges entry by entry on every Mac
// (KnowledgeMapLayout.merged), so the room only carries what one member wrote
// to the others, and the space's records in iCloud bring the same to whoever is
// away. This file is the room alone and knows nothing of the plane, so the node
// tests run several against a fake relay; `attach` ties one to the page.
(function (root) {
  'use strict'

  const encoder = new TextEncoder()
  const decoder = new TextDecoder()
  const SALT = 'foreverlm-page-live-v1'
  // The relay takes frames up to 1 MiB; a layout is cut into frames of at most
  // this many entries, and a frame longer than the limit is not sent.
  const FRAME_ENTRIES = 1200
  const FRAME_BYTES = 1000 * 1000
  const ASK_AGAIN = 4000
  const HEARTBEAT = 10000
  const GONE_AFTER = 25000
  const PRESENCE_EVERY = 60

  function base64urlToBytes(value) {
    const base64 = String(value).replace(/-/g, '+').replace(/_/g, '/')
    const binary = atob(base64 + '='.repeat((4 - (base64.length % 4)) % 4))
    return Uint8Array.from(binary, (letter) => letter.charCodeAt(0))
  }

  async function roomKeys(spaceKey, id, subtle = root.crypto.subtle) {
    const space = base64urlToBytes(spaceKey)
    if (space.length < 32) throw new Error('The space live key is too short.')
    const base = await subtle.importKey('raw', space, 'HKDF', false, ['deriveBits'])
    const bits = await subtle.deriveBits({ name: 'HKDF', hash: 'SHA-256', salt: encoder.encode(SALT), info: encoder.encode(String(id)) }, base, 256)
    const digest = new Uint8Array(await subtle.digest('SHA-256', bits))
    return {
      roomID: Array.from(digest, (byte) => byte.toString(16).padStart(2, '0')).join(''),
      key: await subtle.importKey('raw', bits, 'AES-GCM', false, ['encrypt', 'decrypt']),
    }
  }

  async function seal(key, plaintext, subtle = root.crypto.subtle) {
    const iv = root.crypto.getRandomValues(new Uint8Array(12))
    const sealed = new Uint8Array(await subtle.encrypt({ name: 'AES-GCM', iv }, key, plaintext))
    const frame = new Uint8Array(iv.length + sealed.length)
    frame.set(iv, 0)
    frame.set(sealed, iv.length)
    return frame
  }

  // The frame's plaintext, or null when it was not sealed under this key.
  async function open(key, frame, subtle = root.crypto.subtle) {
    const bytes = new Uint8Array(frame)
    if (bytes.length < 13) return null
    try {
      return new Uint8Array(await subtle.decrypt({ name: 'AES-GCM', iv: bytes.subarray(0, 12) }, key, bytes.subarray(12)))
    } catch {
      return null
    }
  }

  // A layout as several smaller ones, which merge back into it in any order.
  function pieces(layout, size) {
    const parts = []
    let part = null, count = 0
    const { placements, regions, edges, removed, ...canvas } = layout || {}
    const begin = () => { part = Object.assign({}, canvas, { placements: {}, regions: {}, edges: {}, removed: {} }); count = 0; parts.push(part) }
    begin()
    for (const [name, entries] of Object.entries({ placements, regions, edges, removed })) {
      for (const [id, entry] of Object.entries(entries || {})) {
        if (count >= size) begin()
        part[name][id] = entry
        count += 1
      }
    }
    return parts
  }

  // One member's place in a canvas's room.
  //
  // - `onLayout(layout, last)`: entries another member wrote; `last` when they
  //   end the whole canvas this one asked for, so what this one has and none of
  //   them sent goes back.
  // - `onCards(cards)`, `onPicture(ref, data)`: what their cards say and show.
  // - `onWanted()`: someone came in and has to be sent the whole canvas.
  // - `onPeers(peers)`: the others here now: {id, who, name, color, cursor,
  //   selection, moving, region, editing}.
  // - `onStatus(status)`: `connecting`, `live` or `offline`.
  class CanvasRoom {
    constructor({ roomID, key, relayURL, me, WebSocketImpl = root.WebSocket, subtle = root.crypto && root.crypto.subtle, callbacks = {}, timing = {} }) {
      this.url = String(relayURL).replace(/\/+$/, '') + '/room/' + roomID
      this.key = key
      this.me = me
      this.WebSocketImpl = WebSocketImpl
      this.subtle = subtle
      this.callbacks = callbacks
      this.askAgain = timing.askAgain || ASK_AGAIN
      this.goneAfter = timing.goneAfter || GONE_AFTER
      this.id = Array.from(root.crypto.getRandomValues(new Uint8Array(8)), (byte) => byte.toString(16).padStart(2, '0')).join('')
      this.others = new Map()
      this.presence = {}
      this.asked = 0
      this.hasWhole = false
      this.retry = 0
      this.closed = false
      this.status = null
      this.sending = Promise.resolve()
      this.receiving = Promise.resolve()
      this.heartbeat = setInterval(() => { this.sendPresence(); this.forgetGone() }, timing.heartbeat || HEARTBEAT)
    }

    connect() {
      if (this.closed) return
      if (this.status !== 'offline') this.setStatus('connecting')
      const socket = new this.WebSocketImpl(this.url)
      socket.binaryType = 'arraybuffer'
      this.socket = socket
      socket.onmessage = (event) => {
        if (this.socket !== socket) return
        if (typeof event.data === 'string') this.receiveControl(event.data)
        // Opening is asynchronous; one after another keeps a member's frames in order.
        else this.receiving = this.receiving.then(() => this.receive(event.data)).catch(() => {})
      }
      socket.onerror = () => {}
      socket.onclose = () => {
        if (this.socket !== socket) return
        this.socket = null
        clearTimeout(this.askTimer)
        if (this.closed) return
        this.setStatus('offline')
        if (this.others.size) { this.others.clear(); this.tellPeers() }
        const delay = Math.min(30000, 500 * 2 ** this.retry) * (0.75 + Math.random() * 0.5)
        this.retry += 1
        this.retryTimer = setTimeout(() => this.connect(), delay)
      }
    }

    close() {
      if (this.closed) return
      this.send({ t: 'bye' })
      this.closed = true
      clearInterval(this.heartbeat)
      clearTimeout(this.retryTimer)
      clearTimeout(this.askTimer)
      clearTimeout(this.presenceTimer)
      const socket = this.socket
      // The goodbye goes out before the socket closes.
      this.sending.finally(() => { this.socket = null; if (socket) socket.close() })
      this.others.clear()
      this.tellPeers()
    }

    setStatus(status) {
      if (this.status === status) return
      this.status = status
      if (this.callbacks.onStatus) this.callbacks.onStatus(status)
    }

    send(message) {
      const socket = this.socket
      if (!socket || this.closed) return
      const plaintext = encoder.encode(JSON.stringify(Object.assign({ from: this.id }, message)))
      if (plaintext.length > FRAME_BYTES) return
      this.sending = this.sending.then(async () => {
        const frame = await seal(this.key, plaintext, this.subtle)
        if (socket.readyState === 1) socket.send(frame)
      }).catch(() => {})
    }

    // ---- What was written

    sendLayout(layout, whole) {
      const parts = pieces(layout, FRAME_ENTRIES)
      parts.forEach((part, index) => this.send({ t: 'layout', layout: part, last: !!whole && index === parts.length - 1 }))
    }

    sendCards(cards) {
      const list = cards || []
      for (let at = 0; at < list.length; at += 100) this.send({ t: 'cards', cards: list.slice(at, at + 100) })
    }

    sendPicture(ref, data) { this.send({ t: 'picture', ref, data }) }

    // ---- Coming in

    // Asks the others for the canvas as it is now. The first of them answers;
    // when nobody does, everybody is asked.
    ask() {
      clearTimeout(this.askTimer)
      this.asked += 1
      this.send({ t: 'hello', any: this.asked > 1 })
      this.askTimer = setTimeout(() => { if (!this.hasWhole && this.socket && this.asked < 5) this.ask() }, this.askAgain)
    }

    receiveControl(text) {
      let message
      try { message = JSON.parse(text) } catch { return }
      if (!message) return
      if (message.t === 'hello') {
        this.retry = 0
        this.asked = 0
        this.hasWhole = !(message.peers > 0)
        // The relay's rule of who begins a room is for a Page's document; here
        // everyone may answer a newcomer at once.
        if (this.socket.readyState === 1) this.socket.send(JSON.stringify({ t: 'synced' }))
        this.setStatus('live')
        this.sendPresence()
        if (!this.hasWhole) this.ask()
      } else if (message.t === 'joined') {
        this.sendPresence()
      }
    }

    async receive(data) {
      const plaintext = await open(this.key, data, this.subtle)
      if (!plaintext || this.closed) return
      let message
      try { message = JSON.parse(decoder.decode(plaintext)) } catch { return }
      if (!message || typeof message.from !== 'string' || message.from === this.id) return
      const tell = this.callbacks
      switch (message.t) {
        case 'hello':
          if (message.any || this.answersFor(message.from)) { if (tell.onWanted) tell.onWanted() }
          break
        case 'layout':
          // The whole canvas sent for another newcomer is news here, not an answer.
          if (message.layout && tell.onLayout) tell.onLayout(message.layout, !!message.last && !this.hasWhole)
          if (message.last) { this.hasWhole = true; clearTimeout(this.askTimer) }
          break
        case 'cards':
          if (Array.isArray(message.cards) && tell.onCards) tell.onCards(message.cards)
          break
        case 'picture':
          if (typeof message.ref === 'string' && typeof message.data === 'string' && tell.onPicture) tell.onPicture(message.ref, message.data)
          break
        case 'presence': {
          const { t, from, ...state } = message
          this.others.set(from, Object.assign(state, { id: from, seen: Date.now() }))
          this.tellPeers()
          break
        }
        case 'bye':
          if (this.others.delete(message.from)) this.tellPeers()
          break
        default:
      }
    }

    // Of the members a newcomer finds, the first by id answers.
    answersFor(newcomer) {
      for (const id of this.others.keys()) if (id !== newcomer && id < this.id) return false
      return true
    }

    // ---- Who is here

    // Where this member is, sent at most every 60 ms, the last state always.
    setPresence(presence) {
      const next = JSON.stringify(presence)
      if (next === this.presenceText) return
      this.presenceText = next
      this.presence = presence
      if (this.presenceTimer) return
      this.presenceTimer = setTimeout(() => { this.presenceTimer = null; this.sendPresence() }, PRESENCE_EVERY)
    }

    sendPresence() {
      this.send(Object.assign({ t: 'presence', who: this.me.id, name: this.me.name, color: this.me.color }, this.presence))
    }

    forgetGone() {
      const limit = Date.now() - this.goneAfter
      let gone = false
      for (const [id, peer] of this.others) if (peer.seen < limit) { this.others.delete(id); gone = true }
      if (gone) this.tellPeers()
    }

    // This member's own other windows are not somebody else.
    peers() {
      return [...this.others.values()].filter((peer) => peer.who !== this.me.id).sort((a, b) => (a.id < b.id ? -1 : 1))
    }

    tellPeers() { if (this.callbacks.onPeers) this.callbacks.onPeers(this.peers()) }
  }

  // The colour a member has for the others: theirs for as long as their id is.
  const COLORS = ['#B84A22', '#157A5A', '#2468B0', '#9C3F84', '#8A6108', '#5B52C4', '#1B7480', '#B23A32']
  function colorOf(id) {
    let sum = 0
    for (const letter of String(id)) sum = (sum * 31 + letter.charCodeAt(0)) >>> 0
    return COLORS[sum % COLORS.length]
  }

  // Gives the page's `window.knowledgeMap` the calls the host shares a canvas
  // with, and the page the room's pointers and drags.
  function attach(map, { post, element, WebSocketImpl } = {}) {
    let room = null, turn = 0, timer = null

    const look = () => { if (room) room.setPresence(map.presence()) }
    // The page's own events say when to look; nothing runs while it is still.
    const soon = () => { if (room && !timer) timer = setTimeout(() => { timer = null; look() }, 30) }
    for (const name of ['pointermove', 'pointerdown', 'pointerup', 'pointerleave', 'pointercancel', 'wheel']) {
      element.addEventListener(name, soon, { passive: true })
    }
    root.addEventListener('keyup', soon)
    root.addEventListener('pagehide', () => map.liveLeave())

    Object.assign(map, {
      // {spaceKey, roomName, relayURL, me: {id, name}}
      async liveJoin(config) {
        map.liveLeave()
        const mine = ++turn
        try {
          const subtle = root.crypto && root.crypto.subtle
          if (!subtle) throw new Error('This page cannot seal what it sends.')
          const { roomID, key } = await roomKeys(config.spaceKey, config.roomName, subtle)
          if (mine !== turn) return
          room = new CanvasRoom({
            roomID, key, relayURL: config.relayURL, WebSocketImpl: WebSocketImpl || root.WebSocket,
            me: Object.assign({ color: colorOf(config.me.id) }, config.me),
            callbacks: {
              onLayout: (layout, last) => post('liveLayout', { layout: JSON.stringify(layout), last }),
              onCards: (cards) => post('liveCards', { cards: JSON.stringify(cards) }),
              onPicture: (ref, data) => post('livePicture', { ref, data }),
              onWanted: () => post('liveWanted', {}),
              onStatus: (status) => post('liveStatus', { status }),
              onPeers: (peers) => {
                map.setPeers(peers)
                const people = new Map(peers.map((peer) => [peer.who, { id: String(peer.who), name: String(peer.name || ''), color: String(peer.color || '') }]))
                const list = [...people.values()], text = JSON.stringify(list)
                if (text !== map.livePeople) { map.livePeople = text; post('livePeers', { peers: list }) }
              },
            },
          })
          room.connect()
          look()
        } catch (error) {
          post('liveStatus', { status: 'offline', message: String(error && error.message || error) })
        }
      },
      liveLeave() {
        turn += 1
        if (!room) return
        const leaving = room
        room = null
        leaving.close()
      },
      liveLayout(layout, whole) { if (room) room.sendLayout(layout, whole) },
      liveCards(cards) { if (room) room.sendCards(cards) },
      livePicture(ref, data) { if (room) room.sendPicture(ref, data) },
      // The selection moved by a menu or a key: the others see it too.
      liveLook: soon,
    })
  }

  root.ForeverLMLiveCanvas = { CanvasRoom, attach, colorOf, open, pieces, roomKeys, seal }
})(globalThis)

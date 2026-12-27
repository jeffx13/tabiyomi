import { AutoScroll, wordCount } from './autoscroll.js'
import { post } from './app.js'
import { frameOf, loading, menu, note, pagePoint } from './dom.js'
import { lookup } from './lookup.js'
import { hideMenu } from './menu.js'
import { pinch } from './pinch.js'
import { relocations } from './position.js'
import { appCurl, kind, options, view } from './state.js'
import { plainText } from './text.js'
import { setsVertical } from './vertical.js'
import { watchTurn } from './web-book.js'

export const touching = () => !!(fingers || lookup || pinch || curlDrag?.on || !menu.hidden || !note.hidden
    || !loading.hidden)

export const autoScroll = new AutoScroll({
    renderer: () => view?.renderer,
    section: () => {
        const middle = innerHeight / 2
        const contents = view.renderer.getContents()
        return (contents.find(({ doc }) => {
            const { top, bottom } = frameOf(doc).getBoundingClientRect()
            return top <= middle && bottom > middle
        }) ?? contents[0])?.doc
    },
    screen: () => {
        const range = view.lastLocation?.range
        const shown = range ? [range.cloneContents()]
            : view.isFixedLayout ? view.renderer.getContents().map(c => c.doc.body) : []
        return {
            words: shown.reduce((sum, part) => sum + wordCount(plainText(part)), 0),
            picture: shown.some(part => part.querySelector('img, svg, image, video')),
        }
    },
    page: () => view.renderer.page == null ? view.lastLocation?.cfi
        : `${view.renderer.primaryIndex}:${view.renderer.page}`,
    busy: touching,
    turn: () => appCurl()
        ? post('curl', { phase: 'tap', forward: true, rtl: view.book.dir === 'rtl' })
        : next(),
    ended: () => post('autoScroll', { on: false }),
})

let curlDrag = null

export let movedAt = -Infinity

export const onCurlStart = (e, doc) => {
    if (curlDrag?.on) post('curl', { phase: 'cancel', ...curlDrag.last })
    curlDrag = null
    if (!appCurl() || e.touches.length !== 1 || lookup || !menu.hidden) return
    const p = pagePoint(doc, e.touches[0])
    curlDrag = { doc, start: p, last: p, at: performance.now(), v: 0, on: false }
}

export const onCurlMove = (e, doc) => {
    const d = curlDrag
    if (!d || d.doc !== doc) return
    const sel = doc.getSelection()
    if (sel && !sel.isCollapsed) {
        if (d.on) post('curl', { phase: 'cancel', ...d.last })
        curlDrag = null
        return
    }
    const p = pagePoint(doc, e.touches[0])
    const now = performance.now()
    if (!d.on) {
        const dx = p.x - d.start.x, dy = p.y - d.start.y
        if (Math.abs(dx) < 12 || Math.abs(dx) < Math.abs(dy) * 1.2) return
        d.on = true
        hideMenu()
        const rtl = view.book.dir === 'rtl'
        post('curl', { phase: 'start', ...d.start, forward: (dx < 0) !== rtl, rtl })
    }
    e.preventDefault()
    d.v = (p.x - d.last.x) / Math.max(1, now - d.at)
    d.last = p
    d.at = now
    post('curl', { phase: 'move', ...p })
}

export const onCurlEnd = (doc, cancelled) => {
    const d = curlDrag
    if (!d || d.doc !== doc) return
    curlDrag = null
    if (!d.on) return
    const v = performance.now() - d.at > 80 ? 0 : d.v
    post('curl', { phase: cancelled ? 'cancel' : 'end', ...d.last, v })
}

let swipe = null

export const onSwipeStart = (e, doc) => {
    swipe = view.isFixedLayout && options.view !== 'scrolled' && e.touches.length === 1
        && !lookup && menu.hidden ? pagePoint(doc, e.touches[0]) : null
}

export const onSwipeEnd = (e, doc) => {
    const from = swipe
    swipe = null
    const sel = doc.getSelection()
    if (!from || e.touches.length || sel && !sel.isCollapsed) return
    const p = pagePoint(doc, e.changedTouches[0])
    const dx = p.x - from.x, dy = p.y - from.y
    if (Math.abs(dx) < 40 || Math.abs(dx) < Math.abs(dy) * 1.2) return
    void (dx < 0 ? goRight() : goLeft())
}

let peeking = null

let fingers = 0

const pendingChanges = new Set()

export const changed = what => {
    if (!appCurl() || pendingChanges.has(what)) return
    pendingChanges.add(what)
    queueMicrotask(() => {
        pendingChanges.delete(what)
        post('changed', { what })
    })
}

export const peek = async step => {
    const r = view?.renderer
    if (!appCurl() || !r || fingers || lookup || pinch || !menu.hidden || !note.hidden
        || !loading.hidden) return 'busy'
    const grab = () => post('grab')
    if (!step) return await grab() ? 'ok' : 'busy'
    if (!r.getPageTurnKey(step)) return 'none'
    peeking?.abort()
    const stop = peeking = new AbortController()
    const seen = await r.previewPage(step > 0, grab, stop.signal)
    return seen?.value ? 'ok' : 'busy'
}

export const turnNow = async (forward, provisional = false) => {
    movedAt = performance.now()
    peeking?.abort()
    hideMenu()
    if (forward && view.renderer.atEnd) {
        if (!provisional) post('end')
        return false
    }
    if (!forward && view.renderer.atStart) return false
    if (provisional && kind === 'web' && !setsVertical()
        && !view.renderer.getPageTurnKey(forward ? 1 : -1)) return 'later'
    const moves = relocations
    const turn = forward ? watchTurn(1, view.next()) : watchTurn(-1, view.prev())
    await (view.book.isFetching?.() ? Promise.race([turn, new Promise(r => setTimeout(r, 400))]) : turn)
    // Count before painting, or a move from elsewhere gets counted
    const moved = relocations !== moves
    await new Promise(r => requestAnimationFrame(() => requestAnimationFrame(r)))
    return moved
}

const atEndThen = async go => {
    if (view.renderer.atEnd) {
        post('end')
        return
    }
    await go()
}
export const next = () => {
    movedAt = performance.now()
    return atEndThen(() => watchTurn(1, view.next()))
}
export const prev = () => {
    movedAt = performance.now()
    return watchTurn(-1, view.prev())
}
export const goLeft = () => view.book.dir === 'rtl' ? next() : prev()
export const goRight = () => view.book.dir === 'rtl' ? prev() : next()

export const touched = () => { movedAt = performance.now() }
export const rested = () => { movedAt = -Infinity }
export const setFingers = count => { fingers = count }
export const stopPeeking = () => peeking?.abort()

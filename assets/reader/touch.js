import { lastTapOnAnnotation } from './annotations.js'
import { post } from './app.js'
import { menu, outerRect, pagePoint } from './dom.js'
import { closeNote } from './footnotes.js'
import { translations } from './look.js'
import { closeLookup, lookup, lookupEnding } from './lookup.js'
import { bindSelection, hideMenu, menuAgain, selectionCleared } from './menu.js'
import { onPinchEnd, onPinchMove, onPinchStart, zoomImage } from './pinch.js'
import { unmarkPlace } from './places.js'
import { appCurl, options, view } from './state.js'
import { markAlignment } from './styles.js'
import { applyGuide } from './guide.js'
import {
    goLeft, goRight, next, onCurlEnd, onCurlMove, onCurlStart, onSwipeEnd, onSwipeStart, onWheel, prev,
    setFingers, stopPeeking, touched,
} from './turns.js'
import { upright } from './vertical.js'

export const onLoad = ({ detail: { doc, index } }) => {
    markAlignment(doc)
    upright(doc)
    applyGuide(doc)
    translations.load(doc)
    bindTouches(doc, doc)
    doc.addEventListener('keydown', onKey)
    bindSelection(doc, index)
}

export const bindTouches = (target, doc) => {
    target.addEventListener('click', e => setTimeout(() => onTap(e, doc), 0))
    target.addEventListener('touchstart', e => {
        endPress()
        held = false
        if (e.touches.length !== 1) return
        const { clientX: x, clientY: y, screenX, screenY } = e.touches[0]
        press = {
            screenX, screenY,
            timer: setTimeout(() => {
                if (!options.locked) return menuAgain(doc, { x, y })
                held = true
                post('locked')
            }, 500),
        }
    }, { passive: true })
    target.addEventListener('touchmove', e => {
        const { screenX, screenY } = e.touches[0]
        if (press && Math.hypot(screenX - press.screenX, screenY - press.screenY) > 10) endPress()
    }, { passive: true })
    // The browser cancels the pointer when scrolling starts, touch events continue
    for (const type of ['touchend', 'touchcancel', 'pointercancel'])
        target.addEventListener(type, endPress, { passive: true })
    target.addEventListener('touchstart', e => {
        setFingers(e.touches.length)
        stopPeeking()
    }, { passive: true })
    for (const type of ['touchend', 'touchcancel'])
        target.addEventListener(type, e => setFingers(e.touches.length), { passive: true })
    target.addEventListener('touchstart', e => onPinchStart(e, doc), { passive: true })
    target.addEventListener('touchmove', e => onPinchMove(e, doc), { capture: true, passive: false })
    target.addEventListener('touchend', onPinchEnd, { passive: true })
    target.addEventListener('touchcancel', onPinchEnd, { passive: true })
    target.addEventListener('touchstart', e => onCurlStart(e, doc), { passive: true })
    target.addEventListener('touchmove', e => onCurlMove(e, doc), { passive: false })
    target.addEventListener('touchend', () => onCurlEnd(doc, false), { passive: true })
    target.addEventListener('touchcancel', () => onCurlEnd(doc, true), { passive: true })
    target.addEventListener('touchstart', e => onSwipeStart(e, doc), { passive: true })
    target.addEventListener('touchend', e => onSwipeEnd(e, doc), { passive: true })
    target.addEventListener('wheel', onWheel, { passive: true })
    for (const type of ['touchstart', 'touchmove', 'touchend'])
        target.addEventListener(type, touched, { passive: true })
}

let press = null

let held = false

const endPress = () => {
    clearTimeout(press?.timer)
    press = null
}

const isPage = (doc, img) => {
    const { left, right, top, bottom } = outerRect(doc, img.getBoundingClientRect())
    return view.isFixedLayout || !!navigator.maxTouchPoints
        && (right - left) * (bottom - top) > innerWidth * innerHeight * 0.6
}

export const edgeAt = x => options.taps === 'none' || options.view === 'scrolled' ? null
    : x < innerWidth * 0.3 ? 'left' : x > innerWidth * 0.7 ? 'right' : null

const turnFrom = edge => {
    post('edgeTap')
    if (appCurl()) {
        const rtl = view.book.dir === 'rtl'
        const forward = options.taps === 'forward' || (edge === 'right') !== rtl
        return post('curl', { phase: 'tap', forward, rtl })
    }
    if (options.taps === 'forward') return next()
    return edge === 'left' ? goLeft() : goRight()
}

const onTap = (e, doc) => {
    unmarkPlace()
    if (options.locked) {
        if (held) return
        const edge = edgeAt(pagePoint(doc, e).x)
        return edge ? turnFrom(edge) : post('locked')
    }
    if (e.defaultPrevented) return
    if (e.target?.closest?.('a[href]')) return
    if (performance.now() - lastTapOnAnnotation < 400) return
    if (lookup) {
        lookupEnding(300)
        return
    }
    if (!menu.hidden || performance.now() - selectionCleared < 350) {
        hideMenu()
        return
    }
    const sel = doc.getSelection()
    if (sel && !sel.isCollapsed) return
    const edge = edgeAt(pagePoint(doc, e).x)
    if (!edge) {
        const img = e.target?.closest?.('img, image')
        if (img && !isPage(doc, img)) zoomImage(img)
        else post('chrome')
        return
    }
    return turnFrom(edge)
}

const onKey = e => {
    if (e.defaultPrevented) return
    if (e.altKey && e.key === 'ArrowLeft') { e.preventDefault(); post('back'); return }
    if (e.altKey) return
    const mod = e.ctrlKey || e.metaKey
    const scrolled = options.view === 'scrolled'
    if (mod && e.key === 'f') { e.preventDefault(); post('search'); return }
    if (mod) return
    const turns = ['ArrowLeft', 'ArrowRight', 'ArrowUp', 'ArrowDown', 'PageUp', 'PageDown', ' ']
    if (lookup && turns.includes(e.key)) { e.preventDefault(); closeLookup(); return }
    switch (e.key) {
        case 'ArrowLeft': e.preventDefault(); goLeft(); break
        case 'ArrowRight': e.preventDefault(); goRight(); break
        case 'ArrowUp': if (!scrolled) { e.preventDefault(); prev() } break
        case 'ArrowDown': if (!scrolled) { e.preventDefault(); next() } break
        case 'PageUp': e.preventDefault(); prev(); break
        case 'PageDown': e.preventDefault(); next(); break
        case ' ': e.preventDefault(); e.shiftKey ? prev() : next(); break
        case 'Escape': {
            const closed = [hideMenu(), closeNote()]
            if (!closed.includes(true)) post('escape')
            break
        }
    }
}
addEventListener('keydown', onKey)

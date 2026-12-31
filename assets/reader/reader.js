import './older-webkit.js'
import { addAnnotation, annotations, removeAnnotation, toggleBookmark } from './annotations.js'
import { active, inApp, params, platformReady, post } from './app.js'
import { details, open } from './book.js'
import { bookEl, toBase64 } from './dom.js'
import { closeNote } from './footnotes.js'
import { setOptions } from './look.js'
import { endLookup, holdLookup } from './lookup.js'
import { hideMenu, menuFinger, showAnnotationMenu } from './menu.js'
import { glossAgain } from './gloss.js'
import { placeOf, toFull } from './places.js'
import { namePage, sendRelocate } from './position.js'
import { pictureScan, pictures, search, searchStop } from './search.js'
import { kind, view } from './state.js'
import { textIndexBuilds } from './text-index.js'
import { pageEnd, storyText } from './story.js'
import { bindTouches } from './touch.js'
import { autoScroll, changed, next, peek, prev, turnNow } from './turns.js'
import { textAt, ttsClear, ttsFollow, ttsLeave, ttsMark } from './voice.js'
import { heldUp, refill } from './web-book.js'

globalThis.reader = {
    open,
    setOptions,
    next, prev, turnNow, peek,
    goTo: target => view.goTo(target, { focus: true }),
    goToStored: async (cfi, index, id) => {
        const found = [...annotations.values()].find(a => a.id === id)
        const went = await view.goTo(toFull(found?.cfi ?? cfi, index), { focus: true })
        if (went && found?.kind === 'highlight') showAnnotationMenu(found)
    },
    showPlace: async position => {
        const place = await placeOf(position)
        if (place) await view.renderer.goTo(place)
        if (view.lastLocation) sendRelocate(view.lastLocation)
    },
    goToFraction: f => view.goToFraction(Math.min(Math.max(f, 0), 1)),
    goToPage: label => {
        const want = String(label).trim().toLowerCase()
        const item = (view.book.pageList ?? []).find(p => String(p.label).trim().toLowerCase() === want)
        if (item) return view.goTo(item.href)
        const n = Number(want), total = kind === 'web' ? 0 : view.lastLocation?.location?.total
        if (!Number.isInteger(n) || n < 1 || !total) return
        const at = Math.min(n, total) - 1
        namePage(at)
        return view.goToLocation(at)
    },
    search,
    pageEnd,
    storyText,
    glossAgain,
    pictures,
    picture: async n => {
        const blob = await pictureScan?.found[n]?.()
        return blob ? toBase64(blob) : null
    },
    showHit: async cfi => {
        await view.showHit(cfi)
        changed('page')
    },
    clearSearch: () => {
        searchStop?.abort()
        view.clearSearch()
        changed('page')
    },
    addAnnotation: a => {
        addAnnotation(a)
        changed('page')
        if (a.kind === 'bookmark' && view.lastLocation) sendRelocate(view.lastLocation)
    },
    removeAnnotation: id => {
        const kind = [...annotations.values()].find(a => a.id === id)?.kind
        removeAnnotation(id)
        changed('page')
        if (kind === 'bookmark' && view.lastLocation) sendRelocate(view.lastLocation)
    },
    toggleBookmark,
    details,
    ttsMark, ttsLeave, ttsFollow, ttsClear, textAt,
    autoScroll: state => autoScroll.set(state),
    ttsStats: () => ({ indexes: textIndexBuilds }),
    sectionHtml: async index => {
        try {
            const doc = await view.book.sections[index]?.createDocument?.()
            return doc ? new XMLSerializer().serializeToString(doc) : ''
        } catch {
            return ''
        }
    },
    hideMenu: () => { hideMenu(); closeNote() },
    endLookup,
    holdLookup,
    retry: anew => {
        view?.book?.failed?.clear()
        return Promise.all((view?.renderer?.getContents() ?? [])
            .filter(c => c.index === anew).map(c => refill(c.doc, c.index)))
    },
    askAgain: index => index < view.renderer.primaryIndex && heldUp(-1)
        ? prev() : view.goTo(index, { focus: true }),
}

for (const [name, fn] of Object.entries(globalThis.reader)) {
    globalThis.reader[name] = (...args) => {
        active(name)
        return fn(...args)
    }
}
globalThis.reader.menuFinger = menuFinger

bindTouches(bookEl, document)
addEventListener('online', () => globalThis.reader.retry())

await platformReady
post('ready', {})
if (!inApp && params.get('book')) {
    const opts = params.get('options')
    open({ url: params.get('book'), textStart: true, options: opts ? JSON.parse(opts) : {} })
}

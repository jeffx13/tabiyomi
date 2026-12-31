import { drawSection } from './annotations.js'
import { post } from './app.js'
import { loading } from './dom.js'
import { translations } from './look.js'
import { sendRelocate, textBytes } from './position.js'
import { kind, view } from './state.js'
import { markAlignment } from './styles.js'
import { upright } from './vertical.js'
import { textIndexes } from './text-index.js'
import { changed } from './turns.js'
import { eraseVoice, ttsUnit } from './voice.js'

let searchingLoaded = false
let onDevice = new Set()

let waiting = null

let covered = false
export const cover = on => { covered = on }

export const hideLoading = () => {
    clearTimeout(waiting?.timer)
    waiting = null
    if (!loading.hidden) changed('shown')
    loading.hidden = true
}

const watchLoading = (title, turn) => {
    if (waiting || covered) return
    const mine = waiting = {
        timer: setTimeout(() => {
            loading.querySelector('.title').textContent = title ?? ''
            loading.hidden = false
        }, 400),
    }
    const done = () => { if (waiting === mine) hideLoading() }
    turn.then(done, done)
}

export const watchTurn = (step, turn) => {
    if (view.book.isFetching?.()) watchLoading(view.book.toc[view.renderer.primaryIndex + step]?.label, turn)
    return turn
}

export const bookEnds = dir => {
    const { book, renderer } = view
    if (!(dir > 0 ? renderer.atEnd : renderer.atStart)) return false
    const last = dir > 0 ? book.sections.length - 1 : 0
    return kind !== 'web' || renderer.getContents().some(c => c.index === last || book.locked.has(c.index + dir))
}

export const heldUp = dir => kind === 'web' && !!view?.renderer
    && (dir > 0 ? view.renderer.atEnd : view.renderer.atStart) && !bookEnds(dir)

const EMPTY = '<!DOCTYPE html><html><body></body></html>'

const parsed = html => new DOMParser().parseFromString(html, 'text/html')

export const makeWebBook = ({ sections, title, language }) => {
    const cache = new Map()
    const failed = new Set()
    const locked = new Set(sections.flatMap((s, i) => s.locked ? [i] : []))
    const fetchHtml = async index => {
        let timer
        const late = new Promise(resolve => { timer = setTimeout(resolve, 45000) })
        const page = await Promise.race([post('section', { index }), late]).catch(() => null)
        clearTimeout(timer)
        const got = typeof page === 'string'
        failed[got ? 'delete' : 'add'](index)
        if (got) locked.delete(index)
        return got ? page : null
    }
    const pending = new Set()
    const html = index => {
        if (!cache.has(index)) {
            const fetched = fetchHtml(index)
            cache.set(index, fetched)
            pending.add(index)
            fetched.then(page => {
                pending.delete(index)
                if (page == null && cache.get(index) === fetched) cache.delete(index)
            })
        }
        return cache.get(index)
    }
    const urls = new Map()
    return {
        metadata: { title, language },
        dir: 'ltr',
        toc: sections.map((s, i) => ({ label: s.title, href: `${i}` })),
        sections: sections.map((s, i) => ({
            id: `${i}`,
            linear: 'yes',
            size: 3000,
            ready: async jump => {
                if (jump) failed.delete(i)
                else if (locked.has(i)) return false
                if (!failed.has(i)) {
                    const fetched = html(i)
                    watchLoading(s.title, fetched)
                    await fetched
                }
                return !failed.has(i)
            },
            refused: () => post('refused', { index: i }),
            get shut() { return failed.has(i) || locked.has(i) },
            load: async () => {
                const page = await html(i)
                if (page == null) throw new Error('refused')
                const url = URL.createObjectURL(new Blob([page], { type: 'text/html' }))
                if (!urls.has(i)) urls.set(i, new Set())
                urls.get(i).add(url)
                return url
            },
            unload: () => {
                for (const url of urls.get(i) ?? []) URL.revokeObjectURL(url)
                urls.delete(i)
            },
            createDocument: async () => parsed(locked.has(i) || searchingLoaded && !cache.has(i) && !onDevice.has(i)
                ? EMPTY
                : await (cache.get(i) ?? fetchHtml(i)) ?? EMPTY),
            loaded: () => cache.has(i),
            resolveHref: href => String(href).startsWith('#') ? `${i}${href}` : href,
        })),
        resolveHref: href => {
            const [i, frag] = String(href).split('#')
            const index = i === '' ? NaN : Number(i)
            if (!Number.isInteger(index)) return null
            return { index, anchor: frag ? doc => doc.getElementById(frag) : () => 0 }
        },
        splitTOCHref: href => String(href).split('#'),
        getTOCFragment: (doc, id) => doc.getElementById(id),
        isExternal: href => /^[a-z][\w+.-]*:/i.test(href),
        again: async index => {
            cache.delete(index)
            const page = await html(index)
            return page == null ? null : parsed(page)
        },
        failed,
        locked,
        isFetching: () => pending.size > 0,
    }
}

export const refill = async (doc, index) => {
    const fetched = view.book.again(index)
    const here = () => view.lastLocation?.section?.current === index
    if (here()) watchLoading(view.book.toc[index]?.label, fetched)
    const page = await fetched
    if (!page) return
    doc.head.append(...[...page.head.querySelectorAll('style')].map(n => doc.importNode(n, true)))
    // Insert before removing: foliate breaks on an empty body
    const old = [...doc.body.childNodes]
    old[0].after(...[...page.body.childNodes].map(n => doc.importNode(n, true)))
    for (const n of old) n.remove()
    textIndexes.delete(doc)
    textBytes.delete(doc)
    translations.refilled(doc)
    if (ttsUnit?.doc === doc) eraseVoice()
    markAlignment(doc)
    upright(doc)
    drawSection(index)
    changed('page')
    if (here()) sendRelocate(view.lastLocation)
}

export const searchLoadedOnly = (value, here = new Set()) => {
    searchingLoaded = value
    onDevice = here
}

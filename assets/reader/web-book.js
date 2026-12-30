import { drawSection } from './annotations.js'
import { post } from './app.js'
import { loading } from './dom.js'
import { translations } from './look.js'
import { goToPlace, takeUnplaced } from './places.js'
import { sendRelocate, textBytes } from './position.js'
import { options, view } from './state.js'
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

export const makeWebBook = ({ sections, title, language }) => {
    const cache = new Map()
    const failed = new Set()
    const fetchHtml = (index, forget) => {
        let timer
        const late = new Promise((_, reject) => {
            timer = setTimeout(() => reject(new Error(options.labels.slow)), 45000)
        })
        return Promise.race([post('section', { index }), late]).then(page => {
            if (typeof page !== 'string') throw new Error('no text')
            failed.delete(index)
            return page
        }).catch(e => {
            failed.add(index)
            forget?.()
            const text = s => String(s).replace(/[<&]/g, '')
            const update = options.labels.update
                ? `<p><a href="#mg-update">${text(options.labels.update)}</a></p>`
                : ''
            return `<!DOCTYPE html><html><body><p class="mg-error">${
                text(e?.message ?? e)}</p><p><a href="#mg-retry-${index}">${
                text(options.labels.retry)}</a></p>${update}</body></html>`
        }).finally(() => clearTimeout(timer))
    }
    const pending = new Set()
    const html = index => {
        if (!cache.has(index)) {
            const fetched = fetchHtml(index, () => cache.delete(index))
            cache.set(index, fetched)
            pending.add(index)
            fetched.finally(() => pending.delete(index))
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
            load: async () => {
                const fetched = html(i)
                queueMicrotask(() => {
                    if (view?.renderer?.shadowRoot?.getElementById('container')?.style.opacity === '0')
                        watchLoading(s.title, fetched)
                })
                const url = URL.createObjectURL(new Blob([await fetched], { type: 'text/html' }))
                if (!urls.has(i)) urls.set(i, new Set())
                urls.get(i).add(url)
                return url
            },
            unload: () => {
                for (const url of urls.get(i) ?? []) URL.revokeObjectURL(url)
                urls.delete(i)
            },
            createDocument: async () => new DOMParser().parseFromString(
                searchingLoaded && !cache.has(i) && !onDevice.has(i)
                    ? '<!DOCTYPE html><html><body></body></html>'
                    : await (cache.get(i) ?? fetchHtml(i)),
                'text/html'),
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
        retry: (index, anew) => {
            if (anew) cache.delete(index)
            return html(index)
        },
        failed,
        isFetching: () => pending.size > 0,
    }
}

export const bindRetry = (doc, index) => {
    for (const a of doc.querySelectorAll('a[href^="#mg-retry-"], a[href="#mg-update"]')) {
        a.addEventListener('click', e => {
            e.preventDefault()
            if (options.locked) return
            e.stopImmediatePropagation()
            if (a.getAttribute('href') === '#mg-update') post('update', {})
            else refill(doc, index)
        }, true)
    }
}

export const refill = async (doc, index, anew = false) => {
    view.book.retry?.(index, anew)
    const fetched = view.book.sections[index].createDocument()
    const here = () => view.lastLocation?.section?.current === index
    if (here()) watchLoading(view.book.toc[index]?.label, fetched)
    const page = await fetched
    if (!anew && !doc.querySelector('p.mg-error')) return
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
    bindRetry(doc, index)
    drawSection(index)
    changed('page')
    if (!here()) return
    const place = takeUnplaced()
    if (place?.index === index) {
        view.renderer.render()
        await goToPlace(place)
    } else sendRelocate(view.lastLocation)
}

export const searchLoadedOnly = (value, here = new Set()) => {
    searchingLoaded = value
    onDevice = here
}

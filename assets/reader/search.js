import { compare } from './foliate/epubcfi.js'
import { findPictures } from './pictures.js'
import { post, report } from './app.js'
import { kind, view } from './state.js'
import { changed } from './turns.js'
import { searchLoadedOnly } from './web-book.js'

const notLoaded = (book, among) =>
    [...new Set([...book.failed ?? [], ...book.locked ?? []])].filter(among).sort((a, b) => a - b)

export let searchStop = null

export const search = async (query, all = false, here = [], upTo = null) => {
    searchStop?.abort()
    const stop = searchStop = new AbortController()
    view.clearSearch()
    changed('page')
    if (!query?.trim()) return
    searchLoadedOnly(kind === 'web' && !all, new Set(here))
    const { book } = view
    try {
        for await (const result of view.search({
            query, matchCase: false, matchDiacritics: false, matchWholeWords: false,
            signal: stop.signal,
        })) {
            if (stop.signal.aborted) return
            if (result === 'done') break
            if (upTo && result.index > upTo.index) break
            if (result.progress != null) post('searchProgress', { progress: result.progress })
            if (result.subitems) {
                const items = result.subitems
                    .filter(hit => !upTo || compare(hit.cfi, upTo.cfi) < 0)
                    .map(({ cfi, excerpt }) => ({ cfi, excerpt }))
                if (items.length) post('searchResults', {
                    query, index: result.index, label: result.label, items,
                })
            }
        }
    } catch (e) {
        report('search', e)
    } finally {
        if (stop === searchStop) searchLoadedOnly(false)
    }
    if (!stop.signal.aborted) post('searchDone', {
        query, all: kind !== 'web' || all,
        failed: notLoaded(book, i => (all || here.includes(i)) && !(upTo && i > upTo.index)),
    })
}

export let pictureScan = null

export const pictures = async (all = false) => {
    const scan = pictureScan = { found: [] }
    const opened = view
    const everything = kind !== 'web' || all
    const stopped = () => scan !== pictureScan || view !== opened
    let told = 0
    await findPictures({
        book: opened.book,
        covers: index => everything || opened.book.sections[index].loaded(),
        cfiOf: (index, range) => opened.getCFI(index, range),
        stopped,
        progress: progress => {
            if (progress - told >= 0.02) post('pictureProgress', { progress: told = progress })
        },
        found: (item, whole) => {
            scan.found.push(whole)
            post('picture', item)
        },
    })
    if (!stopped()) post('picturesDone', {
        all: everything, failed: notLoaded(opened.book, () => everything),
    })
}

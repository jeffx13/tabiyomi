import {
    addAnnotation, annotationRange, colors, highlight, removeAnnotation,
} from './annotations.js'
import { post } from './app.js'
import { menu, onScreen, outerRect } from './dom.js'
import { closeNote, inNote } from './footnotes.js'
import {
    closeLookup, isLookedUp, keepLookup, lookUp, lookup, lookupEnding, markLookup, tryOr,
} from './lookup.js'
import { options, view } from './state.js'
import { textFrom } from './text-index.js'
import { copyText, hasWords, isShort, isWord, langOf, selectionText, sentenceOf } from './text.js'
import { changed } from './turns.js'

export let selectionCleared = -Infinity

export const dropSelection = () => {
    for (const { doc } of view?.renderer?.getContents() ?? [])
        doc?.getSelection()?.removeAllRanges()
    hideMenu()
    closeNote()
}

let selectionTimer

let menuFor = null // { doc, index, range } or { annotation, range }

// A menu tap can clear the selection, don't close the card then
let menuTapAt = -Infinity

let touchDownAt = -Infinity

let touchUpAt = -Infinity

const onSelection = (doc, index) => {
    clearTimeout(selectionTimer)
    const collapsed = doc.getSelection()?.isCollapsed ?? true
    if (lookup && !collapsed) keepLookup()
    selectionTimer = setTimeout(() => {
        if (options.locked) return
        const sel = doc.getSelection()
        if (!sel || sel.isCollapsed || sel.rangeCount === 0 || !sel.toString().trim()) {
            if (lookup?.doc === doc && performance.now() - menuTapAt < 1000) {
                markLookup()
                return
            }
            if (menuFor?.doc === doc) {
                hideMenu()
                selectionCleared = performance.now()
            }
            // A tap that clears the selection may fire no click or touch events
            if (lookup?.doc === doc && !lookup.held)
                lookupEnding(touchDownAt > touchUpAt ? 1200 : 100)
            return
        }
        const range = sel.getRangeAt(0).cloneRange()
        const text = selectionText(range)
        if (lookup || (options.instantLookup && isWord(text))) lookUp(doc, index, range)
        else if (hasWords(text) && isShort(text)) {
            post('prefetch', { text, lang: langOf(doc), ...tryOr(() => sentenceOf(range), { context: text, contextAt: 0 }) })
        }
        showSelectionMenu(doc, index, range)
    }, lookup && !collapsed ? 400 : 140)
}

export const menuAgain = (doc, { x, y }) => {
    const selection = doc.getSelection()
    if (!menu.hidden || lookup || (selection?.isCollapsed ?? true)) return
    const near = 10
    if (![...selection.getRangeAt(0).getClientRects()].some(r =>
        x >= r.left - near && x <= r.right + near && y >= r.top - near && y <= r.bottom + near)) return
    const content = view.renderer.getContents().find(c => c.doc === doc)
    if (content) onSelection(doc, content.index)
}

const menuRow = (...buttons) => {
    const div = document.createElement('div')
    div.className = 'row'
    div.append(...buttons)
    return div
}

let press = null

const pressOn = b => {
    const r = b.getBoundingClientRect()
    const on = (x, y) => x >= r.left && x <= r.right && y >= r.top && y <= r.bottom
    b.classList.add('pressed')
    menuTapAt = performance.now()
    const ended = () => {
        press = null
        b.classList.remove('pressed')
    }
    return {
        b,
        moved: (x, y) => b.classList.toggle('pressed', on(x, y)),
        lifted: (x, y) => {
            ended()
            if (on(x, y)) b.click()
        },
        cancelled: ended,
    }
}

export const menuFinger = (does, x, y) => {
    if (does !== 'down') return press?.[does](x, y)
    const b = document.elementFromPoint(x, y)?.closest('#menu button')
    press = b ? pressOn(b) : null
}

export const button = (label, action, cls) => {
    const b = document.createElement('button')
    b.type = 'button'
    b.textContent = label
    if (cls) b.className = cls
    // A tap drops the selection and the menu before click fires
    b.addEventListener('touchstart', e => { e.preventDefault(); press = pressOn(b) }, { passive: false })
    b.addEventListener('touchmove', ({ changedTouches: [t] }) => {
        if (press?.b === b) press.moved(t.clientX, t.clientY)
    }, { passive: true })
    b.addEventListener('touchcancel', () => { if (press?.b === b) press.cancelled() })
    b.addEventListener('touchend', e => {
        e.preventDefault()
        const [t] = e.changedTouches
        if (press?.b === b) press.lifted(t.clientX, t.clientY)
    })
    b.addEventListener('pointerdown', e => {
        e.preventDefault()
        menuTapAt = performance.now()
    })
    b.addEventListener('mousedown', e => e.preventDefault())
    b.addEventListener('click', e => { e.preventDefault(); action() })
    return b
}

const place = (rects, gap = 10, under = false) => {
    menu.hidden = false
    menu.style.left = '0'
    menu.style.top = '0'
    const m = menu.getBoundingClientRect()
    const first = rects[0], last = rects.at(-1)
    const all = [...rects]
    const high = Math.min(...all.map(r => r.top)), low = Math.max(...all.map(r => r.bottom))
    const top = options.insets.top + 4
    const bottom = innerHeight - options.insets.bottom - 4
    const places = [high - m.height - gap, low + gap]
    const y = (under ? places.reverse() : places).find(y => y >= top && y + m.height <= bottom)
        ?? Math.max(top, (high + low - m.height) / 2)
    const cx = (Math.min(first.left, last.left) + Math.max(first.right, last.right)) / 2
    const x = Math.min(Math.max(8, cx - m.width / 2), innerWidth - m.width - 8)
    menu.style.left = `${Math.round(x)}px`
    menu.style.top = `${Math.round(y)}px`
    post('menuAt', { at: [Math.round(x), Math.round(y), m.width, m.height] })
}

const showSelectionMenu = (doc, index, range) => {
    const l = options.labels
    const text = selectionText(range)
    const noted = inNote(doc)
    menuFor = { doc, index, range }
    menu.classList.remove('stack')
    const words = hasWords(text)
    menu.replaceChildren(...[
        button(l.copy, () => {
            post('copy', { text: copyText(range) })
            closeLookup()
            clearSelection(doc)
        }),
        words && !isLookedUp(doc, range) && button(isShort(text) ? l.lookup : l.translate, () => lookUp(doc, index, range)),
        words && button(l.ask, () => lookUp(doc, index, range, { ask: true })),
        !noted && button(l.highlight, () => {
            const a = highlight(doc, index, range)
            closeLookup()
            clearSelection(doc)
            if (a) showAnnotationMenu(a)
        }),
        !noted && l.readAloud && words && button(l.readAloud, () => {
            post('readFrom', { index, ...textFrom(doc, range.startContainer, range.startOffset) })
            closeLookup()
            clearSelection(doc)
        }),
    ].filter(Boolean))
    placeMenu()
    post('menu')
}

const menuRange = () => {
    try {
        return menuFor.range ?? annotationRange(menuFor.annotation)
    } catch {
        return null
    }
}

const placeMenu = () => {
    const range = menuRange()
    const rects = [...range?.getClientRects() ?? []].filter(r => r.width || r.height)
        .map(r => outerRect(range.startContainer.ownerDocument, r))
    const [first, last] = [rects[0], rects.at(-1)]
    if (menuFor.annotation) {
        const middle = { left: innerWidth / 2, right: innerWidth / 2, top: innerHeight / 2, bottom: innerHeight / 2 }
        place([first ?? middle, last ?? middle])
    } else if (first) {
        fitRows()
        place([first, last], 24, !!lookup && options.lookupEdge !== 'bottom'
            && first.top + last.bottom > innerHeight)
    }
}

const fitRows = () => {
    const buttons = [...menu.querySelectorAll('button')]
    menu.classList.remove('stack')
    menu.replaceChildren(...buttons)
    menu.hidden = false
    menu.style.left = '0'
    menu.style.top = '0'
    if (menu.scrollWidth <= menu.clientWidth) return
    const widths = buttons.map(b => b.offsetWidth)
    const width = list => list.reduce((a, b) => a + b, 0)
    const least = buttons.length < 4 ? 1 : 2
    let cut = least, widest = Infinity
    for (let i = least; i <= buttons.length - least; i++) {
        const w = Math.max(width(widths.slice(0, i)), width(widths.slice(i)))
        if (w <= widest) [cut, widest] = [i, w]
    }
    menu.classList.add('stack')
    menu.replaceChildren(menuRow(...buttons.slice(0, cut)), menuRow(...buttons.slice(cut)))
}

export const settleMenu = () => {
    if (menu.hidden || inNote(menuFor.doc)) return
    const range = menuRange()
    if (range && onScreen(range.startContainer.ownerDocument, range)) placeMenu()
    else hideMenu()
}

const clearSelection = doc => {
    doc.getSelection()?.removeAllRanges()
    hideMenu()
    selectionCleared = performance.now()
}

export const hideMenu = () => {
    const shown = !menu.hidden
    if (shown) {
        changed('shown')
        post('menuAt', {})
    }
    menu.hidden = true
    menu.classList.remove('stack')
    menuFor = null
    return shown
}

export const showAnnotationMenu = (a, { range } = {}) => {
    const l = options.labels
    const update = change => {
        Object.assign(a, change, { updated: Date.now() })
        addAnnotation(a)
        post('annotation', { op: 'update', annotation: a })
        options.highlightColor = a.color
        options.highlightUnderline = a.underline
        post('highlightStyle', { color: a.color, underline: a.underline })
        showAnnotationMenu(a)
    }
    const editNote = () => { hideMenu(); post('note', { annotation: a }) }
    menuFor = { annotation: a, range }
    menu.replaceChildren(
        ...(a.note ? [button(a.note, editNote, 'preview')] : []),
        menuRow(
            ...Object.keys(colors).map(name => {
                const b = button('', () => update({ color: name, underline: false }),
                    `swatch${a.color === name && !a.underline ? ' on' : ''}`)
                b.style.setProperty('--c', colors[name])
                b.setAttribute('aria-label', l.colors?.[name] ?? name)
                b.setAttribute('aria-pressed', String(a.color === name && !a.underline))
                return b
            }),
            (() => {
                const b = button('U', () => update({ underline: !a.underline }), `underline${a.underline ? ' on' : ''}`)
                b.setAttribute('aria-label', l.underline)
                b.setAttribute('aria-pressed', String(!!a.underline))
                return b
            })(),
        ),
        menuRow(
            button(l.note, editNote),
            button(l.copy, () => {
                hideMenu()
                let r = range
                try { r ??= annotationRange(a) } catch {}
                post('copy', { text: r ? copyText(r) : a.text })
            }),
            button(l.delete, () => {
                hideMenu()
                removeAnnotation(a.id)
                post('annotation', { op: 'delete', annotation: { ...a, deleted: true, updated: Date.now() } })
            }),
        ),
    )
    menu.classList.add('stack')
    placeMenu()
}

export const bindSelection = (doc, index) => {
    doc.addEventListener('selectionchange', () => onSelection(doc, index))
    doc.addEventListener('touchstart', () => { touchDownAt = performance.now() }, { passive: true })
    doc.addEventListener('touchend', () => { touchUpAt = performance.now() }, { passive: true })
    doc.addEventListener('contextmenu', e => e.preventDefault())
}

export const clearedSelection = () => { selectionCleared = performance.now() }

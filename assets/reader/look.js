import { Translations } from './translate.js'
import { post } from './app.js'
import { outerRect } from './dom.js'
import { glossSet } from './gloss.js'
import { applyGuide } from './guide.js'
import { dropSelection } from './menu.js'
import { appCurl, options, useOptions, view } from './state.js'
import { bookStyles, wroteDown } from './styles.js'
import { autoScroll, changed, movedAt, stopPeeking, touching } from './turns.js'
import { setsVertical } from './vertical.js'
import { showVoice, ttsUnit } from './voice.js'

const scrollFade = 14

// The paginator relays out on every set, even to the same value
const setAttribute = (el, name, value) => {
    if (value == null) {
        if (el.hasAttribute(name)) el.removeAttribute(name)
    } else if (el.getAttribute(name) !== value) el.setAttribute(name, value)
}

export const applyLayout = () => {
    const r = view?.renderer
    if (!r) return
    const o = options
    const { top, bottom, left, right } = o.insets
    setAttribute(r, 'flow', o.view === 'scrolled' ? 'scrolled' : 'paginated')
    setAttribute(r, 'gap', `${Math.max(0, o.margin) * 2}%`)
    setAttribute(r, 'margin-top', `${top}px`)
    setAttribute(r, 'margin-bottom', `${bottom}px`)
    setAttribute(r, 'margin-left', `${left}px`)
    setAttribute(r, 'margin-right', `${right}px`)
    setAttribute(r, 'max-inline-size',
        o.maxWidth > 0 && !setsVertical() && !(wroteDown && !o.horizontal) ? `${o.maxWidth}px` : '9999px')
    setAttribute(r, 'max-column-count', o.view === 'scrolled' || o.spread === 'off' ? '1' : '2')
    setAttribute(r, 'spread', view.isFixedLayout && o.spread === 'off' ? 'none' : null)
    setAttribute(r, 'no-continuous-scroll', o.view === 'scrolled' && !o.continuous ? '' : null)
    setAttribute(r, 'scroll-fade', o.view === 'scrolled' ? `${scrollFade}px` : null)
    const own = appCurl()
    const layered = !own && !o.reducedMotion && (o.pageTurn === 'slide' || o.pageTurn === 'curl')
    setAttribute(r, 'animated', layered ? '' : null)
    setAttribute(r, 'turn-style', layered ? o.pageTurn : null)
    setAttribute(r, 'no-swipe', own ? '' : null)
    setAttribute(r, 'data-native-paper-commit', own ? '' : null)
}

// setStyles reflows every loaded section, so skip an unchanged style
let appliedStyles = null

export const applyStyles = () => {
    const r = view?.renderer
    if (typeof r?.setStyles !== 'function') return
    const styles = bookStyles()
    const key = styles.join('\n')
    if (key === appliedStyles) return
    appliedStyles = key
    r.setStyles(styles)
}

const applyTheme = () => {
    const t = options.theme
    const root = document.documentElement
    root.classList.toggle('dark', !!t.dark)
    root.style.setProperty('--bg', t.bg)
    root.style.setProperty('--fg', t.fg)
    root.style.setProperty('--accent', t.link)
}

export const setOptions = (next = {}) => {
    const { link, dark } = options.theme
    if (next.locked && !options.locked) dropSelection()
    useOptions({
        ...options, ...next,
        theme: { ...options.theme, ...next.theme },
        insets: { ...options.insets, ...next.insets },
        labels: { ...options.labels, ...next.labels },
    })
    stopPeeking()
    applyTheme()
    applyLayout()
    applyGuide()
    applyStyles()
    glossSet()
    if (link !== options.theme.link && view?.renderer) view.redrawSearch()
    if (ttsUnit && (link !== options.theme.link || dark !== options.theme.dark)) showVoice(true)
    if (view?.book) translate()
}

export const translate = () => translations.set(view.isFixedLayout ? null : options.translate)

const reflowKeeping = change => {
    const r = view.renderer
    const range = view.lastLocation?.range
    const line = () => {
        const rect = [...range?.getClientRects() ?? []].find(x => x.width && x.height)
        return rect && outerRect(range.startContainer.ownerDocument, rect)
    }
    const shown = rect => rect && rect.right > 0 && rect.left < innerWidth
        && rect.bottom > 0 && rect.top < innerHeight
    const before = line()
    change()
    r.render()
    const after = before && line()
    if (after && r.scrolled) {
        r.containerPosition += r.scrollProp === 'scrollLeft'
            ? after.left - before.left : after.top - before.top
        autoScroll.rebase()
    } else if (after && shown(before) && !shown(after)) {
        void r.scrollToAnchor(range)
    }
    changed('page')
}

export const translations = new Translations({
    contents: () => view?.renderer?.getContents() ?? [],
    visible: () => view?.lastLocation?.range ?? null,
    scrolled: () => !!view?.renderer?.scrolled,
    busy: () => touching() || performance.now() - movedAt < 400
        && !(autoScroll.on && view.renderer.scrolled),
    ask: request => post('translate', request),
    reflow: reflowKeeping,
})

export const resetStyles = () => { appliedStyles = null }

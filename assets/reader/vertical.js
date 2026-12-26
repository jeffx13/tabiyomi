import { options, view } from './state.js'

export const mayBeVertical = (language, title) => /^(zh|ja)\b/i.test(language)
    || !/^ko\b/i.test(language) && /[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}]/u.test(title)

export const takesVertical = () => mayBeVertical(view?.language?.canonical ?? '',
    JSON.stringify(view?.book?.metadata?.title ?? ''))

export const setsVertical = () => options.vertical && !options.horizontal
    && !view?.isFixedLayout && takesVertical()

export const writingModeOf = doc => doc?.body
    ? doc.defaultView?.getComputedStyle(doc.body).writingMode ?? '' : ''

export const isVertical = doc => writingModeOf(doc).startsWith('vertical')

export const linesOf = doc => isVertical(doc)
    ? { writingMode: writingModeOf(doc), vertical: true } : {}

const UPRIGHT = /^(\d{1,2}|[!?]{2})$/
const RUNS = /[A-Za-z0-9.,:%]+|[!?]+/g

export const upright = doc => {
    if (!doc?.body || !isVertical(doc)) return
    const texts = doc.createTreeWalker(doc.body, NodeFilter.SHOW_TEXT)
    const found = []
    for (let node; (node = texts.nextNode());) {
        const parent = node.parentElement
        if (!/\d|[!?]/.test(node.data)
            || parent.closest('mg-tcy, rt, rp, pre, code, script, style')) continue
        const runs = [...node.data.matchAll(RUNS)].filter(m => UPRIGHT.test(m[0]))
        const own = doc.defaultView.getComputedStyle(parent)
        if (runs.length && (own.textCombineUpright || own.webkitTextCombine || 'none') === 'none')
            found.push([node, runs])
    }
    for (const [node, runs] of found) for (const run of runs.reverse()) {
        const rest = node.splitText(run.index)
        rest.splitText(run[0].length)
        const box = doc.createElementNS('http://www.w3.org/1999/xhtml', 'mg-tcy')
        box.setAttribute('cfi-skip', '')
        rest.replaceWith(box)
        box.append(rest)
    }
}

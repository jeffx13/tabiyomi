import { guide } from './dom.js'
import { options, view } from './state.js'
import { changed } from './turns.js'
import { isVertical } from './vertical.js'

export const applyGuide = (doc = view?.renderer?.getContents()[0]?.doc) => {
    guide.hidden = !options.lineGuide
    const px = 16 * options.fontSize / 100 * (options.lineHeight || 1.55)
    guide.style.setProperty('--h', `${Math.round(px * 2.1)}px`)
    guide.classList.toggle('vertical', isVertical(doc))
}

{
    const band = guide.querySelector('.band')
    const grip = guide.querySelector('.grip')
    let start = null
    const down = () => guide.classList.contains('vertical')
    const moveTo = at => {
        const { left, right, top, bottom } = options.insets
        const min = down() ? left : top
        const max = down() ? innerWidth - right - band.offsetWidth
            : innerHeight - bottom - band.offsetHeight
        guide.style.setProperty(down() ? '--x' : '--y', `${Math.min(Math.max(min, at), Math.max(min, max))}px`)
    }
    const edge = () => band.getBoundingClientRect()[down() ? 'left' : 'top']
    const along = e => down() ? e.clientX : e.clientY
    grip.addEventListener('pointerdown', e => {
        start = { at: along(e), edge: edge() }
        grip.setPointerCapture(e.pointerId)
    })
    grip.addEventListener('pointermove', e => {
        if (start) moveTo(start.edge + along(e) - start.at)
    })
    const drop = () => {
        start = null
        changed('page')
    }
    grip.addEventListener('pointerup', drop)
    grip.addEventListener('pointercancel', drop)
    addEventListener('resize', () => {
        if (!guide.hidden) moveTo(edge())
    })
}

const SMALL = 100
const REPEATS = 3
const THUMB = 360
const DRAWN = 2000

const sourceIn = el => el.getAttribute('recindex') || el.getAttribute('src')
    || el.getAttribute('href') || el.getAttributeNS('http://www.w3.org/1999/xlink', 'href')

const fetched = async url => {
    const response = await fetch(url)
    return response.ok ? response.blob() : null
}

const load = async (book, { src, recindex }) => {
    if (recindex) return fetched(await book.loadRecindex(src))
    if (src.startsWith('kindle:')) return fetched(await book.loadResource(src))
    if (book.loadBlob && !/^\w+:/.test(src)) {
        const blob = await book.loadBlob(src)
        // Unzipped blobs have no type, and SVG needs one
        return blob && /\.svg$/i.test(src) ? new Blob([blob], { type: 'image/svg+xml' }) : blob
    }
    return fetched(src)
}

const withImage = async (blob, use) => {
    const url = URL.createObjectURL(blob)
    try {
        const image = new Image()
        image.src = url
        await image.decode()
        return await use(image)
    } finally {
        URL.revokeObjectURL(url)
    }
}

const draw = (image, scale) => {
    const canvas = Object.assign(document.createElement('canvas'), {
        width: Math.round(image.naturalWidth * scale),
        height: Math.round(image.naturalHeight * scale),
    })
    const g = canvas.getContext('2d')
    g.fillStyle = '#fff'
    g.fillRect(0, 0, canvas.width, canvas.height)
    g.drawImage(image, 0, 0, canvas.width, canvas.height)
    return canvas
}

const scaleTo = (image, side) => side / Math.max(image.naturalWidth, image.naturalHeight)

export const viewable = blob => blob?.type !== 'image/svg+xml' ? blob
    : withImage(blob, image => new Promise(resolve =>
        draw(image, scaleTo(image, DRAWN)).toBlob(resolve)))

const whole = async (book, use) => viewable(await load(book, use))

export const findPictures = async ({ book, covers, cfiOf, found, progress, stopped }) => {
    const uses = new Map()
    for (const [index, section] of book.sections.entries()) {
        if (stopped()) return
        if (section.createDocument && covers(index)) try {
            const doc = await section.createDocument()
            for (const el of doc.querySelectorAll('img, image')) {
                const written = sourceIn(el)
                if (!written) continue
                const recindex = el.hasAttribute('recindex')
                const src = recindex ? written : section.resolveHref?.(written) ?? written
                const key = `${recindex} ${src}`
                const known = uses.get(key)
                if (known) {
                    known.count++
                    continue
                }
                const range = doc.createRange()
                range.setStartBefore(el.ownerSVGElement ?? el)
                range.collapse(true)
                uses.set(key, { src, recindex, cfi: cfiOf(index, range), count: 1 })
            }
        } catch (e) {
            console.warn(e)
        }
        progress((index + 1) / book.sections.length / 2)
    }
    const often = [...uses.values()].filter(use => use.count <= REPEATS)
    for (const [n, use] of often.entries()) {
        if (stopped()) return
        try {
            const blob = await load(book, use)
            const thumb = blob && await withImage(blob, image =>
                Math.min(image.naturalWidth, image.naturalHeight) < SMALL ? null
                    : draw(image, Math.min(1, scaleTo(image, THUMB)))
                        .toDataURL('image/jpeg', 0.8).split(',')[1])
            if (thumb && !stopped()) found({ cfi: use.cfi, thumb }, () => whole(book, use))
        } catch (e) {
            console.warn(e)
        }
        progress(0.5 + (n + 1) / often.length / 2)
    }
}

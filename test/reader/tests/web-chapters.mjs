import { test } from './registry.mjs'

const slowHelpers = () => {
    t.slowBook = async (titles, answers, more) => {
        const body = n => `<!DOCTYPE html><html><body><p>Chapter ${n}. Some text.</p></body></html>`
        globalThis.__answer = m => m.type === 'section' ? answers(m.index, body) ?? body(m.index) : null
        const at = t.at()
        await reader.open({ sections: titles.map(title => ({ title })), title: 'Web', language: 'en', ...more })
        await t.until(() => t.since(at, 'relocate')[0], 'the first page')
        return at
    }
    t.mark = () => {
        const el = document.getElementById('loading')
        return el.hidden ? null : el.textContent
    }
}

const refusingHelpers = () => {
    t.refusing = async (titles, refused, { long = 30, locked = [], ...more } = {}) => {
        const text = i => `<!DOCTYPE html><html><body>${Array.from({ length: long },
            (_, n) => `<p>Chapter ${i}, paragraph ${n}. ${'Some more text. '.repeat(8)}</p>`).join('')}</body></html>`
        t.refused = new Set(refused)
        globalThis.__answer = m => m.type !== 'section' ? null : t.refused.has(m.index) ? null : text(m.index)
        const at = t.at()
        await reader.open({ sections: titles.map((title, i) => ({ title, locked: locked.includes(i) })), title: 'Web', language: 'en', ...more })
        t.told = type => t.since(at, type)
        t.here = () => t.told('relocate').at(-1)
        t.asked = i => t.told('section').filter(m => m.index === i).length
        t.shown = i => !!t.doc(i)
        t.box = () => t.view().renderer.shadowRoot.getElementById('container')
        await t.sleep(400)
    }
    t.swipe = async (doc, from, to) => {
        const send = (type, [x, y], down) => {
            const touch = new Touch({ identifier: 1, target: doc.body, clientX: x, clientY: y, screenX: x, screenY: y })
            doc.dispatchEvent(new TouchEvent(type, { bubbles: true, cancelable: true,
                touches: down ? [touch] : [], changedTouches: [touch] }))
        }
        send('touchstart', from, true)
        await t.sleep(30)
        send('touchmove', to, true)
        await t.sleep(30)
        send('touchend', to, false)
    }
    t.toEnd = async () => {
        for (let i = 0; i < 60; i++) {
            const { page, pages } = t.view().renderer
            if (page >= pages - 1) break
            await reader.next()
        }
        await t.sleep(200)
    }
}

for (const [name, options] of Object.entries({
    paged: { view: 'paged', pageTurn: 'none' }, sliding: { view: 'paged', pageTurn: 'slide' } })) {
    test(`a chapter the source refuses is no page of the book: ${name}`, async (page, assert) => {
        await page.evaluate(refusingHelpers)
        const r = await page.evaluate(async options => {
            await t.refusing(['One', 'Two', 'Three'], [1, 2], { options })
            await t.toEnd()
            const end = t.here(), ahead = t.told('refused').length, pages = t.asked(1)
            await reader.next()
            await t.sleep(300)
            const out = { end: [end.index, end.sectionEnd, end.atEnd], ahead, pages,
                refused: t.told('refused').map(m => m.index), over: t.told('end').length,
                here: t.here().index, opacity: t.box().style.opacity, two: t.shown(1), three: t.asked(2),
                same: t.here().sectionFraction === end.sectionFraction }
            t.refused.clear()
            await reader.next()
            await t.until(() => t.here().index === 1, 'chapter two')
            return { ...out, then: [t.here().sectionFraction, t.told('refused').length] }
        }, options)
        assert.deepEqual(r, { end: [0, true, false], ahead: 0, pages: 1, refused: [1], over: 0,
            here: 0, opacity: '1', two: false, three: 0, same: true, then: [0, 1] })
    })
}

test('turning back to a refused chapter stays too, and asking again goes to its end', async (page, assert) => {
    await page.evaluate(refusingHelpers)
    const r = await page.evaluate(async () => {
        await t.refusing(['One', 'Two', 'Three'], [0], { position: { section: '1', fraction: 0 } })
        await reader.prev()
        await t.sleep(300)
        const stayed = [t.here().index, t.here().atStart, t.told('refused').map(m => m.index)]
        t.refused.clear()
        await reader.askAgain(0)
        await t.until(() => t.here().index === 0, 'chapter one')
        return { stayed, back: t.here().sectionFraction > 0.5 }
    })
    assert.deepEqual(r, { stayed: [1, false, [0]], back: true })
})

test('the book ends before a locked chapter, which only a jump asks for', async (page, assert) => {
    await page.evaluate(refusingHelpers)
    const r = await page.evaluate(async () => {
        await t.refusing(['One', 'Two', 'Three'], [1], { locked: [1], options: { view: 'paged', pageTurn: 'none' } })
        await t.toEnd()
        const end = t.here()
        await reader.next()
        await t.sleep(300)
        const turned = [end.atEnd, t.here().index, t.told('end').length, t.told('refused').length, t.asked(1)]
        await reader.goTo('1')
        await t.sleep(200)
        const jumped = [t.here().index, t.told('refused').map(m => m.index), t.asked(1)]
        const at = t.at()
        await reader.search('story', true)
        const unread = t.since(at, 'searchDone')[0].failed
        t.refused.clear()
        await reader.goTo('1')
        await t.until(() => t.here().index === 1, 'chapter two')
        await t.toEnd()
        await reader.next()
        await t.until(() => t.here().index === 2, 'chapter three')
        await reader.prev()
        await t.until(() => t.here().index === 1, 'chapter two again')
        return { turned, jumped, unread }
    })
    assert.deepEqual(r, { turned: [true, 0, 1, 0, 0], jumped: [0, [1], 1], unread: [1] })
})

test('a jump to a refused chapter leaves the page and its way back as they are', async (page, assert) => {
    await page.evaluate(refusingHelpers)
    const r = await page.evaluate(async () => {
        await t.refusing(['One', 'Two', 'Three', 'Four'], [3])
        await reader.next()
        await t.sleep(200)
        const before = t.here()
        await reader.goTo('3')
        await reader.goToFraction(0.99)
        await t.sleep(200)
        const after = t.here()
        t.refused.clear()
        await reader.askAgain(3)
        await t.until(() => t.here().index === 3, 'chapter four')
        return { same: before.cfi === after.cfi, refused: t.told('refused').map(m => m.index), asked: t.asked(3) }
    })
    assert.deepEqual(r, { same: true, refused: [3, 3], asked: 3 })
})

test('a highlight in a refused chapter opens no menu over the page', async (page, assert) => {
    await page.evaluate(refusingHelpers)
    const r = await page.evaluate(async () => {
        await t.refusing(['One', 'Two', 'Three', 'Four'], [3])
        const note = { id: 'h', kind: 'highlight', cfi: 'epubcfi(/4/2,/1:0,/1:7)', index: 3,
            text: 'Chapter', note: '', color: 'yellow' }
        reader.addAnnotation(note)
        await reader.goToStored(note.cfi, note.index, note.id)
        await t.sleep(200)
        return { menu: !t.menu().hidden, here: t.here().index }
    })
    assert.deepEqual(r, { menu: false, here: 0 })
})

test('a refusal that comes after another jump is not told', async (page, assert) => {
    await page.evaluate(refusingHelpers)
    const r = await page.evaluate(async () => {
        await t.refusing(['One', 'Two', 'Three', 'Four'], [])
        const answer = globalThis.__answer
        let refuse
        globalThis.__answer = m => m.type === 'section' && m.index === 3
            ? new Promise(resolve => { refuse = () => resolve(null) }) : answer(m)
        const slow = reader.goTo('3')
        await t.until(() => refuse, 'the slow chapter')
        await reader.goTo('1')
        refuse()
        await slow
        await t.sleep(200)
        return { here: t.here().index, refused: t.told('refused').length }
    })
    assert.deepEqual(r, { here: 1, refused: 0 })
})

test('a book opened at a refused chapter fails to open, and says no more', async (page, assert) => {
    await page.evaluate(refusingHelpers)
    const r = await page.evaluate(async () => {
        const out = []
        for (const position of [{ section: '1', fraction: 0.4 },
            { section: '1', after: 'Some more text.', before: '', start: 0 }]) {
            await t.refusing(['One', 'Two'], [1], { position })
            out.push([t.told('failed').length, t.told('opened').length, t.told('relocate').length, t.asked(0)])
        }
        return out
    })
    assert.deepEqual(r, [[1, 0, 0, 0], [1, 0, 0, 0]])
})

for (const continuous of [true, false]) test(
    `scrolled${continuous ? '' : ' a chapter at a time'}, pulling on past the end asks for the refused chapter`,
    async (page, assert) => {
        await page.evaluate(refusingHelpers)
        const r = await page.evaluate(async continuous => {
            await t.refusing(['One', 'Two'], [1], { options: { view: 'scrolled', continuous } })
            const box = t.box()
            box.scrollTop = box.scrollHeight
            await t.sleep(500)
            const arrived = t.told('refused').length
            const wheel = () => t.doc(0).dispatchEvent(new WheelEvent('wheel', { deltaY: 120, bubbles: true }))
            await reader.next()
            await t.sleep(300)
            const asked = t.told('refused').length
            await t.sleep(300)
            wheel()
            wheel()
            await t.sleep(300)
            const wheeled = t.told('refused').length
            await t.swipe(t.doc(0), [200, 400], [200, 250])
            await t.sleep(400)
            const pulled = t.told('refused').length
            await t.swipe(t.doc(0), [200, 250], [200, 400])
            await t.sleep(400)
            return { arrived, asked, wheeled, pulled, down: t.told('refused').length,
                over: t.told('end').length, here: t.here().index }
        }, continuous)
        assert.deepEqual(r, { arrived: 0, asked: 1, wheeled: 2, pulled: 3, down: 3, over: 0, here: 0 })
    })

test('what was refused is asked for again after coming back, and only then', async (page, assert) => {
    await page.evaluate(refusingHelpers)
    const r = await page.evaluate(async () => {
        await t.refusing(['One', 'Two'], [1], { long: 60, options: { view: 'paged', pageTurn: 'none' } })
        await t.toEnd()
        const once = t.asked(1)
        t.refused.clear()
        await reader.prev()
        const still = t.asked(1)
        await reader.retry()
        await reader.prev()
        await t.until(() => t.shown(1), 'chapter two beside the page')
        return { once, still, refused: t.told('refused').length }
    })
    assert.deepEqual(r, { once: 1, still: 1, refused: 0 })
})

test('a web chapter that never comes gives up, and the page stays', async (page, assert) => {
    await page.evaluate(refusingHelpers)
    const r = await page.evaluate(async () => {
        const realTimeout = globalThis.setTimeout
        globalThis.setTimeout = (fn, ms, ...a) => realTimeout(fn, ms === 45000 ? 700 : ms, ...a)
        await t.refusing(['One', 'Two'], [], { long: 1 })
        const answer = globalThis.__answer
        const at = t.at()
        globalThis.__answer = m => m.index === 1 ? new Promise(() => {}) : answer(m)
        await reader.open({ sections: [{ title: 'One' }, { title: 'Two' }], title: 'Web', language: 'en' })
        const turn = reader.next()
        const mark = () => !document.getElementById('loading').hidden
        await t.until(mark, 'the mark', 1500)
        await turn
        globalThis.setTimeout = realTimeout
        return { marked: mark(), refused: t.since(at, 'refused').length, here: t.since(at, 'relocate').at(-1).index }
    })
    assert.deepEqual(r, { marked: false, refused: 1, here: 0 })
})

test('reading on by itself stops at a refused chapter, and says so', async (page, assert) => {
    await page.evaluate(refusingHelpers)
    const r = await page.evaluate(async () => {
        await t.refusing(['One', 'Two'], [1], { long: 1, options: { view: 'paged', pageTurn: 'none' } })
        reader.autoScroll({ on: true, wpm: 6000, hold: false })
        await t.until(() => t.told('refused').length, 'the refusal', 6000)
        return { stopped: t.told('autoScroll').map(m => m.on), over: t.told('end').length }
    })
    assert.deepEqual(r, { stopped: [false], over: 0 })
})

test('a web chapter fetched for a search is not kept, and no timer is left', async (page, assert) => {
    const r = await page.evaluate(async () => {
        const realSet = globalThis.setTimeout, realClear = globalThis.clearTimeout
        const pending = new Set()
        globalThis.setTimeout = (fn, ms, ...a) => {
            const id = realSet(fn, ms, ...a)
            if (ms === 45000) pending.add(id)
            return id
        }
        globalThis.clearTimeout = id => { pending.delete(id); realClear(id) }
        globalThis.__answer = m => m.type === 'section'
            ? `<!DOCTYPE html><html><body><p>Chapter ${m.index}.</p></body></html>` : null
        await reader.open({
            sections: [{ title: 'A' }, { title: 'B' }, { title: 'C' }, { title: 'D' }, { title: 'E' }],
            title: 'Web', language: 'en',
        })
        await t.until(() => t.doc(0), 'chapter one')
        const book = t.view().book
        const at = t.at()
        await book.sections[4].createDocument()
        await book.sections[4].createDocument()
        const fetched = t.since(at, 'section').filter(m => m.index === 4).length
        await t.sleep(50)
        globalThis.setTimeout = realSet
        globalThis.clearTimeout = realClear
        return { fetched, timers: pending.size }
    })
    assert.equal(r.fetched, 2)
    assert.equal(r.timers, 0)
})

test('a web novel opens at the chapter stored for it', async (page, assert) => {
    const r = await page.evaluate(async () => {
        globalThis.__answer = m => m.type === 'section'
            ? `<!DOCTYPE html><html><body><p>Chapter ${m.index}.</p></body></html>` : null
        const at = t.at()
        await reader.open({
            sections: [{ title: 'One' }, { title: 'Two' }, { title: 'Three' }],
            title: 'Web', language: 'en', position: { section: '2', fraction: 0 },
        })
        const here = await t.until(() => t.since(at, 'relocate').at(-1), 'the page')
        return here.index
    })
    assert.equal(r, 2)
})

test("a chapter that came as the site's notice is filled anew once signed in", async (page, assert) => {
    await page.evaluate(slowHelpers)
    const r = await page.evaluate(async () => {
        const notice = '<!DOCTYPE html><html><body><p>Sign in to read on.</p></body></html>'
        let signedIn = false
        await t.slowBook(['One', 'Two'], i => i === 0 && !signedIn ? notice : null)
        const before = t.doc(0).body.textContent
        signedIn = true
        await reader.retry()
        const plain = t.doc(0).body.textContent
        await reader.retry(0)
        return { before, plain, after: t.doc(0).body.textContent }
    })
    assert.match(r.before, /Sign in/)
    assert.match(r.plain, /Sign in/)
    assert.match(r.after, /Chapter 0/)
})

test('the last screen of a web chapter says so', async (page, assert) => {
    const r = await page.evaluate(async () => {
        const text = i => `<!DOCTYPE html><html><body>${Array.from({ length: 16 },
            (_, n) => `<p>Chapter ${i}, paragraph ${n}. ${'Some more text. '.repeat(12)}</p>`).join('')}</body></html>`
        globalThis.__answer = m => m.type === 'section' ? text(m.index) : null
        const out = {}
        for (const [name, options] of Object.entries({
            paged: { view: 'paged' }, scrolled: { view: 'scrolled' }, stopping: { view: 'scrolled', continuous: false } })) {
            const at = t.at()
            await reader.open({
                sections: ['One', 'Two', 'Three'].map(title => ({ title })), title: 'Web', language: 'en',
                position: { section: '1', fraction: 0 }, options,
            })
            const all = () => t.since(at, 'relocate').filter(m => m.index === 1)
            await t.until(() => all().length, 'the chapter')
            for (let i = 0; i < 40 && t.since(at, 'relocate').at(-1).index === 1; i++) {
                const seen = t.since(at, 'relocate').length
                if (options.view === 'scrolled') {
                    const c = t.view().renderer.shadowRoot.getElementById('container')
                    const top = c.scrollTop
                    c.scrollTop += 420
                    if (c.scrollTop === top) break
                } else await reader.next()
                await t.until(() => t.since(at, 'relocate').length > seen, 'the next screen')
            }
            out[name] = all().map(m => !!m.sectionEnd)
        }
        return out
    })
    for (const [name, ends] of Object.entries(r)) {
        assert.ok(ends.length > 2, `${name}: ${ends}`)
        assert.ok(ends.at(-1), `${name}: the end was not told: ${ends}`)
        assert.equal(ends.indexOf(true), ends.lastIndexOf(false) + 1, `${name}: told too early: ${ends}`)
    }
})

test('a scrolled chapter shorter than half the screen is the one gone to, and the last one at the end', async (page, assert) => {
    const r = await page.evaluate(async () => {
        const text = i => `<!DOCTYPE html><html><body>${Array.from({ length: i % 2 ? 1 : 30 },
            (_, n) => `<p>Chapter ${i}, paragraph ${n}.</p>`).join('')}</body></html>`
        globalThis.__answer = m => m.type === 'section' ? text(m.index) : null
        const at = t.at()
        await reader.open({
            sections: ['0', '1', '2', '3'].map(title => ({ title })), title: 'Web', language: 'en',
            position: { section: '1', fraction: 0 }, options: { view: 'scrolled' },
        })
        const here = () => t.since(at, 'relocate').at(-1)
        await t.until(here, 'the place')
        await t.until(() => t.doc(3), 'the chapters below')
        await t.sleep(400)
        const opened = { ...here(), top: t.doc(1).defaultView.frameElement.getBoundingClientRect().top }
        const c = t.view().renderer.shadowRoot.getElementById('container')
        c.scrollTop += 100
        const on = await t.until(() => here().reason === 'scroll' && here(), 'the scroll')
        c.scrollTop = c.scrollHeight
        const end = await t.until(() => here() !== on && here(), 'the end')
        return { top: opened.top,
            at: [opened, on, end].map(m => [m.index, m.sectionFraction, !!m.sectionEnd, m.atEnd]) }
    })
    assert.ok(Math.abs(r.top) < 60, `opened ${r.top} px down the screen`)
    assert.deepEqual(r.at[0], [1, 0, true, false])
    assert.deepEqual([r.at[1][0], r.at[1][3]], [2, false])
    assert.deepEqual(r.at[2], [3, 0, true, true])
})

for (const [name, fraction] of [['at its start', 0], ['where it was left', .5]]) {
    test(`a chapter opens ${name} before the one above it is there, and stays when that comes`, async (page, assert) => {
        const r = await page.evaluate(async fraction => {
            const text = i => `<!DOCTYPE html><html><body>${Array.from({ length: 60 },
                (_, n) => `<p>Chapter ${i}, paragraph ${n}.</p>`).join('')}</body></html>`
            const late = new Map()
            globalThis.__answer = m => m.type !== 'section' ? null : m.index === 1 ? text(1)
                : new Promise(done => late.set(m.index, () => done(text(m.index))))
            const at = t.at()
            const opens = reader.open({
                sections: ['0', '1', '2'].map(title => ({ title })), title: 'Web', language: 'en',
                position: { section: '1', fraction }, options: { view: 'scrolled' },
            })
            const early = await Promise.race([opens.then(() => true), t.sleep(1500)])
            const c = t.view().renderer.shadowRoot.getElementById('container')
            const top = () => Math.round(t.doc(1).defaultView.frameElement.getBoundingClientRect().top)
            const out = { early: !!early && !!t.since(at, 'opened').length, seen: c.style.opacity, top: top() }
            for (const i of [0, 2]) {
                await t.until(() => late.get(i), `chapter ${i} asked for`)
                late.get(i)()
                await t.until(() => t.doc(i), `chapter ${i}`)
                await t.sleep(500)
            }
            const here = t.since(at, 'relocate')
            return { ...out, after: top(), above: c.scrollTop > 0, index: here.at(-1).index,
                reasons: [...new Set(here.map(m => m.reason))] }
        }, fraction)
        assert.ok(r.early, 'the chapter waited for the one above it')
        assert.equal(r.seen, '1')
        assert.ok(Math.abs(r.after - r.top) < 2, `moved from ${r.top} to ${r.after}`)
        assert.ok(r.above, 'nothing came above it')
        assert.equal(r.index, 1)
        assert.ok(!r.reasons.includes('scroll'), 'told as read on by the reader')
    })
}

test('two columns show a short chapter without waiting for the one before it', async (page, assert) => {
    await page.resize(1100)
    const r = await page.evaluate(async () => {
        const text = i => `<!DOCTYPE html><html><body><p>Chapter ${i}, all of it.</p></body></html>`
        let give
        globalThis.__answer = m => m.type !== 'section' ? null : m.index ? text(m.index)
            : new Promise(done => { give = () => done(text(0)) })
        const at = t.at()
        const opens = reader.open({
            sections: ['0', '1', '2'].map(title => ({ title })), title: 'Web', language: 'en',
            position: { section: '1', fraction: 0 }, options: { view: 'paged' },
        })
        const early = await Promise.race([opens.then(() => true), t.sleep(1500)])
        await t.until(() => give, 'the one before it asked for')
        give()
        await t.until(() => t.doc(0), 'the one before it')
        await t.sleep(300)
        return { early: !!early, index: t.since(at, 'relocate').at(-1).index }
    })
    assert.deepEqual(r, { early: true, index: 1 })
})

test('scrolling on while the chapters ahead load is not undone', async (page, assert) => {
    const r = await page.evaluate(async () => {
        const text = i => `<!DOCTYPE html><html><body>${Array.from({ length: 40 },
            (_, n) => `<p>Chapter ${i}, paragraph ${n}.</p>`).join('')}</body></html>`
        const waiting = []
        let slow = false
        globalThis.__answer = m => m.type !== 'section' ? null : !slow ? text(m.index)
            : new Promise(done => waiting.push(() => done(text(m.index))))
        const at = t.at()
        await reader.open({
            sections: Array.from({ length: 8 }, (_, i) => ({ title: `${i}` })), title: 'Web', language: 'en',
            options: { view: 'scrolled' },
        })
        const here = () => t.since(at, 'relocate').at(-1)
        await t.until(() => t.doc(2), 'the chapters ahead')
        await t.sleep(500)
        slow = true
        await reader.goTo('2')
        await t.until(() => here().index === 2 && waiting.length, 'chapter 2')
        const c = t.view().renderer.shadowRoot.getElementById('container')
        const top = () => t.doc(2).defaultView.frameElement.getBoundingClientRect().top
        const start = top()
        c.scrollTop += 300
        await t.until(() => here().reason === 'scroll', 'the new place')
        slow = false
        while (waiting.length) {
            waiting.pop()()
            await t.sleep(200)
        }
        await t.sleep(400)
        return { moved: start - top(), index: here().index, at: here().sectionFraction }
    })
    assert.ok(Math.abs(r.moved - 300) < 2, `went back ${300 - r.moved} px`)
    assert.equal(r.index, 2)
    assert.ok(r.at > 0, 'the new place was not told')
})

test('a quick fetch of the next chapter shows no mark', async (page, assert) => {
    await page.evaluate(slowHelpers)
    const r = await page.evaluate(async () => {
        const at = await t.slowBook(['One', 'Two'], (i, body) => i === 1
            ? new Promise(r => setTimeout(() => r(body(1)), 100)) : null)
        const seen = []
        const watch = setInterval(() => seen.push(t.mark()), 30)
        await reader.next()
        await t.sleep(300)
        clearInterval(watch)
        return seen.filter(Boolean)
    })
    assert.deepEqual(r, [])
})

test('a chapter still being fetched shows its title after a moment, in the theme', async (page, assert) => {
    await page.evaluate(slowHelpers)
    const r = await page.evaluate(async () => {
        let open
        await t.slowBook(['One', 'Two'], (i, body) => i === 1 ? new Promise(r => { open = () => r(body(1)) }) : null)
        const out = {}
        await t.sleep(700)
        out.ahead = t.mark()
        globalThis.turn = reader.next()
        globalThis.openTwo = open
        await t.sleep(250)
        out.early = t.mark()
        await t.until(() => t.mark(), 'the mark', 1500)
        const el = document.getElementById('loading')
        await t.sleep(350)
        const style = getComputedStyle(el)
        return { ...out, shown: t.mark(), role: el.getAttribute('role'), taps: style.pointerEvents, bg: style.backgroundColor }
    })
    await page.shot('loading-light')
    await page.evaluate(() => reader.setOptions({ theme: { bg: '#000000', fg: '#e5e5e7', link: '#8ab4ff', dark: true } }))
    await page.shot('loading-dark')
    const after = await page.evaluate(async () => {
        const dark = getComputedStyle(document.getElementById('loading')).backgroundColor
        openTwo()
        await turn
        await t.sleep(50)
        return { dark, gone: t.mark() }
    })
    assert.deepEqual({ ahead: r.ahead, early: r.early }, { ahead: null, early: null })
    assert.equal(r.shown, 'Two')
    assert.equal(r.role, 'status')
    assert.equal(r.taps, 'none')
    assert.equal(r.bg, 'rgb(255, 255, 255)')
    assert.equal(after.dark, 'rgb(0, 0, 0)')
    assert.equal(after.gone, null)
})

test('the first chapter shows no mark of its own under the app\'s', async (page, assert) => {
    await page.evaluate(slowHelpers)
    const seen = await page.evaluate(async () => {
        const first = async covered => {
            const opening = t.slowBook(['One'],
                (i, body) => new Promise(r => setTimeout(() => r(body(0)), 900)), { covered })
            await t.sleep(700)
            const seen = t.mark()
            await opening
            return seen
        }
        return [await first(true), await first(false)]
    })
    assert.deepEqual(seen, [null, 'One'])
})

test('a turn at a chapter\'s end waits for the next chapter, not the ones after', async (page, assert) => {
    await page.evaluate(slowHelpers)
    const r = await page.evaluate(async () => {
        const open = []
        const at = await t.slowBook(['One', 'Two', 'Three', 'Four'], (i, body) => i
            ? new Promise(r => { open[i] = () => r(body(i)) }) : null)
        const turn = reader.next().then(() => 'turned')
        await t.until(() => open[1], 'the fetch')
        open[1]()
        const done = await Promise.race([turn, t.sleep(3000).then(() => 'still waiting')])
        await t.sleep(100)
        const here = t.since(at, 'relocate').at(-1).index
        open[2]?.()
        open[3]?.()
        await t.sleep(300)
        return { done, here, later: t.since(at, 'relocate').at(-1).index }
    })
    assert.deepEqual(r, { done: 'turned', here: 1, later: 1 })
})

test('while the next chapter loads, the page still turns back and jumps', async (page, assert) => {
    await page.evaluate(slowHelpers)
    const r = await page.evaluate(async () => {
        const long = `<!DOCTYPE html><html><body>${'<p>Words to fill several pages of the chapter.</p>'.repeat(200)}</body></html>`
        const run = async leave => {
            let open
            const at = await t.slowBook(['One', 'Two', 'Three'], (i, body) => i === 0 ? long
                : i === 1 ? new Promise(r => { open = () => r(body(1)) }) : null)
            await reader.goToFraction(0.33)
            await t.until(() => open, 'the fetch')
            for (let i = 0; i < 60 && t.view().renderer.page < t.view().renderer.pages - 1; i++) await reader.next()
            const last = t.since(at, 'relocate').at(-1)
            reader.next()
            await t.sleep(50)
            await leave()
            await t.sleep(400)
            const left = t.since(at, 'relocate').at(-1)
            open()
            await t.sleep(600)
            const after = t.since(at, 'relocate').at(-1)
            return { last: last.index, left: left.index, back: left.sectionFraction < last.sectionFraction,
                after: after.index, moved: after.sectionFraction !== left.sectionFraction }
        }
        return { back: await run(() => reader.prev()), jump: await run(() => reader.goTo('2')) }
    })
    assert.deepEqual(r.back, { last: 0, left: 0, back: true, after: 0, moved: false })
    assert.deepEqual([r.jump.last, r.jump.left, r.jump.after], [0, 2, 2])
})

test('under the app\'s curl, a turn to a chapter still loading lets go of the page', async (page, assert) => {
    await page.evaluate(slowHelpers)
    const r = await page.evaluate(async () => {
        let open
        const at = await t.slowBook(['One', 'Two', 'Three'], (i, body) => i === 1
            ? new Promise(r => { open = () => r(body(1)) }) : null)
        reader.setOptions({ pageTurn: 'curl', nativeCurl: true })
        const provisional = await reader.turnNow(true, true)
        const unmarked = t.mark()
        const turned = await Promise.race([reader.turnNow(true), t.sleep(2000).then(() => 'still held')])
        const mark = t.mark()
        open()
        await t.until(() => t.since(at, 'relocate').some(m => m.index === 1), 'chapter two', 2000)
        await t.sleep(50)
        return { provisional, unmarked, turned, mark, after: t.mark() }
    })
    assert.deepEqual(r, { provisional: 'later', unmarked: null, turned: false, mark: 'Two', after: null })
})

test('a jump to a chapter not yet fetched shows its title, until the chapter shows', async (page, assert) => {
    await page.evaluate(slowHelpers)
    const r = await page.evaluate(async () => {
        let open
        const at = await t.slowBook(['One', 'Two', 'Three'], (i, body) => i === 2
            ? new Promise(r => { open = () => r(body(2)) }) : null)
        const jump = reader.goTo('2')
        await t.until(() => t.mark(), 'the mark', 1500)
        const shown = t.mark()
        open()
        await jump
        await t.until(() => t.since(at, 'relocate').some(m => m.index === 2), 'chapter three')
        await t.sleep(50)
        return { shown, after: t.mark() }
    })
    assert.deepEqual(r, { shown: 'Three', after: null })
})

test("a web novel's counts are not made up", async (page, assert) => {
    const r = await page.evaluate(async () => {
        const chapter = `<!DOCTYPE html><html><body><p>${'word '.repeat(800)}</p></body></html>`
        globalThis.__answer = m => m.type === 'section' ? chapter : null
        const at = t.at()
        await reader.open({ sections: [{ title: 'One' }, { title: 'Two' }], title: 'Web', language: 'en' })
        await t.until(() => t.since(at, 'relocate')[0], 'the first page')
        return t.since(at, 'relocate')[0]
    })
    assert.equal(r.location, null)
    assert.equal(r.time.total, null)
    assert.ok(r.time.section > 1 && r.time.section <= 2.5, `${r.time.section} min`)
})

test("a web chapter's time left counts bytes, as an EPUB's does, once per chapter", async (page, assert) => {
    const r = await page.evaluate(async () => {
        const chapter = `<!DOCTYPE html><html><body>${`<p>${'汉字'.repeat(750)}</p>`.repeat(2)}</body></html>`
        globalThis.__answer = m => m.type === 'section' ? chapter : null
        let encoded = 0
        const encode = TextEncoder.prototype.encode
        TextEncoder.prototype.encode = function (...a) { encoded++; return encode.apply(this, a) }
        const at = t.at()
        await reader.open({ sections: [{ title: 'One' }], title: 'Web', language: 'zh' })
        await t.until(() => t.since(at, 'relocate')[0], 'the first page')
        for (let i = 0; i < 3; i++) {
            const n = t.since(at, 'relocate').length
            await reader.next()
            await t.until(() => t.since(at, 'relocate').length > n, 'the next page').catch(() => {})
        }
        await t.sleep(100)
        TextEncoder.prototype.encode = encode
        return { first: t.since(at, 'relocate')[0], count: t.since(at, 'relocate').length, encoded }
    })
    assert.ok(Math.abs(r.first.time.section - 9000 / 1600) < 1e-6, `${r.first.time.section} min`)
    assert.ok(r.count > 1, 'the chapter turned pages')
    assert.equal(r.encoded, 1)
})

'use strict'

// ---- The Mac ----

const store = {
  get(name) { try { return localStorage.getItem(name) } catch { return null } },
  set(name, value) { try { value === null ? localStorage.removeItem(name) : localStorage.setItem(name, value) } catch { /* Private browsing. */ } },
}
let key = store.get('key')

class Problem extends Error {
  constructor(message, status) { super(message); this.status = status }
}

// Whether the Mac answered the last time it was asked.
let isReached = true

async function api(path, body, seconds = body ? 25 : 10) {
  const stop = new AbortController()
  const timer = setTimeout(() => stop.abort(), seconds * 1000)
  try {
    const headers = {}
    if (key) headers.Authorization = 'Bearer ' + key
    if (body) headers['Content-Type'] = 'application/json'
    const answer = await fetch('api/' + path, { method: body ? 'POST' : 'GET', headers, body: body && JSON.stringify(body), signal: stop.signal, cache: 'no-store' })
    const data = await answer.json().catch(() => null)
    // Without an answer of its own, it was something on the way to the Mac that replied.
    if (!data || (!answer.ok && !data.error) || answer.status > 500) throw new Error()
    isReached = true
    if (!answer.ok) throw new Problem(data.error, answer.status)
    return data
  } catch (e) {
    if (e instanceof Problem) {
      if (e.status === 401 && key) { key = null; store.set('key', null); forget(); closeSheet(); show() }
      throw e
    }
    isReached = false
    throw new Problem('Your Mac can’t be reached. It has to be awake, with NA Viewer open.', 0)
  } finally { clearTimeout(timer) }
}

// ---- The copy kept on this phone, for when the Mac can't be reached ----

// { at, home, views: { id: list }, files: { path: list }, agenda: { day: agenda }, doing: { day: log } }
let kept = null
let isStale = true

const box = work => new Promise((resolve, reject) => {
  const opening = indexedDB.open('na', 1)
  opening.onupgradeneeded = () => opening.result.createObjectStore('kept')
  opening.onerror = () => reject(opening.error)
  opening.onsuccess = () => {
    const act = opening.result.transaction('kept', 'readwrite')
    const asked = work(act.objectStore('kept'))
    act.oncomplete = () => { opening.result.close(); resolve(asked.result) }
    act.onabort = () => { opening.result.close(); reject(act.error) }
  }
})
const keptReady = Promise.resolve().then(() => key ? box(s => s.get('all')) : null).then(all => { kept = all || null }).catch(() => {})

function forget() {
  kept = home = null
  isStale = true
  box(s => s.clear()).catch(() => {})
}

let isKeeping = false
async function keepCopy() {
  if (isKeeping || !(isStale || !kept || Date.now() - kept.at > 120000)) return
  isKeeping = true
  isStale = false
  try {
    const owner = key
    const all = { at: Date.now(), ...await api('everything', undefined, 30) }
    if (key !== owner) return
    kept = all
    await box(s => s.put(all, 'all'))
  } catch { isStale = true } finally { isKeeping = false }
}

// Two places to read from, asked the same way.
const mac = { home: () => api('home'), agenda: day => api('agenda?day=' + day), list: where => api('list?' + new URLSearchParams(where)) }

const orMissing = found => { if (!found) throw new Problem('This hasn’t been kept on this phone, and your Mac can’t be reached.', 0); return found }
const copy = {
  home: async () => orMissing(kept?.home),
  // Only yesterday and the week ahead are kept. The screen says so for other days.
  agenda: async day => kept?.agenda?.[day] || null,
  list: async where => {
    if (where.view) return orMissing(kept?.views[where.view])
    if (where.file && !where.project) return orMissing(kept?.files[where.file])
    const some = (lists, title, empty, test) => {
      const sections = lists.flatMap(l => l.sections).map(s => ({ title: s.title, items: s.items.filter(test) })).filter(s => s.items.length)
      return { title, empty, sections, count: sections.reduce((n, s) => n + s.items.length, 0) }
    }
    if (where.file) {
      const title = kept?.home.files.find(f => f.file === where.file)?.projects.find(p => p.path === where.project)?.title
      return some([orMissing(kept?.files[where.file])], title || where.project, 'Nothing is left to do here.', i => i.project === where.project || i.project.startsWith(where.project + ':'))
    }
    // Only plain words and tags: the Mac is what understands searches.
    const words = where.q.toLowerCase().split(/\s+/).filter(Boolean)
    return some(Object.values(orMissing(kept).files), 'Search', 'Nothing kept on this phone matches. Without your Mac, only words and @tags in open actions can be found.',
      i => words.every(w => (i.text + ' ' + i.note).toLowerCase().includes(w)))
  },
}

// ---- Additions waiting to be sent. Each has an id, so sending it twice adds it once. ----

const outbox = () => { try { return JSON.parse(store.get('outbox')) || [] } catch { return [] } }
// Returns whether it was really kept.
function setOutbox(entries) {
  const text = JSON.stringify(entries)
  store.set('outbox', entries.length ? text : null)
  drawNote()
  return entries.length === 0 || store.get('outbox') === text
}
const leaveOutbox = id => setOutbox(outbox().filter(e => e.id !== id))
const newID = () => Array.from(crypto.getRandomValues(new Uint8Array(16)), b => b.toString(16).padStart(2, '0')).join('')
const send = ({ problem, fileName, ...entry }) => api('add', entry, 12)

let isSending = false
async function sendOutbox() {
  if (isSending || !key) return
  isSending = true
  let sent = 0
  try {
    for (const entry of outbox().filter(e => !e.problem)) {
      try {
        await send(entry)
        leaveOutbox(entry.id)
        sent += 1
      } catch (e) {
        if (!e.status || e.status === 401) break
        // Trying again won't help, so it is left for the user to change.
        setOutbox(outbox().map(o => o.id === entry.id ? { ...o, problem: e.message } : o))
      }
    }
  } finally { isSending = false }
  if (sent) {
    isStale = true
    toast(sent === 1 ? 'Sent the action you added' : `Sent the ${sent} actions you added`)
    if (!$('sheet').open || isDocked()) reload()
  }
}

// ---- Building the page. Text is only ever set as text, never as HTML. ----

const $ = id => document.getElementById(id)

function el(tag, props = {}, ...children) {
  const node = document.createElement(tag)
  for (const [name, value] of Object.entries(props)) {
    if (value === undefined || value === null || value === false) continue
    if (name.startsWith('on')) node.addEventListener(name.slice(2), value)
    else if (name === 'class') node.className = value
    else if (name === 'value') node.value = value
    else node.setAttribute(name, value === true ? '' : value)
  }
  node.append(...children.flat(9).filter(c => c !== null && c !== undefined && c !== false))
  return node
}

// Puts these in place of what a node has, leaving out what doesn't apply.
const fill = (node, ...children) => node.replaceChildren(...children.flat(9).filter(c => c || c === 0))

const toastBox = $('toast')
let toastTimer
// With one action, or several.
function toast(text, action, isBad) {
  clearTimeout(toastTimer)
  const box = toastBox
  // A dialog covers everything outside it.
  ;($('sheet').open && !isDocked() ? $('sheet') : document.body).append(box)
  box.className = isBad ? 'bad' : ''
  const actions = [action].flat().filter(Boolean)
  fill(box, el('span', {}, text), actions.map(a => el('button', { onclick: () => { box.hidden = true; a.run() } }, a.title)))
  box.hidden = false
  toastTimer = setTimeout(() => { box.hidden = true }, actions.length > 1 ? 12000 : isBad ? 8000 : 6000)
}
const fail = e => toast(e.message, null, true)

// ---- Screens, named by the part of the address after # ----

let home = null
let place = {}

// On a tablet or computer it is laid out like the Mac app: lists on the left and, with room for it, details on the right. app.css has the same sizes.
const isWide = matchMedia('(min-width: 744px) and (min-height: 500px)')
const hasPanel = matchMedia('(min-width: 1000px) and (min-height: 500px)')
let turn = 0

const go = where => { location.hash = '#' + new URLSearchParams(where) }
function here() {
  const place = Object.fromEntries(new URLSearchParams(location.hash.slice(1)))
  // It opens on the agenda, which took the place of a forecast.
  if (place.at === 'forecast' || !(place.at || place.view || place.file)) place.at = 'agenda'
  return place
}

let drawn = ''

async function show(isQuiet) {
  const mine = ++turn
  await keptReady
  if (mine !== turn) return
  place = here()
  drawNote()
  if (!key) return showPairing()
  $('tabs').hidden = $('add').hidden = false
  $('back').hidden = !(place.view || place.file || place.at === 'waiting' || place.at === 'more') || isTab(place) || (isWide.matches && !place.project && place.from !== 'review')
  if (!isQuiet) { window.scrollTo(0, 0); drawn = '' }

  const draw = async source => {
    // What the screen is made from, to leave it alone when nothing in it changed.
    const seen = []
    const noting = Object.fromEntries(Object.entries(source).map(([name, ask]) => [name, async where => { const got = await ask(where); seen.push(got); return got }]))
    noting.isMac = source === mac
    // Asked once, for the lists on the left as well as for the screen.
    const askHome = noting.home
    let asked
    noting.home = () => asked ||= askHome()
    if (isWide.matches) home = await noting.home()
    if ((place.at || place.view) && !home) home = await noting.home()
    const screen = { search: searchScreen, agenda: agendaScreen, review: reviewScreen, waiting: waitingScreen, more: moreScreen }[place.at] || (place.view || place.file ? listScreen : homeScreen)
    const [title, content, shown] = await screen(noting, isQuiet)
    // Another screen may have been chosen while this one loaded.
    if (mine !== turn) return
    const now = JSON.stringify([location.hash, seen, shown, place.at === 'waiting' && outbox(), new Date().toDateString()])
    if (!content || now === drawn) return
    drawn = now
    $('title').textContent = title
    const top = window.scrollY
    fill($('main'), ...[content].flat())
    drawTabs()
    // Drawing it again must not lose the place.
    if (window.scrollY !== top) window.scrollTo(0, top)
  }

  // The copy at once, then what the Mac says.
  if (!isQuiet && kept) await draw(copy).catch(() => {})
  try {
    await draw(mac)
    // These screens don't ask the Mac themselves.
    if (place.at === 'waiting' || place.at === 'search') home = await mac.home()
    if (isReached && key) { sendOutbox(); keepCopy() }
  } catch (e) {
    if (mine !== turn || !key) return
    if (!drawn || e.status) {
      drawn = ''
      drawTabs()
      $('title').textContent = 'NA Viewer'
      fill($('main'), el('div', { class: 'empty' }, el('p', {}, e.message), el('button', { class: 'main', onclick: () => show() }, 'Try Again')))
    }
  }
  drawNote()
}

// Says when what is on screen may be old, and what hasn't been sent.
function drawNote() {
  const waiting = outbox(), bad = waiting.filter(e => e.problem).length, good = waiting.length - bad
  const parts = []
  if (!isReached && key) {
    const at = kept && new Date(kept.at), isToday = at?.toDateString() === new Date().toDateString()
    parts.push(at ? `Offline. Lists as of ${at.toLocaleString([], isToday ? { timeStyle: 'short' } : { weekday: 'short', month: 'short', day: 'numeric', hour: 'numeric', minute: '2-digit' })}.` : 'Offline.')
  }
  if (good) parts.push(good === 1 ? '1 action waiting to be sent.' : `${good} actions waiting to be sent.`)
  if (bad) parts.push(bad === 1 ? '1 action couldn’t be added.' : `${bad} actions couldn’t be added.`)
  $('note').textContent = parts.join(' ')
  $('note').hidden = !parts.length
}
const reload = () => show(true)

const todayView = () => home?.views.find(v => v.id === 'today' || v.title === 'Today')
const isTab = p => Boolean(p.view && !p.file && p.view === todayView()?.id)

// The lists on the left of a wide screen, in the order of the Mac's left panel.
function drawSidebar() {
  const side = (title, where, isHere, count, color) => el('button', { 'aria-current': isHere && 'page', onclick: () => go(where) }, el('i', { class: 'dot ' + color }), el('span', {}, title), el('span', { class: 'count' }, count ? String(count) : ''))
  const isInReview = place.at === 'review' || place.from === 'review'
  const views = home?.views.filter(v => v.isShown) || [], isInMore = place.at === 'more' || (place.view && !views.some(v => v.id === place.view))
  fill($('tabs'),
    side('Agenda', { at: 'agenda' }, place.at === 'agenda', 0, 'teal'),
    views.map(v => side(v.title, { view: v.id }, place.view === v.id, v.count, v.color)),
    side('Review', { at: 'review' }, isInReview, home ? reviewed(home).filter(r => r.review.isDue).length : 0, 'purple'),
    side('Search', { at: 'search' }, place.at === 'search', 0, 'gray'),
    side('More', { at: 'more' }, isInMore, 0, 'gray'),
    home?.files.length ? el('h2', {}, 'Todo Files') : '',
    (home?.files || []).map(f => side(f.name, { file: f.file }, place.file === f.file && !isInReview, f.count, 'file')))
}

function drawTabs() {
  if (isWide.matches) return drawSidebar()
  const today = todayView(), due = home ? reviewed(home).filter(r => r.review.isDue).length : 0
  const isInReview = place.at === 'review' || place.from === 'review'
  const tabs = [
    ['Agenda', { at: 'agenda' }, place.at === 'agenda'],
    ['Lists', { at: 'lists' }, !isInReview && !isTab(place) && (!place.at || place.at === 'lists' || place.at === 'more')],
    today && ['Today', { view: today.id }, isTab(place)],
    ['Review', { at: 'review' }, isInReview, due],
    ['Search', { at: 'search' }, place.at === 'search'],
  ]
  fill($('tabs'), ...tabs.filter(Boolean).map(([title, where, isHere, count]) => el('button', { 'aria-current': isHere && 'page', onclick: () => go(where) }, title, count ? el('small', {}, String(count)) : '')))
}

const link = (title, count, where, { small, color, depth } = {}) => el('button', { class: 'link' + (depth ? ' in' + Math.min(depth, 3) : ''), onclick: () => go(where) },
  color && el('i', { class: 'dot ' + color }), el('span', {}, title, small && el('small', {}, small)), el('span', { class: 'count' }, count ? String(count) : ''))

const viewLink = v => link(v.title, v.count, { view: v.id }, { color: v.color })

// The lists that aren't in the left panel on the Mac, which has them under More too.
async function moreScreen(from) {
  home = await from.home()
  const hidden = home.views.filter(v => !v.isShown)
  return ['More', [
    hidden.length && el('div', { class: 'card' }, hidden.map(viewLink)),
    el('h2', {}, 'Quick Capture'),
    el('div', { class: 'card' }, el('button', { class: 'link', onclick: shortcutScreen }, el('span', {}, 'Set Up an iPhone Shortcut'), el('span', {}))),
  ]]
}

// How to make the Shortcut, with what has to be pasted into it.
async function shortcutScreen() {
  const copy = (title, text) => {
    const box = el('input', { readonly: true, value: text, 'aria-label': title, onfocus: () => box.select() })
    return el('div', { class: 'copy' }, box, chip('Copy', undefined, async () => {
      try { await navigator.clipboard.writeText(text); toast('Copied') } catch { box.focus(); box.setSelectionRange(0, text.length); toast('Hold the selected text to copy it.') }
    }))
  }
  const steps = (made) => [
    el('p', {}, `In the Shortcuts app, make a new shortcut with these three actions. What you type or say goes to the Inbox of ${made.file}.`),
    el('ol', {},
      el('li', {}, el('b', {}, 'Ask for Input'), ' (Text). Or ', el('b', {}, 'Dictate Text'), ', to speak instead.'),
      el('li', {}, el('b', {}, 'Get Contents of URL'), ', with this address:', copy('Address', new URL('api/capture', location.href.split('#')[0]).href),
        'Open its options and choose:',
        el('ul', {},
          el('li', {}, 'Method: ', el('b', {}, 'POST')),
          el('li', {}, 'Headers: add one with the key ', el('b', {}, 'Authorization'), ' and this text:', copy('Authorization', 'Bearer ' + made.key)),
          el('li', {}, 'Request Body: ', el('b', {}, 'JSON'), '. Add a Text field with the key ', el('b', {}, 'text'), ', and choose the answer from step 1 as its text.'))),
      el('li', {}, el('b', {}, 'Show Notification'), ', with the Contents of URL.')),
    el('p', {}, 'Then start it from the Home Screen, the Action button, or by saying its name to Siri.'),
    el('p', { class: 'hint' }, 'The key above can only add actions. It isn’t shown again; setting this up again makes a new one, and the old one stops working. It also stops when this phone is removed in NA Viewer’s settings. Don’t share the shortcut, as the key is in it.')]
  const wrong = el('p', { class: 'bad-text', role: 'alert' })
  const draw = (...content) => openSheet(el('div', { class: 'bar' }, el('span', {}, ''), el('b', {}, 'iPhone Shortcut'), el('button', { onclick: closeSheet }, 'Close')), ...content)
  const button = el('button', { class: 'main', onclick: async () => {
    button.disabled = true
    try { draw(...steps(await api('shortcut', {}))) } catch (e) { wrong.textContent = e.message; button.disabled = false }
  } }, 'Make a Key')
  draw(el('p', {}, 'A shortcut adds an action without opening this app. It takes a few minutes to set up, once.'),
    el('p', { class: 'hint' }, 'It gets a key of its own, which can only add actions. If you set one up on this phone before, that one stops working.'), wrong, button)
}

async function homeScreen(from) {
  home = await from.home()
  return ['Lists', [
    el('div', { class: 'card' }, home.views.filter(v => v.isShown).map(viewLink), link('More', 0, { at: 'more' })),
    home.files.length ? el('h2', {}, 'Todo Files') : el('p', { class: 'empty' }, 'na doesn’t know any todo files yet.'),
    el('div', { class: 'card' }, home.files.map(f => link(f.name, f.count, { file: f.file }))),
    !isSecureContext && el('p', { class: 'hint' }, 'This address isn’t https, so your phone won’t open the app without a connection. Actions you add while it is open are still kept until they can be sent.'),
  ]]
}

async function needHome() { if (!home) home = kept?.home || await api('home') }

// Lists leave out Archive until it is asked for, one list at a time. Only the Mac can show it, as it isn't kept here.
let withArchive = ''
const archiveOf = where => withArchive === JSON.stringify(where) ? { ...where, archive: 1 } : where
function archiveButton(list, where, redraw) {
  const isShown = withArchive === JSON.stringify(where)
  if (!isReached || !(list.archived || isShown)) return ''
  return el('div', { class: 'archive' }, chip(isShown ? 'Hide Archive' : `Show ${list.archived} in Archive`, undefined, () => { withArchive = isShown ? '' : JSON.stringify(where); redraw() }))
}

async function listScreen(from) {
  // A file's projects have counts of their own to keep current.
  const [list] = await Promise.all([from.list(archiveOf(place)), place.file ? from.home().then(h => { home = h }) : null])
  const file = home.files.find(f => f.file === place.file)
  const projects = file && !place.project ? file.projects : []
  const project = file?.projects.find(p => p.path === place.project)
  if (isMovingOn) moveOn()
  return [list.title, [
    project && projectCard(file, project),
    ...sections(list, !place.file, list.empty),
    archiveButton(list, place, reload),
    projects.length ? el('h2', {}, 'Projects') : '',
    projects.length ? el('div', { class: 'card' }, projects.map(p => link(p.title, p.count, { file: place.file, project: p.path }, { small: p.status, depth: p.depth }))) : '',
  ]]
}

function sections(list, showsFile, empty) {
  if (!list.count) return [el('p', { class: 'empty' }, empty)]
  const nodes = []
  for (const section of list.sections) {
    let project = null, card
    for (const item of section.items) {
      if (item.project !== project) {
        project = item.project
        const path = project.split(':').join(' › ')
        nodes.push(el('h2', {}, path || section.title, showsFile && path && path !== section.title && el('small', {}, section.title)), card = el('div', { class: 'card' }))
      }
      card.append(row(item, item.depth))
    }
  }
  const shown = list.sections.reduce((n, s) => n + s.items.length, 0)
  if (shown < list.count) nodes.push(el('p', { class: 'empty' }, `The first ${shown} of ${list.count}.`))
  return nodes
}

// Days from today to a date written as 2026-12-30.
const daysTo = text => Math.round((new Date(text.slice(0, 10) + 'T12:00') - new Date(new Date().toDateString() + ' 12:00')) / 86400000)
const nearDays = { '-1': 'Yesterday', 0: 'Today', 1: 'Tomorrow' }

// The Mac says these as of when it was asked, which for a kept copy may be days ago.
function current(when) {
  if (!when) return when
  const days = daysTo(when.text), date = new Date(when.text.slice(0, 10) + 'T' + (when.text.slice(11) || '12:00'))
  const day = nearDays[days] || date.toLocaleDateString([], days > 1 && days < 7 ? { weekday: 'long' } : { month: 'short', day: 'numeric', year: date.getFullYear() === new Date().getFullYear() ? undefined : 'numeric' })
  return { text: when.text, label: day + (when.text.length > 10 ? ' ' + date.toLocaleTimeString([], { timeStyle: 'short' }) : ''), isPast: when.text.length > 10 ? date < new Date() : days < 0 }
}

// ---- Agenda ----

// A section that folds up under its title. While it is folded, `folded` is shown beside the title.
function foldCard(name, title, { count, folded, extra }, ...content) {
  const inside = el('div', { class: 'inside' }, ...content)
  const more = el('span', { class: 'folded' }, count ? el('span', { class: 'count' }, String(count)) : '', folded || '')
  const head = el('button', { class: 'fold', onclick: () => { store.set('fold-' + name, inside.hidden ? null : '1'); set() } }, el('b', {}, title), el('i', {}, '›'), more)
  function set() {
    const isFolded = Boolean(store.get('fold-' + name))
    inside.hidden = isFolded
    more.hidden = !isFolded
    head.setAttribute('aria-expanded', String(!isFolded))
  }
  set()
  return el('section', { class: 'card', id: 'card-' + name }, el('div', { class: 'head' }, head, extra), inside)
}

const otherDay = (day, by) => isoDate(daysTo(day) + by)
const goDay = day => go(day === isoDate(0) ? { at: 'agenda' } : { at: 'agenda', day })

// Headings that fold up what is under them. Those that are folded are remembered by name.
const foldedGroups = () => { try { return new Set(JSON.parse(store.get('fold-groups'))) } catch { return new Set() } }
function foldGroup(name, title, small, count, ...content) {
  const inside = el('div', {}, ...content), hidden = el('span', { class: 'count' }, String(count))
  const head = el('button', { class: 'group-head', onclick: () => {
    const folded = foldedGroups()
    if (!folded.delete(name)) folded.add(name)
    store.set('fold-groups', folded.size ? JSON.stringify([...folded]) : null)
    set()
  } }, el('i', {}, '›'), el('span', {}, title, small && el('small', {}, small)), hidden)
  function set() {
    const isFolded = foldedGroups().has(name)
    inside.hidden = isFolded
    hidden.hidden = !isFolded
    head.setAttribute('aria-expanded', String(!isFolded))
  }
  set()
  return el('div', {}, el('h3', {}, head), inside)
}

const fileName = path => home.files.find(f => f.file === path)?.name

// The tasks under their project, or under their context: the first tag that says where or how, such as @phone.
function taskGroups(list, isByContext) {
  if (!list.count) return el('p', { class: 'none' }, list.empty)
  const groups = new Map()
  for (const section of list.sections) for (const item of section.items) {
    const context = item.context || '', path = item.project.split(':').join(' › ')
    const name = isByContext ? 'context ' + context : 'project ' + item.file + ' ' + item.project
    if (!groups.has(name)) groups.set(name, isByContext ? { title: context ? context[0].toUpperCase() + context.slice(1) : 'Other', items: [] } : { title: path || section.title, small: path && path !== section.title && section.title, items: [] })
    groups.get(name).items.push(item)
  }
  let found = [...groups]
  if (isByContext) {
    // What is flagged and not finished, then what is due first, as on the Mac.
    const due = item => (item.isFlagged && item.state !== 'done' && item.state !== 'cancelled' ? '0 ' : '1 ') + (item.due?.text || '9')
    for (const [, group] of found) group.items.sort((a, b) => due(a) < due(b) ? -1 : due(a) > due(b) ? 1 : a.title.localeCompare(b.title, undefined, { numeric: true }))
    found = [...found.filter(([name]) => name !== 'context '), ...found.filter(([name]) => name === 'context ')]
  }
  const shown = list.sections.reduce((n, s) => n + s.items.length, 0)
  return [found.map(([name, g]) => foldGroup(name, g.title, g.small, g.items.length, g.items.map(item => isByContext ? row(item, 0, placeOf(item)) : row(item, item.depth)))),
    shown < list.count && el('p', { class: 'none' }, `The first ${shown} of ${list.count}.`)]
}

// Its project, and its file when there are several.
function placeOf(item) {
  const file = fileName(item.file)
  return [item.project.split(':').join(' › '), home.files.length > 1 && file !== item.project && file].filter(Boolean).join(' · ')
}

function dayBar(day) {
  const days = daysTo(day), date = new Date(day + 'T12:00')
  const picker = el('input', { type: 'date', value: day, 'aria-label': 'Choose a day', onchange: () => picker.value && goDay(picker.value), onclick: () => { try { picker.showPicker() } catch { /* It opens by itself. */ } } })
  return [
    el('div', { class: 'days' },
      el('button', { 'aria-label': 'Previous day', onclick: () => goDay(otherDay(day, -1)) }, '‹'),
      el('div', {}, [-1, 0, 1].map(n => el('button', { 'aria-pressed': String(n === days), onclick: () => goDay(isoDate(n)) }, nearDays[n]))),
      el('button', { 'aria-label': 'Next day', onclick: () => goDay(otherDay(day, 1)) }, '›')),
    el('div', { class: 'day' },
      el('div', {}, el('small', {}, nearDays[days] || (days < 0 ? `${-days} days ago` : `In ${days} days`)),
        el('h2', {}, date.toLocaleDateString([], { weekday: 'long', month: 'long', day: 'numeric', year: date.getFullYear() === new Date().getFullYear() ? undefined : 'numeric' }).replace(/ (?=\d)/, '\u00a0'))),
      el('label', { class: 'chip' }, 'Other day', picker)),
  ]
}

function eventRow(line) {
  const node = el('div', { class: 'item event' }, el('span', { class: 'check' }, el('i', {}, '')),
    el('div', { class: 'open-item' }, el('div', { class: 'words' }, line.event.title), el('div', { class: 'marks' }, line.label && el('span', {}, line.label), el('span', { class: 'own' }, line.event.details || line.event.calendar))))
  // Not as an attribute, which the page isn't allowed to have.
  node.style.setProperty('--own', line.event.color)
  return node
}

// One of Apple's Reminders. It can only be finished here.
function reminderRow({ reminder, label }) {
  const due = current(reminder.due), urgency = due?.isPast ? ' late' : due?.label.startsWith('Today') ? ' soon' : '', p = reminder.priority
  const node = el('div', { class: 'item open' + urgency },
    el('button', { class: 'check', 'aria-label': 'Finish ' + reminder.title, onclick: e => tickReminder(reminder, e.currentTarget) }, el('i', {}, '')),
    el('div', { class: 'open-item' },
      el('div', { class: 'words' }, p ? el('span', { class: 'rank' }, p < 5 ? '!!! ' : p === 5 ? '!! ' : '! ') : '', reminder.title),
      reminder.note && el('div', { class: 'memo' }, reminder.note),
      el('div', { class: 'marks' }, due && el('span', { class: urgency.trim() }, due.isPast || !label ? 'Due ' + due.label : label), reminder.repeats && el('span', {}, '↻ ' + reminder.repeats), el('span', { class: 'own' }, reminder.list))))
  node.style.setProperty('--own', reminder.color)
  return node
}

async function tickReminder({ id, title, due }, button) {
  button.disabled = true
  try { said(await api('reminder', { id, title, due: due?.text })) } catch (e) { fail(e) }
  button.disabled = false
  reload()
}

function agendaRow(line) {
  if (line.event) return eventRow(line)
  if (line.reminder) return reminderRow(line)
  return row(line.item, 0, (line.reason === 'available' ? 'Available · ' : '') + placeOf(line.item))
}

async function agendaScreen(from) {
  home = await from.home()
  const day = /^\d{4}-\d\d-\d\d$/.test(place.day || '') ? place.day : isoDate(0), isToday = day === isoDate(0)
  // Its own choice of list, while that is still there.
  const view = home.views.find(v => v.id === store.get('agendaView')) || home.views.find(v => v.id === home.agendaView)
  const [agenda, tasks] = await Promise.all([from.agenda(day), view ? from.list({ view: view.id }) : null])
  const lines = agenda?.lines || []
  const timed = lines.filter(l => l.isAhead), next = timed.find(l => !isToday || l.time > Date.now())
  const nextText = next ? next.clock + '  ' + (next.event || next.reminder || next.item).title : timed.length ? 'Nothing more today' : ''
  const column = (title, found) => foldGroup('agenda ' + title, title, '', found.length, found.length ? found.map(agendaRow) : el('p', { class: 'none' }, 'Nothing'))
  const isByContext = store.get('agendaGroup') === 'context'
  const by = (title, is) => el('button', { 'aria-pressed': String(is === isByContext), onclick: () => { store.set('agendaGroup', is ? 'context' : null); reload() } }, title)
  return ['Agenda', [
    dayBar(day),
    foldCard('agenda', 'Agenda', { count: lines.length, folded: nextText, extra: el('button', { class: 'plus', 'aria-label': 'Add an action due on this day', onclick: () => addScreen(undefined, day) }, '+') },
      agenda ? el('div', { class: 'columns' }, column('All Day + No Time', lines.filter(l => !l.time)), column('Timed', lines.filter(l => l.time))) : el('p', { class: 'none' }, 'This day isn’t kept on this phone. It shows once your Mac answers.'),
      agenda?.events === 'off' && el('p', { class: 'none' }, 'To see your calendar too, turn on Calendars in NA Viewer’s settings on your Mac.'),
      agenda?.events === 'denied' && el('p', { class: 'none' }, 'macOS isn’t letting NA Viewer read your calendars.')),
    agenda?.hasLog && foldCard('doing', 'Doing', {}, logBox(day, from.isMac)),
    foldCard('tasks', 'Tasks', { count: tasks?.count, extra: view && el('select', { 'aria-label': 'The list shown here', onchange: e => { store.set('agendaView', e.target.value); reload() } }, home.views.map(v => el('option', { value: v.id, selected: v === view }, v.title))) },
      tasks ? [el('div', { class: 'by', role: 'group', 'aria-label': 'Group by' }, by('Project', false), by('Context', true)), taskGroups(tasks, isByContext)] : el('p', { class: 'none' }, 'There are no lists.')),
  ], nextText + (store.get('agendaView') || '') + isByContext]
}

// Fetched apart from the rest, because reading the log takes the Mac a second.
const logs = {}
function logBox(day, isMac) {
  const box = el('div', { id: 'log', 'data-day': day })
  const isAhead = daysTo(day) > 0
  drawLog(box, day, isAhead ? { entries: [] } : logs[day] || kept?.doing?.[day])
  if (isMac && !isAhead) api('doing?day=' + day).then(log => { logs[day] = log }, () => { logs[day] ||= kept?.doing?.[day] || { entries: null } }).then(() => {
    const now = $('log')
    if (now?.dataset.day === day) drawLog(now, day, logs[day])
  })
  return box
}

// The icons of log entries, drawn here because the page may load no pictures from elsewhere. On a grid of 24.
const markIcons = {
  place: ['Place', 'M12 21s-7-6.2-7-11.5a7 7 0 0 1 14 0C19 14.8 12 21 12 21z M12 7a2.5 2.5 0 1 0 0 5a2.5 2.5 0 1 0 0-5z'],
  later: ['For later', 'M9 17.5v-1.5c0-1.5-3-3-3-6.5a6 6 0 0 1 12 0c0 3.5-3 5-3 6.5v1.5z M10 21h4'],
  meeting: ['Meeting', 'M5 5.5h14a1 1 0 0 1 1 1V19a1 1 0 0 1-1 1H5a1 1 0 0 1-1-1V6.5a1 1 0 0 1 1-1z M4 10.5h16 M8 3v4 M16 3v4'],
  done: ['Finished', 'M12 3a9 9 0 1 0 0 18a9 9 0 1 0 0-18z M8 12.3l2.8 2.8 5.2-5.8'],
  flagged: ['Flagged', 'M12 3.5l2.6 5.4 5.9.8-4.3 4.1 1 5.9-5.2-2.8-5.2 2.8 1-5.9-4.3-4.1 5.9-.8z'],
  running: ['', 'M12 3a9 9 0 1 0 0 18a9 9 0 1 0 0-18z M12 3a9 9 0 0 0 0 18z'],
}

function markIcon({ mark, isRunning }) {
  const [name, path] = markIcons[mark] || []
  // A copy kept by an older version has none.
  if (!path) return null
  const svg = (tag, props, ...children) => {
    const node = document.createElementNS('http://www.w3.org/2000/svg', tag)
    for (const [key, value] of Object.entries(props)) node.setAttribute(key, value)
    node.append(...children)
    return node
  }
  const words = [name, isRunning && 'in progress'].filter(Boolean).join(', ')
  return svg('svg', { viewBox: '0 0 24 24', class: `mark ${mark}${isRunning ? ' now' : ''}`, role: 'img', 'aria-label': words[0].toUpperCase() + words.slice(1) }, svg('path', { d: path }))
}

function drawLog(box, day, log) {
  const text = JSON.stringify(log) || ''
  if (box.dataset.log === text && box.childNodes.length) return
  box.dataset.log = text
  const none = text => el('p', { class: 'none' }, text)
  if (!log) return fill(box, none('Reading the log…'))
  if (!log.entries) return fill(box, none('Couldn’t read the doing log.'))
  if (!log.entries.length) return fill(box, none(daysTo(day) >= 0 ? 'Nothing logged yet.' : 'Nothing was logged.'))
  fill(box, log.entries.map(e => el('div', { class: 'entry' }, el('time', {}, e.time), markIcon(e), el('div', {}, el('div', {}, el('b', {}, linked(e.title)), ' ', el('small', {}, e.section)), e.notes.length ? el('ul', {}, e.notes.map(n => el('li', {}, linked(n)))) : ''))))
}

// Text with its web addresses, bare or as [words](address), made into links.
function linked(text) {
  const nodes = []
  let at = 0
  for (const m of text.matchAll(/\[([^\]]+)\]\((https?:\/\/[^\s)]+)\)|https?:\/\/[^\s<>]+/g)) {
    nodes.push(text.slice(at, m.index), el('a', { href: m[2] || m[0], target: '_blank', rel: 'noopener noreferrer' }, m[1] || m[0]))
    at = m.index + m[0].length
  }
  return [...nodes, text.slice(at)].filter(Boolean)
}

// ---- Projects and their review ----

// Every project that can be reviewed, with the file it is in.
const reviewed = home => home.files.flatMap(file => file.projects.filter(p => p.review).map(p => ({ ...p, file })))

function reviewRow(p) {
  const place = [...p.path.split(':').slice(0, -1).reverse(), p.file.name].join(' · ')
  return el('button', { class: 'link', onclick: () => go({ file: p.file.file, project: p.path, from: 'review' }) },
    el('span', {}, p.title, el('small', {}, place), el('small', { class: p.review.isStuck ? 'stuck' : '' }, (p.review.isStuck ? '⚠ ' : '') + p.review.step)),
    el('span', { class: 'count' }, p.review.isDue || !p.review.next ? '' : current(p.review.next).label))
}

async function reviewScreen(from) {
  home = await from.home()
  const all = reviewed(home)
  const group = (title, found) => found.length ? [el('h2', {}, title), el('div', { class: 'card' }, found.map(reviewRow))] : []
  const nextText = p => p.review.next?.text || '9'
  const due = all.filter(p => p.review.isDue)
  return ['Review', [
    !due.length && el('p', { class: 'empty' }, all.length ? 'Nothing to review.' : 'Projects with open actions appear here.'),
    ...group('To Review', due),
    ...group('Later', all.filter(p => !p.review.isDue && p.review.isScheduled).sort((a, b) => nextText(a) < nextText(b) ? -1 : 1)),
    ...group('Not Scheduled', all.filter(p => !p.review.isScheduled)),
  ].flat()]
}

async function changeProject(file, project, what) {
  const done = await api('project', { file: file.file, project: project.path, ...what })
  said(done)
}

// The project just marked reviewed, while its button says so, and until when the button of the one after it waits.
// Both have it in the same place, so a second tap would mark a project nobody looked at. Kept here because the screen may be drawn again meanwhile.
let marked = null, isMovingOn = false, waitsUntil = 0
const pause = ms => new Promise(done => setTimeout(done, ms))

// The next project is about to be shown.
function moveOn() {
  isMovingOn = false
  waitsUntil = Date.now() + 800
  $('main').classList.remove('next')
  void $('main').offsetWidth
  $('main').classList.add('next')
}

function reviewButton(mark, name) {
  if (marked?.name === name) return el('button', { id: 'mark', type: 'button', class: 'chip' + (marked.isSaved ? ' reviewed' : ''), disabled: true }, marked.isSaved ? '✓ Reviewed' : 'Saving…')
  const button = chip('Mark Reviewed', undefined, mark), wait = waitsUntil - Date.now()
  button.id = 'mark'
  if (wait > 0) {
    button.disabled = true
    setTimeout(() => { button.disabled = false }, wait)
  }
  return button
}

function projectCard(file, project) {
  const review = project.review
  const act = run => async e => {
    e.currentTarget.disabled = true
    try { await run() } catch (e) { fail(e) }
    reload()
  }
  // On to the next one that is due, as on the Mac, once it was seen that this one is done.
  const name = file.file + '\n' + project.path
  const markReviewed = async () => {
    if (marked) return
    const from = location.hash, due = reviewed(home).filter(p => p.review.isDue)
    const next = due[due.findIndex(p => p.file.file === file.file && p.path === project.path) + 1]
    const say = now => {
      marked = now
      if (location.hash === from) $('mark')?.replaceWith(reviewButton(markReviewed, name))
    }
    say({ name })
    try {
      await changeProject(file, project, { isReviewed: true })
    } catch (e) {
      say(null)
      fail(e)
      return reload()
    }
    say({ name, isSaved: true })
    await pause(1000)
    // Somewhere else may have been chosen meanwhile.
    if (place.from !== 'review' || location.hash !== from) {
      say(null)
      return reload()
    }
    marked = null
    isMovingOn = Boolean(next)
    go(next ? { file: next.file.file, project: next.path, from: 'review' } : { at: 'review' })
  }
  return el('div', { class: 'card project' },
    el('p', {}, [project.status, review && review.step !== project.status && review.step, review && (review.last ? 'Reviewed ' + current(review.last).label : 'Never reviewed')].filter(Boolean).map(t => el('span', { class: review?.isStuck && t === review.step ? 'stuck' : '' }, t))),
    el('div', { class: 'row' },
      review && reviewButton(markReviewed, name),
      chip(project.isOnHold ? 'Make Active' : 'Put on Hold', undefined, act(() => changeProject(file, project, { isOnHold: !project.isOnHold }))),
      chip('More…', undefined, () => projectSheet(file.file, project.path))))
}

function projectSheet(filePath, path) {
  const file = home.files.find(f => f.file === filePath), project = file?.projects.find(p => p.path === path)
  if (!project) return closeSheet()
  const save = async what => {
    try {
      await changeProject(file, project, what)
      home = await mac.home()
    } catch (e) { fail(e) }
    if ($('sheet').open) projectSheet(filePath, path)
  }
  const own = project.review?.every || ''
  // A copy kept by an older version has no choices.
  const usual = home.reviewChoices || [], rules = [...usual, ...(own && own !== 'never' && !usual.includes(own) ? [own] : [])]
  openSheet(
    el('div', { class: 'bar' }, el('small', {}, file.name), el('button', { onclick: closeSheet }, 'Close')),
    el('h1', {}, project.title),
    group(
      dateRow('Defer', project.until && current(project.until), until => save({ until })),
      project.review && pickRow('Review', [
        el('option', { value: '' }, home.usualReview ? `As usual (${home.usualReview})` : 'Not scheduled'),
        rules.map(r => el('option', { value: r }, r[0].toUpperCase() + r.slice(1))),
        el('option', { value: 'never' }, 'Never')].flat(), own, every => save({ every }))),
    el('p', { class: 'hint' }, 'While a project is deferred, its actions stay out of your lists.'))
}

// ---- Search ----

let searchTimer
async function searchScreen(from, isQuiet) {
  const field = $('q')
  if (isQuiet && field) { await search(field.value); return ['Search', null] }
  if (field) return ['Search', null]
  const input = el('input', { id: 'q', type: 'search', placeholder: 'Words, @tag, or a search', 'aria-label': 'Search', autocapitalize: 'off', autocomplete: 'off', enterkeyhint: 'search', value: store.get('search') || '',
    oninput: () => { clearTimeout(searchTimer); searchTimer = setTimeout(() => search(input.value), 350) } })
  setTimeout(() => { search(input.value); if (!input.value) input.focus() })
  return ['Search', [input, el('div', { id: 'found' })]]
}

let searches = 0
async function search(text) {
  const mine = ++searches
  store.set('search', text)
  let nodes = []
  if (text.trim()) {
    try {
      const where = { q: text }
      const list = await mac.list(archiveOf(where)).catch(e => { if (e.status) throw e; return copy.list({ q: text }) })
      nodes = [...sections(list, true, list.empty), archiveButton(list, where, () => search(text))]
    } catch (e) { nodes = [el('p', { class: 'empty' }, e.message)] }
  }
  drawNote()
  if (mine === searches) { const box = $('found'); if (box) fill(box, nodes) }
}

// ---- Items ----

const stateNames = { open: 'Not started', started: 'In progress', waiting: 'Waiting', maybe: 'Maybe', done: 'Done', cancelled: 'Cancelled' }
const signs = { waiting: '‖', maybe: '?', done: '✓', cancelled: '×' }

// The item in the panel on the right, which stays marked in the list.
let picked = null
const nameOf = item => item.file + '\n' + item.line
function pick(item) {
  picked = item && nameOf(item)
  for (const node of document.querySelectorAll('.item[data-item]')) node.classList.toggle('picked', node.dataset.item === picked)
}

function row(item, depth, where) {
  item = { ...item, due: current(item.due), deferred: current(item.deferred) }
  const isClosed = item.state === 'done' || item.state === 'cancelled'
  const urgency = isClosed ? '' : item.due?.isPast ? ' late' : item.isFlagged || item.due?.label.startsWith('Today') ? ' soon' : ''
  const marks = [
    item.due && el('span', { class: urgency.trim() }, 'Due ' + item.due.label),
    item.deferred && !isClosed && el('span', {}, 'From ' + item.deferred.label),
    item.isToday && el('span', {}, '★ Today'), item.isFlagged && el('span', { class: 'soon' }, '⚑ Flagged'),
    item.priority && el('span', {}, 'Priority ' + item.priority),
    item.repeat && el('span', {}, '↻ ' + item.repeat),
    item.tags.map(t => el('span', {}, '@' + t.name + (t.value ? `(${t.value})` : ''))),
    item.note && el('span', {}, 'Note'), where && el('span', {}, where),
  ].flat().filter(Boolean)
  return el('div', { 'data-item': nameOf(item), class: 'item ' + (picked === nameOf(item) ? 'picked ' : '') + item.state + urgency + (item.isWaiting && !isClosed ? ' asleep' : '') + (depth ? ' in' + Math.min(depth, 3) : '') },
    item.type === 'task'
      ? el('button', { class: 'check', 'aria-label': (isClosed ? 'Reopen ' : 'Finish ') + item.title, onclick: e => tick(item, e.currentTarget) }, el('i', {}, signs[item.state] || ''))
      : el('span', { class: 'check' }),
    el('button', { class: 'open-item', onclick: () => details(item) }, el('div', { class: 'words' }, item.title || '(no title)'), marks.length ? el('div', { class: 'marks' }, marks) : ''))
}

async function tick(item, button) {
  button.disabled = true
  const wasPicked = picked === nameOf(item)
  try {
    const done = await change(item, { state: item.state === 'done' || item.state === 'cancelled' ? 'open' : 'done' })
    said(done)
    if (wasPicked && isDocked()) done.item ? details(done.item) : closeSheet()
  } catch (e) { fail(e) }
  button.disabled = false
  reload()
}

const change = (item, what) => api('change', { file: item.file, line: item.line, text: item.text, ...what })

function said(done) {
  isStale = true
  if (!done.change) return
  const undo = { title: 'Undo', run: async () => {
    try { toast((await api('undo', { change: done.change })).summary) } catch (e) { fail(e) }
    closeSheet()
    reload()
  } }
  // The last next action of its project is closed, so another could take its place.
  const next = done.next && { title: 'Make Next', run: async () => {
    try { said(await change(done.next, { isNext: true })) } catch (e) { fail(e) }
    if (!$('sheet').open || isDocked()) reload()
  } }
  toast(next ? `${done.summary}. Next step: “${done.next.title}”` : done.summary, [next, undo])
}

// ---- Details ----

// Beside the list rather than over it.
const isDocked = () => $('sheet').open && document.body.classList.contains('docked')

function showSheet(kind) {
  const sheet = $('sheet'), docks = kind === 'details' && hasPanel.matches
  if (sheet.open && sheet.className === kind && isDocked() === docks) return
  if (sheet.open) sheet.close()
  sheet.className = kind
  document.body.classList.toggle('docked', docks)
  if (docks) return sheet.show()
  sheet.showModal()
  // The sheet itself takes the focus, not its first button.
  sheet.focus()
}

const openSheet = (...content) => fillSheet('center', content)
function fillSheet(kind, content) {
  const sheet = $('sheet')
  if (kind !== 'details') pick(null)
  // The message stays when the sheet is drawn again.
  fill(sheet, ...content, sheet.contains(toastBox) && toastBox)
  showSheet(kind)
  sheet.scrollTop = 0
}
function closeSheet() { if ($('sheet').open) $('sheet').close() }

const field = (title, control, note) => el('label', { class: 'field' }, el('b', {}, title, note && el('span', {}, note)), control)
const chip = (title, isOn, run) => el('button', { type: 'button', class: 'chip', 'aria-pressed': isOn === undefined ? null : String(Boolean(isOn)), onclick: run }, title)

function isoDate(days) {
  const d = new Date()
  d.setDate(d.getDate() + days)
  return [d.getFullYear(), String(d.getMonth() + 1).padStart(2, '0'), String(d.getDate()).padStart(2, '0')].join('-')
}

// ---- The rows of a sheet: a name, and its value at the other end ----

const group = (...rows) => el('div', { class: 'card group' }, ...rows)
const arrow = isDown => el('i', { class: 'arrow' + (isDown ? ' down' : '') }, '›')

// A row that opens the phone's own list of choices.
function pickRow(title, options, value, set) {
  const shown = el('span', {}), pick = el('select', { 'aria-label': title, onchange: () => { say(); set(pick.value) } }, options)
  const say = () => { shown.textContent = pick.selectedOptions[0]?.textContent || '' }
  if (value !== undefined) pick.value = value
  say()
  return el('div', { class: 'line' }, el('b', {}, title), shown, arrow(true), pick)
}

// A row that unfolds to show what it can be set to. One is open at a time, and stays so when the sheet is drawn again.
let openRow = null
function foldRow(title, value, isLate, ...content) {
  const options = el('div', { class: 'options', hidden: openRow !== title }, ...content)
  const head = el('button', { type: 'button', class: 'line', 'aria-expanded': String(!options.hidden), onclick: () => {
    openRow = options.hidden ? title : null
    for (const other of $('sheet').querySelectorAll('.options')) {
      other.hidden = other !== options || !openRow
      other.previousElementSibling.setAttribute('aria-expanded', String(!other.hidden))
    }
  } }, el('b', {}, title), el('span', { class: isLate ? 'bad-text' : value ? 'set' : '' }, value || 'None'), arrow())
  return el('div', {}, head, options)
}

function dateRow(title, when, set) {
  // A time of day stays when the day changes.
  const time = when?.text.slice(10) || '', day = when?.text.slice(0, 10) || ''
  const choose = date => { openRow = null; set(date && date + time) }
  // Never empty: an iPhone fills in today as it opens an empty one, as if that had been chosen.
  const input = el('input', { type: 'date', 'aria-label': title + ' date', value: day || isoDate(0), onchange: () => { if (input.value) choose(input.value) }, onclick: () => { try { input.showPicker() } catch { /* It opens by itself. */ } } })
  const near = (name, days) => chip(name, day === isoDate(days), () => choose(isoDate(days)))
  return foldRow(title, when && (when.label || current(when).label), title === 'Due' && when?.isPast,
    el('div', { class: 'row' }, near('Today', 0), near('Tomorrow', 1), near('+1 week', 7)),
    el('div', { class: 'row' }, el('label', { class: 'chip over' }, 'Choose a date', input), when && chip('Remove', undefined, () => choose(''))))
}

function repeatRow(rule, set) {
  const ending = ' after completion', counts = Boolean(rule?.endsWith(ending)), base = counts ? rule.slice(0, -ending.length) : rule
  const input = el('input', { value: rule || '', placeholder: 'Or type one: every 2 weeks', 'aria-label': 'Repeat', autocapitalize: 'off', enterkeyhint: 'done', onchange: () => set(input.value), onkeydown: leaveOnReturn })
  const pick = unit => chip(unit[0].toUpperCase() + unit.slice(1), base === 'every ' + unit, () => set('every ' + unit + (counts ? ending : '')))
  return foldRow('Repeat', rule && rule[0].toUpperCase() + rule.slice(1), false,
    el('div', { class: 'row' }, ['day', 'week', 'month', 'year'].map(pick)),
    input,
    rule && el('div', { class: 'row' }, chip('Count from when it’s done', counts, () => set(counts ? base : rule + ending)), chip('Remove', undefined, () => { openRow = null; set('') })))
}

const leaveOnReturn = e => { if (e.key === 'Enter') { e.preventDefault(); e.target.blur() } }

function tagRow(tags, save) {
  const input = el('input', { id: 'tag', placeholder: 'Add a tag', 'aria-label': 'Add a tag', autocapitalize: 'off', autocorrect: 'off', enterkeyhint: 'done', onkeydown: leaveOnReturn, onchange: () => { if (input.value.trim()) save({ addTag: input.value }) } })
  return el('div', { class: 'tags' }, tags.map(t => el('button', { type: 'button', class: 'tag', 'aria-label': 'Remove ' + t.name, onclick: () => save({ removeTag: t.name }) }, '@' + t.name + (t.value ? `(${t.value})` : ''), el('span', {}, '×'))), input)
}

// As tall as what is written in it.
function growing(props) {
  const fit = () => { box.style.height = 'auto'; box.style.height = box.scrollHeight + 'px' }
  const box = el('textarea', { rows: 1, ...props, oninput: fit })
  requestAnimationFrame(fit)
  return box
}

const marksRow = (item, set) => el('div', { class: 'row marks-row' }, [['isToday', '★', 'Today'], ['isFlagged', '⚑', 'Flagged'], ['isNext', '→', 'Next']].filter(([name]) => name in item)
  .map(([name, sign, title]) => el('button', { type: 'button', class: 'chip ' + name, 'aria-pressed': String(Boolean(item[name])), onclick: () => set({ [name]: !item[name] }) }, el('i', { 'aria-hidden': 'true' }, sign), title)))

// Adding to a file without an Inbox creates one; moving to it doesn't.
function projectChoices(file, chosen, isNew) {
  const paths = file?.projects.map(p => p.path) || []
  if (isNew && !paths.includes('Inbox')) paths.unshift('Inbox')
  if (chosen && !paths.includes(chosen)) paths.push(chosen)
  return paths.map(p => el('option', { value: p, selected: p === chosen }, p.split(':').join(' › ')))
}

let opened = 0
async function details(first) {
  // Another item may take its place in the panel while a change is being saved.
  const mine = ++opened, isMine = () => mine === opened && $('sheet').open
  let item = first
  let queue = Promise.resolve()
  try { await needHome() } catch (e) { return fail(e) }
  if (mine !== opened) return

  // One at a time, each on the item as the one before left it.
  const save = what => { queue = queue.then(async () => {
    try {
      const done = await change(item, what)
      said(done)
      if (!done.item) { if (isMine()) closeSheet(); else reload(); return }
      item = done.item
      if (!isMine()) return reload()
      if (what.subtask) $('sheet').querySelector('#sub').value = ''
      if (what.addTag) $('sheet').querySelector('#tag').value = ''
    } catch (e) {
      fail(new Problem('Not saved. ' + e.message))
      if (!isMine()) return
      if (e.status === 409) { closeSheet(); return }
      // What was typed stays, to try again. A choice goes back to what it is.
      if (what.title ?? what.note ?? what.subtask ?? what.repeat ?? what.addTag) return
    }
    if (isDocked()) reload()
    if (!(document.activeElement?.matches('#sheet textarea, #sheet input:not([type=date])'))) draw()
  }) }

  function draw() {
    const top = $('sheet').open ? $('sheet').scrollTop : 0
    const isTask = item.type === 'task'
    const file = home.files.find(f => f.file === item.file)
    const isClosed = item.state === 'done' || item.state === 'cancelled'
    pick(item)
    const title = growing({ class: 'name', 'aria-label': 'Title', value: item.title, enterkeyhint: 'done', onkeydown: leaveOnReturn, onchange: () => title.value.trim() ? save({ title: title.value }) : (title.value = item.title) })
    const note = growing({ class: 'about', 'aria-label': 'Note', placeholder: 'Add a note', value: item.note, onchange: () => save({ note: note.value }) })
    const sub = el('input', { id: 'sub', placeholder: 'Add a subtask', 'aria-label': 'Add a subtask', enterkeyhint: 'done', onchange: () => { if (sub.value.trim()) save({ subtask: sub.value }) } })
    fillSheet('details', [
      el('div', { class: 'bar' }, el('small', {}, file?.name || ''), el('button', { onclick: closeSheet }, 'Close')),
      el('div', { class: 'card about-it ' + item.state + (item.due?.isPast && !isClosed ? ' late' : item.isFlagged && !isClosed ? ' soon' : '') },
        isTask && el('button', { class: 'check', 'aria-label': isClosed ? 'Reopen' : 'Finish', onclick: () => save({ state: isClosed ? 'open' : 'done' }) }, el('i', {}, signs[item.state] || '')),
        el('div', {}, title, note)),
      isTask && el('div', { class: 'row steps' }, (isClosed ? [['↺', 'Reopen', 'open']] : [item.state === 'started' ? ['❙❙', 'Pause', 'open'] : ['▶\uFE0E', 'Start', 'started'], ['✓', 'Finish', 'done']])
        .map(([sign, name, state]) => el('button', { type: 'button', class: 'chip ' + state, onclick: () => save({ state }) }, el('i', { 'aria-hidden': 'true' }, sign), name))),
      isTask && marksRow(item, save),
      isTask && group(
        dateRow('Due', current(item.due), due => save({ due })),
        dateRow('Defer', current(item.deferred), date => save({ defer: date })),
        repeatRow(item.repeat, rule => save({ repeat: rule }))),
      isTask && group(
        pickRow('Status', Object.entries(stateNames).map(([value, name]) => el('option', { value }, name)), item.state, state => save({ state })),
        pickRow('Project', projectChoices(file, item.project), undefined, project => save({ project })),
        pickRow('Priority', ['', '5', '4', '3', '2', '1'].map(p => el('option', { value: p }, p === '' ? 'None' : p === '5' ? '5 (highest)' : p)), item.priority || '', priority => save({ priority }))),
      group(tagRow(item.tags, save), isTask && sub)])
    $('sheet').scrollTop = top
  }
  draw()
}

// ---- Adding ----

// With an entry, changes one that is waiting to be sent. With a day, the action is due then.
async function addScreen(entry, day) {
  // Fresh, so that new projects are there; the last known ones will do.
  try { if (isReached || !home) home = await api('home', undefined, 4) } catch (e) { drawNote(); try { await needHome() } catch { return fail(e) } }
  if (!home.files.length) return toast('na doesn’t know any todo files yet.', null, true)
  const last = home.files.find(f => f.file === (entry?.file || place.file || store.get('file'))) || home.files[0]
  let due = entry?.due || day || '', isToday = entry?.isToday || false, isFlagged = entry?.isFlagged || false
  const text = growing({ class: 'name', placeholder: 'What needs doing? Tags work too.', 'aria-label': 'New action', value: entry?.text })
  const known = (file, path) => file.projects.find(p => p.path === path)?.path
  let file = last, project = (entry ? known(last, entry.project) : place.file ? place.project : last.file === store.get('file') ? known(last, store.get('project')) : undefined) || 'Inbox'
  const rows = el('div'), wrong = el('p', { class: 'bad-text', role: 'alert' }, entry?.problem || '')
  const draw = () => fill(rows,
    marksRow({ isToday, isFlagged }, what => { ({ isToday = isToday, isFlagged = isFlagged } = what); draw() }),
    group(
      dateRow('Due', due ? current({ text: due }) : null, d => { due = d; draw() }),
      pickRow('Todo file', home.files.map(f => el('option', { value: f.file }, f.name)), file.file, path => { file = home.files.find(f => f.file === path); project = known(file, project) || 'Inbox'; draw() }),
      pickRow('Project', projectChoices(file, project, true), undefined, path => { project = path })))
  const button = el('button', { class: 'main', onclick: async () => {
    if (!text.value.trim()) return text.focus()
    button.disabled = true
    const added = { id: newID(), file: file.file, fileName: file.name, text: text.value, project: project === 'Inbox' ? '' : project, due, isToday, isFlagged }
    store.set('file', file.file)
    store.set('project', project)
    // Kept before it is sent, in case the app is closed or the connection drops on the way.
    const isKept = setOutbox([...outbox().filter(e => e.id !== entry?.id), added])
    try {
      if (!isReached && isKept) throw new Problem('', 0)
      const done = await send(added)
      leaveOutbox(added.id)
      closeSheet()
      said(done)
    } catch (e) {
      if (e.status || !isKept) {
        // Still on screen, to be put right here.
        if (e.status !== 401) leaveOutbox(added.id)
        if (entry) setOutbox([...outbox(), { ...entry, problem: e.message }])
        wrong.textContent = isKept ? e.message : 'This phone couldn’t keep it, and it wasn’t sent. ' + e.message
        button.disabled = false
        return
      }
      closeSheet()
      toast('Kept on this phone. It will be sent when your Mac can be reached.')
    }
  } }, entry ? 'Save' : 'Add')
  draw()
  openSheet(el('div', { class: 'bar' }, el('button', { onclick: closeSheet }, 'Cancel'), el('b', {}, entry ? 'Waiting to Be Sent' : 'New Action'), el('span', {}, '')),
    el('div', { class: 'card about-it' }, el('div', {}, text)), rows, wrong, button)
  text.focus()
}

async function waitingScreen() {
  const entries = outbox()
  if (!entries.length) return ['Waiting', [el('p', { class: 'empty' }, 'Everything you added has been sent.')]]
  return ['Waiting to Be Sent', [
    el('p', { class: 'hint' }, 'These are only on this phone. They are sent by themselves when the app is open and your Mac can be reached.'),
    el('div', { class: 'card' }, entries.map(e => el('div', { class: 'wait' }, el('div', {}, e.text),
      el('div', { class: 'marks' }, el('span', {}, [e.fileName, ...(e.project || 'Inbox').split(':')].filter(Boolean).join(' › ')), e.due && el('span', {}, 'Due ' + current({ text: e.due }).label)),
      e.problem && el('div', { class: 'bad-text' }, e.problem),
      el('div', { class: 'row' }, el('button', { class: 'chip', onclick: () => addScreen(e) }, 'Change'), el('button', { class: 'chip', onclick: () => {
        leaveOutbox(e.id)
        toast('Removed', { title: 'Undo', run: () => { setOutbox([...outbox(), e]); reload() } })
        reload()
      } }, 'Remove'))))),
  ]]
}

// ---- Pairing ----

function showPairing() {
  $('tabs').hidden = $('add').hidden = $('back').hidden = true
  $('title').textContent = 'NA Viewer'
  const isInstalled = navigator.standalone || matchMedia('(display-mode: standalone)').matches
  // An iPad says it is a Mac.
  const isIPad = /iPad/.test(navigator.userAgent) || (/Macintosh/.test(navigator.userAgent) && navigator.maxTouchPoints > 1)
  const isPhone = isIPad || /iPhone|Android/.test(navigator.userAgent)
  const code = el('input', { id: 'code', maxlength: 9, autocapitalize: 'characters', autocomplete: 'off', autocorrect: 'off', spellcheck: 'false', 'aria-label': 'Code' })
  const name = el('input', { value: /iPhone/.test(navigator.userAgent) ? 'iPhone' : isIPad ? 'iPad' : /Android/.test(navigator.userAgent) ? 'Android phone' : 'Browser', maxlength: 40 })
  const wrong = el('p', { class: 'bad-text', role: 'alert' })
  const button = el('button', { class: 'main', onclick: async () => {
    button.disabled = true
    try {
      key = (await api('pair', { code: code.value, name: name.value })).key
      store.set('key', key)
      home = null
      // Asks the phone not to clear what is kept when it runs low on space.
      navigator.storage?.persist?.().catch(() => {})
      show()
    } catch (e) { wrong.textContent = e.message; button.disabled = false }
  } }, 'Pair')
  fill($('main'), 
    isPhone && !isInstalled && el('p', {}, el('b', {}, 'Add this page to your Home Screen first. '), 'The installed app keeps its own key, so pair it there.'),
    el('p', { class: 'hint' }, 'On your Mac, open NA Viewer’s settings, choose Phone, then Pair a Device.'),
    field('Code', code), field('Name of this device', name), wrong, button)
}

// ---- Starting ----

$('add').addEventListener('click', () => addScreen())
$('note').addEventListener('click', () => outbox().length ? go({ at: 'waiting' }) : show())
$('back').addEventListener('click', () => {
  // Up to what it is in, which is where it was opened from unless the app started here.
  const isInMore = place.view && home?.views.some(v => v.id === place.view && !v.isShown)
  go(place.from === 'review' ? { at: 'review' } : place.project && place.file ? { file: place.file } : isInMore ? { at: 'more' } : { at: 'lists' })
})
$('sheet').addEventListener('close', () => {
  // Shown again already, in another place.
  if ($('sheet').open) return
  document.body.classList.remove('docked')
  opened += 1
  pick(null)
  document.body.append(toastBox)
  openRow = null
  if (isOutdated) return location.reload()
  reload()
})
const isOutside = e => { const box = $('sheet').getBoundingClientRect(); return e.clientX < box.left || e.clientX > box.right || e.clientY < box.top || e.clientY > box.bottom }
$('sheet').addEventListener('click', e => { if (e.target === $('sheet') && !isDocked() && isOutside(e)) closeSheet() })
addEventListener('keydown', e => { if (e.key === 'Escape' && isDocked()) closeSheet() })
for (const size of [isWide, hasPanel]) size.addEventListener('change', () => {
  if ($('sheet').open) showSheet($('sheet').className)
  if (key) show(true)
})
addEventListener('hashchange', () => { closeSheet(); show() })
const isIdle = () => key && document.visibilityState === 'visible' && (!$('sheet').open || isDocked())
document.addEventListener('visibilitychange', () => {
  if (isIdle()) reload()
  if (document.visibilityState === 'visible') navigator.serviceWorker?.getRegistration().then(r => r?.update()).catch(() => {})
})
addEventListener('online', () => { if (isIdle()) reload() })
setInterval(() => { if (isIdle()) reload() }, 30000)

// The page itself is kept too, by worker.js, where the address allows it. A new version from the Mac takes over when nothing is being edited.
let isOutdated = false
if (navigator.serviceWorker) {
  const hadWorker = Boolean(navigator.serviceWorker.controller)
  navigator.serviceWorker.addEventListener('controllerchange', () => {
    if (!hadWorker) return
    if ($('sheet').open) isOutdated = true; else location.reload()
  })
  navigator.serviceWorker.register('worker.js', { updateViaCache: 'none' }).catch(() => {})
}
show()

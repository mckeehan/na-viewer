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

// { at, home, views: { id: list }, files: { path: list }, forecast }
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
const mac = { home: () => api('home'), forecast: () => api('forecast'), list: where => api('list?' + new URLSearchParams(where)) }

const orMissing = found => { if (!found) throw new Problem('This hasn’t been kept on this phone, and your Mac can’t be reached.', 0); return found }
const copy = {
  home: async () => orMissing(kept?.home),
  forecast: async () => orMissing(kept?.forecast),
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
    if (!$('sheet').open) reload()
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
  node.append(...children.flat().filter(c => c !== null && c !== undefined && c !== false))
  return node
}

// Puts these in place of what a node has, leaving out what doesn't apply.
const fill = (node, ...children) => node.replaceChildren(...children.flat().filter(c => c || c === 0))

const toastBox = $('toast')
let toastTimer
function toast(text, action, isBad) {
  clearTimeout(toastTimer)
  const box = toastBox
  // A dialog covers everything outside it.
  ;($('sheet').open ? $('sheet') : document.body).append(box)
  box.className = isBad ? 'bad' : ''
  fill(box, el('span', {}, text), action ? el('button', { onclick: () => { box.hidden = true; action.run() } }, action.title) : '')
  box.hidden = false
  toastTimer = setTimeout(() => { box.hidden = true }, isBad ? 8000 : 6000)
}
const fail = e => toast(e.message, null, true)

// ---- Screens, named by the part of the address after # ----

let home = null
let place = {}
let turn = 0

const go = where => { location.hash = '#' + new URLSearchParams(where) }
const here = () => Object.fromEntries(new URLSearchParams(location.hash.slice(1)))

let drawn = ''

async function show(isQuiet) {
  const mine = ++turn
  await keptReady
  if (mine !== turn) return
  place = here()
  drawNote()
  if (!key) return showPairing()
  $('tabs').hidden = $('add').hidden = false
  $('back').hidden = !(place.view || place.file || place.at === 'waiting' || place.at === 'more') || isTab(place)
  if (!isQuiet) { window.scrollTo(0, 0); drawn = '' }

  const draw = async source => {
    // What the screen is made from, to leave it alone when nothing in it changed.
    const seen = []
    const noting = Object.fromEntries(Object.entries(source).map(([name, ask]) => [name, async where => { const got = await ask(where); seen.push(got); return got }]))
    if (place.at || place.view) home = home || await noting.home()
    const screen = { search: searchScreen, forecast: forecastScreen, waiting: waitingScreen, more: moreScreen }[place.at] || (place.view || place.file ? listScreen : homeScreen)
    const [title, content] = await screen(noting, isQuiet)
    // Another screen may have been chosen while this one loaded.
    if (mine !== turn) return
    const now = JSON.stringify([location.hash, seen, place.at === 'waiting' && outbox(), new Date().toDateString()])
    if (!content || now === drawn) return
    drawn = now
    $('title').textContent = title
    fill($('main'), ...[content].flat())
    drawTabs()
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

function drawTabs() {
  const today = todayView()
  const tabs = [['Lists', {}, (!place.at || place.at === 'more') && !isTab(place)], today && ['Today', { view: today.id }, isTab(place)], ['Forecast', { at: 'forecast' }, place.at === 'forecast'], ['Search', { at: 'search' }, place.at === 'search']]
  fill($('tabs'), ...tabs.filter(Boolean).map(([title, where, isHere]) => el('button', { 'aria-current': isHere && 'page', onclick: () => go(where) }, title)))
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
  const draw = (...content) => openSheet(el('div', { class: 'bar' }, el('span', {}, ''), el('b', {}, 'iPhone Shortcut'), el('button', { onclick: closeSheet }, 'Done')), ...content)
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

async function listScreen(from) {
  // A file's projects have counts of their own to keep current.
  const [list] = await Promise.all([from.list(place), place.file ? from.home().then(h => { home = h }) : null])
  const file = home.files.find(f => f.file === place.file)
  const projects = file && !place.project ? file.projects : []
  return [list.title, [
    ...sections(list, !place.file, list.empty),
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
const dayTitle = ({ day, title }) => day ? nearDays[daysTo(day)] || new Date(day + 'T12:00').toLocaleDateString([], { weekday: 'long' }) : title
function current(when) {
  if (!when) return when
  const days = daysTo(when.text), date = new Date(when.text.slice(0, 10) + 'T' + (when.text.slice(11) || '12:00'))
  const day = nearDays[days] || date.toLocaleDateString([], days > 1 && days < 7 ? { weekday: 'long' } : { month: 'short', day: 'numeric', year: date.getFullYear() === new Date().getFullYear() ? undefined : 'numeric' })
  return { text: when.text, label: day + (when.text.length > 10 ? ' ' + date.toLocaleTimeString([], { timeStyle: 'short' }) : ''), isPast: when.text.length > 10 ? date < new Date() : days < 0 }
}

async function forecastScreen(from) {
  const found = await from.forecast()
  const nodes = found.days.flatMap(day => [
    el('h2', { class: day.date ? '' : 'late' }, dayTitle(day), day.date && el('small', {}, day.date)),
    el('div', { class: 'card' }, day.items.map(e => row(e.item, 0, (e.reason === 'available' ? 'Available · ' : '') + e.item.project.split(':').join(' › ')))),
  ])
  if (!nodes.length) nodes.push(el('p', { class: 'empty' }, 'Nothing is due in the next four weeks.'))
  if (found.later) nodes.push(el('p', { class: 'empty' }, found.later === 1 ? '1 more item is due after that.' : `${found.later} more items are due after that.`))
  return ['Forecast', nodes]
}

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
      const list = await mac.list({ q: text }).catch(e => { if (e.status) throw e; return copy.list({ q: text }) })
      nodes = sections(list, true, list.empty)
    } catch (e) { nodes = [el('p', { class: 'empty' }, e.message)] }
  }
  drawNote()
  if (mine === searches) { const box = $('found'); if (box) fill(box, nodes) }
}

// ---- Items ----

const stateNames = { open: 'Not started', started: 'In progress', waiting: 'Waiting', maybe: 'Maybe', done: 'Done', cancelled: 'Cancelled' }
const signs = { waiting: '‖', maybe: '?', done: '✓', cancelled: '×' }

function row(item, depth, where) {
  item = { ...item, due: current(item.due), deferred: current(item.deferred) }
  const isClosed = item.state === 'done' || item.state === 'cancelled'
  const urgency = isClosed ? '' : item.due?.isPast ? ' late' : item.isFlagged || item.due?.label.startsWith('Today') ? ' soon' : ''
  const marks = [
    item.due && el('span', { class: urgency.trim() }, 'Due ' + item.due.label),
    item.deferred && !isClosed && el('span', {}, 'From ' + item.deferred.label),
    item.isToday && el('span', {}, '★ Today'), item.isFlagged && el('span', { class: 'soon' }, '⚑ Flagged'),
    item.priority && el('span', {}, 'Priority ' + item.priority),
    item.tags.map(t => el('span', {}, '@' + t.name + (t.value ? `(${t.value})` : ''))),
    item.note && el('span', {}, 'Note'), where && el('span', {}, where),
  ].flat().filter(Boolean)
  return el('div', { class: 'item ' + item.state + urgency + (item.isWaiting && !isClosed ? ' asleep' : '') + (depth ? ' in' + Math.min(depth, 3) : '') },
    item.type === 'task'
      ? el('button', { class: 'check', 'aria-label': (isClosed ? 'Reopen ' : 'Finish ') + item.title, onclick: e => tick(item, e.currentTarget) }, el('i', {}, signs[item.state] || ''))
      : el('span', { class: 'check' }),
    el('button', { class: 'open-item', onclick: () => details(item) }, el('div', { class: 'words' }, item.title || '(no title)'), marks.length ? el('div', { class: 'marks' }, marks) : ''))
}

async function tick(item, button) {
  button.disabled = true
  try { said(await change(item, { state: item.state === 'done' || item.state === 'cancelled' ? 'open' : 'done' })) } catch (e) { fail(e) }
  button.disabled = false
  reload()
}

const change = (item, what) => api('change', { file: item.file, line: item.line, text: item.text, ...what })

function said(done) {
  isStale = true
  if (!done.change) return
  toast(done.summary, { title: 'Undo', run: async () => {
    try { toast((await api('undo', { change: done.change })).summary) } catch (e) { fail(e) }
    closeSheet()
    reload()
  } })
}

// ---- Details ----

function openSheet(...content) {
  const sheet = $('sheet')
  // The message stays when the sheet is drawn again.
  fill(sheet, ...content, sheet.contains(toastBox) && toastBox)
  if (!sheet.open) sheet.showModal()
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

function dateField(title, when, set) {
  // A time of day stays when the day changes.
  const time = when?.text.slice(10) || ''
  const input = el('input', { type: 'date', 'aria-label': title + ' date', value: when?.text.slice(0, 10) || '', onchange: () => set(input.value && input.value + time) })
  return el('fieldset', {}, el('legend', {}, title, when && el('span', { class: 'hint' + (when.isPast && title === 'Due' ? ' bad-text' : '') }, when.label)), input,
    el('div', { class: 'row' }, chip('Today', undefined, () => set(isoDate(0) + time)), chip('Tomorrow', undefined, () => set(isoDate(1) + time)), chip('+1 week', undefined, () => set(isoDate(7) + time)), chip('None', undefined, () => set(''))))
}

// Adding to a file without an Inbox creates one; moving to it doesn't.
function projectChoices(file, chosen, isNew) {
  const paths = file?.projects.map(p => p.path) || []
  if (isNew && !paths.includes('Inbox')) paths.unshift('Inbox')
  if (chosen && !paths.includes(chosen)) paths.push(chosen)
  return paths.map(p => el('option', { value: p, selected: p === chosen }, p.split(':').join(' › ')))
}

async function details(first) {
  let item = first
  let queue = Promise.resolve()
  try { await needHome() } catch (e) { return fail(e) }

  // One at a time, each on the item as the one before left it.
  const save = what => { queue = queue.then(async () => {
    try {
      const done = await change(item, what)
      said(done)
      if (!done.item) { closeSheet(); return }
      item = done.item
      if (what.subtask) $('sheet').querySelector('#sub').value = ''
    } catch (e) {
      fail(new Problem('Not saved. ' + e.message))
      if (e.status === 409) { closeSheet(); return }
      // What was typed stays, to try again. A choice goes back to what it is.
      if (what.title ?? what.note ?? what.subtask) return
    }
    if (!$('sheet').open) reload()
    else if (!(document.activeElement?.matches('#sheet textarea, #sheet input:not([type=date])'))) draw()
  }) }

  function draw() {
    const top = $('sheet').open ? $('sheet').scrollTop : 0
    const isTask = item.type === 'task'
    const file = home.files.find(f => f.file === item.file)
    const title = el('textarea', { rows: 2, value: item.title, enterkeyhint: 'done', onchange: () => title.value.trim() ? save({ title: title.value }) : (title.value = item.title),
      onkeydown: e => { if (e.key === 'Enter') { e.preventDefault(); title.blur() } } })
    const note = el('textarea', { rows: 4, value: item.note, onchange: () => save({ note: note.value }) })
    const sub = el('input', { id: 'sub', placeholder: 'Add a subtask', 'aria-label': 'Add a subtask', enterkeyhint: 'done', onchange: () => { if (sub.value.trim()) save({ subtask: sub.value }) } })
    const pick = (name, choices, now) => { const s = el('select', { onchange: () => save({ [name]: s.value }) }, choices); if (now !== undefined) s.value = now; return s }
    openSheet(
      el('div', { class: 'bar' }, el('small', {}, file?.name || ''), el('button', { onclick: closeSheet }, 'Done')),
      field('Title', title),
      isTask && field('Status', pick('state', Object.entries(stateNames).map(([value, name]) => el('option', { value }, name)), item.state)),
      isTask && el('div', { class: 'row' }, chip('Today', item.isToday, () => save({ isToday: !item.isToday })), chip('Flagged', item.isFlagged, () => save({ isFlagged: !item.isFlagged })), chip('Next', item.isNext, () => save({ isNext: !item.isNext }))),
      isTask && dateField('Due', item.due, due => save({ due })),
      isTask && dateField('Defer', item.deferred, date => save({ defer: date })),
      isTask && field('Priority', pick('priority', ['', '5', '4', '3', '2', '1'].map(p => el('option', { value: p }, p === '' ? 'None' : p === '5' ? '5 (highest)' : p)), item.priority || '')),
      isTask && field('Project', pick('project', projectChoices(file, item.project))),
      field('Note', note),
      isTask && field('Subtasks', sub),
      item.tags.length ? el('p', { class: 'hint' }, item.tags.map(t => '@' + t.name + (t.value ? `(${t.value})` : '')).join('  ')) : '')
    $('sheet').scrollTop = top
  }
  draw()
}

// ---- Adding ----

// With an entry, changes one that is waiting to be sent.
async function addScreen(entry) {
  // Fresh, so that new projects are there; the last known ones will do.
  try { if (isReached || !home) home = await api('home', undefined, 4) } catch (e) { drawNote(); try { await needHome() } catch { return fail(e) } }
  if (!home.files.length) return toast('na doesn’t know any todo files yet.', null, true)
  const last = home.files.find(f => f.file === (entry?.file || place.file || store.get('file'))) || home.files[0]
  let due = entry?.due || '', isToday = entry?.isToday || false, isFlagged = entry?.isFlagged || false
  const text = el('textarea', { rows: 3, placeholder: 'What needs doing? Tags work too.', 'aria-label': 'New action', value: entry?.text })
  const file = el('select', { onchange: () => fill(project, ...projectChoices(home.files.find(f => f.file === file.value), undefined, true)) }, home.files.map(f => el('option', { value: f.file, selected: f === last }, f.name)))
  const known = path => last.projects.find(p => p.path === path)?.path
  const project = el('select', {}, projectChoices(last, entry ? known(entry.project) : place.file ? place.project : last.file === store.get('file') ? known(store.get('project')) : undefined, true))
  const date = el('div'), marks = el('div', { class: 'row' }), wrong = el('p', { class: 'bad-text', role: 'alert' }, entry?.problem || '')
  const draw = () => {
    fill(date, dateField('Due', due ? { text: due, label: '' } : null, d => { due = d; draw() }))
    fill(marks, chip('Today', isToday, () => { isToday = !isToday; draw() }), chip('Flagged', isFlagged, () => { isFlagged = !isFlagged; draw() }))
  }
  const button = el('button', { class: 'main', onclick: async () => {
    if (!text.value.trim()) return text.focus()
    button.disabled = true
    const added = { id: newID(), file: file.value, fileName: home.files.find(f => f.file === file.value)?.name, text: text.value, project: project.value === 'Inbox' ? '' : project.value, due, isToday, isFlagged }
    store.set('file', file.value)
    store.set('project', project.value)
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
    text, marks, field('Todo file', file), field('Project', project), date, wrong, button)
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
  const isPhone = /iPhone|iPad|Android/.test(navigator.userAgent)
  const code = el('input', { id: 'code', maxlength: 9, autocapitalize: 'characters', autocomplete: 'off', autocorrect: 'off', spellcheck: 'false', 'aria-label': 'Code' })
  const name = el('input', { value: /iPhone/.test(navigator.userAgent) ? 'iPhone' : /iPad/.test(navigator.userAgent) ? 'iPad' : /Android/.test(navigator.userAgent) ? 'Android phone' : 'Browser', maxlength: 40 })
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
  go(place.project && place.file ? { file: place.file } : isInMore ? { at: 'more' } : {})
})
$('sheet').addEventListener('close', () => {
  document.body.append(toastBox)
  if (isOutdated) return location.reload()
  reload()
})
$('sheet').addEventListener('click', e => { if (e.target === $('sheet') && e.offsetY < 0) closeSheet() })
addEventListener('hashchange', () => { closeSheet(); show() })
const isIdle = () => key && document.visibilityState === 'visible' && !$('sheet').open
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

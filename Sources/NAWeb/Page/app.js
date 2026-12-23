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

async function api(path, body) {
  const stop = new AbortController()
  const timer = setTimeout(() => stop.abort(), 25000)
  try {
    const headers = {}
    if (key) headers.Authorization = 'Bearer ' + key
    if (body) headers['Content-Type'] = 'application/json'
    const answer = await fetch('api/' + path, { method: body ? 'POST' : 'GET', headers, body: body && JSON.stringify(body), signal: stop.signal, cache: 'no-store' })
    const data = await answer.json().catch(() => null)
    if (!answer.ok || !data) throw new Problem(data?.error || 'Your Mac can’t be reached.', data ? answer.status : 0)
    return data
  } catch (e) {
    if (e instanceof Problem) {
      if (e.status === 401 && key) { key = null; store.set('key', null); closeSheet(); show() }
      throw e
    }
    throw new Problem('Your Mac can’t be reached. It has to be awake, with NA Viewer open.', 0)
  } finally { clearTimeout(timer) }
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

async function show(isQuiet) {
  const mine = ++turn
  place = here()
  if (!key) return showPairing()
  $('tabs').hidden = $('add').hidden = false
  $('back').hidden = !(place.view || place.file) || isTab(place)
  drawTabs()
  if (!isQuiet) window.scrollTo(0, 0)
  try {
    if (place.at) await needHome()
    const [title, content] = await (place.at === 'search' ? searchScreen(isQuiet) : place.at === 'forecast' ? forecastScreen() : place.view || place.file ? listScreen() : homeScreen())
    // Another screen may have been chosen while this one loaded.
    if (mine !== turn || !content) return
    $('title').textContent = title
    fill($('main'), ...[content].flat())
    drawTabs()
  } catch (e) {
    if (mine !== turn || !key) return
    if (isQuiet) return
    $('title').textContent = 'NA Viewer'
    fill($('main'), el('div', { class: 'empty' }, el('p', {}, e.message), el('button', { class: 'main', onclick: () => show() }, 'Try Again')))
  }
}
const reload = () => show(true)

const todayView = () => home?.views.find(v => v.id === 'today' || v.title === 'Today')
const isTab = p => Boolean(p.view && !p.file && p.view === todayView()?.id)

function drawTabs() {
  const today = todayView()
  const tabs = [['Lists', {}, !place.at && !isTab(place)], today && ['Today', { view: today.id }, isTab(place)], ['Forecast', { at: 'forecast' }, place.at === 'forecast'], ['Search', { at: 'search' }, place.at === 'search']]
  fill($('tabs'), ...tabs.filter(Boolean).map(([title, where, isHere]) => el('button', { 'aria-current': isHere && 'page', onclick: () => go(where) }, title)))
}

const link = (title, count, where, { small, color, depth } = {}) => el('button', { class: 'link' + (depth ? ' in' + Math.min(depth, 3) : ''), onclick: () => go(where) },
  color && el('i', { class: 'dot ' + color }), el('span', {}, title, small && el('small', {}, small)), el('span', { class: 'count' }, count ? String(count) : ''))

async function homeScreen() {
  home = await api('home')
  const views = [...home.views.filter(v => v.isShown), ...home.views.filter(v => !v.isShown)]
  return ['Lists', [
    el('div', { class: 'card' }, views.map(v => link(v.title, v.count, { view: v.id }, { color: v.color }))),
    home.files.length ? el('h2', {}, 'Todo Files') : el('p', { class: 'empty' }, 'na doesn’t know any todo files yet.'),
    el('div', { class: 'card' }, home.files.map(f => link(f.name, f.count, { file: f.file }))),
  ]]
}

async function needHome() { if (!home) home = await api('home') }

async function listScreen() {
  // A file's projects have counts of their own to keep current.
  const [list] = await Promise.all([api('list?' + new URLSearchParams(place)), place.file ? api('home').then(h => { home = h }) : needHome()])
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

async function forecastScreen() {
  const found = await api('forecast')
  const nodes = found.days.flatMap(day => [
    el('h2', { class: day.date ? '' : 'late' }, day.title, day.date && el('small', {}, day.date)),
    el('div', { class: 'card' }, day.items.map(e => row(e.item, 0, (e.reason === 'available' ? 'Available · ' : '') + e.item.project.split(':').join(' › ')))),
  ])
  if (!nodes.length) nodes.push(el('p', { class: 'empty' }, 'Nothing is due in the next four weeks.'))
  if (found.later) nodes.push(el('p', { class: 'empty' }, found.later === 1 ? '1 more item is due after that.' : `${found.later} more items are due after that.`))
  return ['Forecast', nodes]
}

let searchTimer
async function searchScreen(isQuiet) {
  const field = $('q')
  if (isQuiet && field) { await search(field.value); return ['Search', null] }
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
      const list = await api('list?' + new URLSearchParams({ q: text }))
      nodes = sections(list, true, list.empty)
    } catch (e) { nodes = [el('p', { class: 'empty' }, e.message)] }
  }
  if (mine === searches) { const box = $('found'); if (box) fill(box, nodes) }
}

// ---- Items ----

const stateNames = { open: 'Not started', started: 'In progress', waiting: 'Waiting', maybe: 'Maybe', done: 'Done', cancelled: 'Cancelled' }
const signs = { waiting: '‖', maybe: '?', done: '✓', cancelled: '×' }

function row(item, depth, where) {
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
    } catch (e) {
      fail(e)
      if (e.status === 409) { closeSheet(); return }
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
    const sub = el('input', { placeholder: 'Add a subtask', 'aria-label': 'Add a subtask', enterkeyhint: 'done', onchange: () => { if (sub.value.trim()) save({ subtask: sub.value }); sub.value = '' } })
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

async function addScreen() {
  // Fresh, so that new projects are there; the last known ones will do.
  try { home = await api('home') } catch (e) { if (!home) return fail(e) }
  if (!home.files.length) return toast('na doesn’t know any todo files yet.', null, true)
  const last = home.files.find(f => f.file === (place.file || store.get('file'))) || home.files[0]
  let due = '', isToday = false, isFlagged = false
  const text = el('textarea', { rows: 3, placeholder: 'What needs doing? Tags work too.', 'aria-label': 'New action' })
  const file = el('select', { onchange: () => fill(project, ...projectChoices(home.files.find(f => f.file === file.value), undefined, true)) }, home.files.map(f => el('option', { value: f.file, selected: f === last }, f.name)))
  const project = el('select', {}, projectChoices(last, place.file ? place.project : last.file === store.get('file') ? last.projects.find(p => p.path === store.get('project'))?.path : undefined, true))
  const date = el('div'), marks = el('div', { class: 'row' }), wrong = el('p', { class: 'bad-text', role: 'alert' })
  const draw = () => {
    fill(date, dateField('Due', due ? { text: due, label: '' } : null, d => { due = d; draw() }))
    fill(marks, chip('Today', isToday, () => { isToday = !isToday; draw() }), chip('Flagged', isFlagged, () => { isFlagged = !isFlagged; draw() }))
  }
  const button = el('button', { class: 'main', onclick: async () => {
    if (!text.value.trim()) return text.focus()
    button.disabled = true
    try {
      const done = await api('add', { file: file.value, text: text.value, project: project.value === 'Inbox' ? '' : project.value, due, isToday, isFlagged })
      store.set('file', file.value)
      store.set('project', project.value)
      closeSheet()
      said(done)
      reload()
    } catch (e) { wrong.textContent = e.message; button.disabled = false }
  } }, 'Add')
  draw()
  openSheet(el('div', { class: 'bar' }, el('button', { onclick: closeSheet }, 'Cancel'), el('b', {}, 'New Action'), el('span', {}, '')),
    text, marks, field('Todo file', file), field('Project', project), date, wrong, button)
  text.focus()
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
      show()
    } catch (e) { wrong.textContent = e.message; button.disabled = false }
  } }, 'Pair')
  fill($('main'), 
    isPhone && !isInstalled && el('p', {}, el('b', {}, 'Add this page to your Home Screen first. '), 'The installed app keeps its own key, so pair it there.'),
    el('p', { class: 'hint' }, 'On your Mac, open NA Viewer’s settings, choose Phone, then Pair a Device.'),
    field('Code', code), field('Name of this device', name), wrong, button)
}

// ---- Starting ----

$('add').addEventListener('click', addScreen)
$('back').addEventListener('click', () => {
  // Up to what it is in, which is where it was opened from unless the app started here.
  go(place.project && place.file ? { file: place.file } : {})
})
$('sheet').addEventListener('close', () => {
  document.body.append(toastBox)
  reload()
})
$('sheet').addEventListener('click', e => { if (e.target === $('sheet') && e.offsetY < 0) closeSheet() })
addEventListener('hashchange', () => { closeSheet(); show() })
const isIdle = () => key && document.visibilityState === 'visible' && !$('sheet').open
document.addEventListener('visibilitychange', () => { if (isIdle()) reload() })
setInterval(() => { if (isIdle()) reload() }, 30000)
show()

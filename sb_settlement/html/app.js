const $ = id => document.getElementById(id)
const esc = s => String(s ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]))
const res = typeof GetParentResourceName === 'function' ? GetParentResourceName() : 'sb_settlement'
const post = (name, data = {}) => fetch(`https://${res}/${name}`, { method: 'POST', body: JSON.stringify(data) }).catch(() => {})
let book = null, tab = 'flag'
const hideAll = () => ['book', 'ledger', 'piece'].forEach(i => $(i).classList.add('hidden'))
const close = () => { hideAll(); post('close') }
const list = v => Array.isArray(v) ? v : []

const costHtml = (cost, free) => list(cost).map(c => {
  const short = c.have !== undefined && c.have !== null
  return `<span class="${short && !free ? (c.have >= c.n ? 'got' : 'no') : ''}">${c.n} ${esc(c.label)}${short && !free ? ` (${c.have})` : ''}</span>`
}).join('') || '<span>free</span>'

function drawBook () {
  $('free').classList.toggle('hidden', !book.free)
  const cats = list(book.categories).filter(c => list(c.pieces).length)
  if (!cats.some(c => c.key === tab)) tab = cats[0].key
  $('tabs').innerHTML = cats.map(c => `<button data-tab="${c.key}" class="${c.key === tab ? 'on' : ''}">${esc(c.label)}</button>`).join('')
  $('cards').innerHTML = cats.find(c => c.key === tab).pieces.map(p => {
    const poor = !book.free && list(p.cost).some(c => c.have < c.n)
    return `<div class="card ${poor ? 'poor' : ''}" data-build="${p.key}"><div class="pic" ${p.picture ? `style="background-image:url(img/${p.picture}.png)"` : ''}>${p.picture ? '' : 'from the mail-order catalog'}</div>
      <b>${esc(p.label)}</b><div class="cost">${costHtml(p.cost, book.free)}</div></div>`
  }).join('')
}

const bar = (h, m) => { const k = Math.max(0, Math.min(100, h / m * 100)); return `<div class="bar"><i class="${k < 35 ? 'low' : ''}" style="width:${k}%"></i></div>` }
function lasts (u) {
  if (u.pieces === 0) return '<small>nothing built of it</small>'
  if (u.hours === undefined || u.hours === null) return '<small>no upkeep</small>'
  if (u.have === 0) return '<span class="low">run out!</span>'
  return u.hours < 48 ? `<span class="${u.hours < 12 ? 'low' : ''}">lasts ${Math.floor(u.hours)} hours</span>` : `lasts ${Math.floor(u.hours / 24)} days`
}
function drawClaim (d) {
  const b = (act, label, extra = '', cls = '') => `<button class="${cls}" data-act="${act}" data-id="${d.id}" ${extra}>${label}</button>`
  $('ledger').innerHTML = `<header><h1>Settlement Ledger</h1></header>
    ${d.message ? `<div class="msg">${esc(d.message)}</div>` : ''}
    <h2>The Claim</h2>
    <div class="row"><span>Flag: ${d.health} / ${d.max}</span><span>Land: ${Math.floor(d.radius)} metres around</span><span>${d.total} / ${d.limit} pieces</span></div>${bar(d.health, d.max)}
    ${d.peace > 0 ? `<small>Under the law's protection for ${d.peace} more minutes: nobody can raid it.</small>` : ''}
    <h2>Upkeep</h2>
    ${d.infinite || !d.upkeepOn ? '<p>This claim needs no upkeep.</p>' : list(d.upkeep).map(u => `<div class="row"><span><b>${esc(u.item)}</b> <small>${u.pieces} pieces, ${+u.daily.toFixed(1)} a day</small></span><span>${u.have} in store</span><span>${lasts(u)}</span></div>`).join('') + '<small>Keep wood, hard wood and rock in the supplies, or the settlement falls into ruin.</small>'}
    ${d.raiding ? `<h2>Raiding</h2>
    <div class="row"><span>${d.raids ? '<b>Takes part.</b> Others who raid can break in here, and your people can raid them.' : '<b>Takes no part.</b> Nobody can harm this settlement or pick its locks, and its people cannot raid others.'}</span>
      ${!d.owner ? '' : !d.raids ? b('raidsIn', 'Join raiding', '', 'bad') : d.lockedFor > 0 ? `<small>Can leave in ${d.lockedFor > 90 ? Math.ceil(d.lockedFor / 60) + ' hours' : d.lockedFor + ' minutes'}</small>` : b('raidsOut', 'Leave raiding')}</div>
    ${d.owner && !d.raids ? `<small>Once you join, the settlement stays in for at least ${d.stayIn} hours.</small>` : ''}` : ''}
    <h2>People</h2>
    ${list(d.people).map(p => `<div class="row"><span>${esc(p.name)}</span>${d.owner ? b('drop', 'Send away', `data-who="${p.id}"`, 'bad') : +p.id === +d.me ? b('drop', 'Move out', `data-who="${p.id}" data-self="1"`, 'bad') : ''}</div>`).join('') || '<p><small>Nobody but the owner.</small></p>'}
    ${list(d.around).map(p => `<div class="row"><span>${esc(p.name)} <small>stands nearby</small></span>${b('person', 'Let them live here', `data-who="${p.id}"`)}</div>`).join('')}
    ${d.owner ? '<small>To add someone, have them stand near the flag.</small>' : ''}
    <div class="acts">${d.infinite ? '' : b('supplies', 'Open the supplies')}${b('repairAll', `Mend everything (${d.damaged} damaged)`)}${d.owner ? b('moveFlag', 'Move the flag') + b('removeFlag', 'Take the flag down', '', 'bad') : ''}<button data-close>Close</button></div>`
}
function drawPiece (d) {
  $('piece').innerHTML = `<header><h1>${esc(d.label)}</h1></header>${bar(d.health, d.max)}<small>Condition: ${d.health} / ${d.max}</small>${d.note ? `<p><small>${esc(d.note)}</small></p>` : ''}
    ${list(d.options).map(o => `<button class="${o.danger ? 'bad' : ''}" data-act="${o.act}" data-key="${d.key}">${esc(o.label)}${o.cost ? `<em>${list(o.cost).map(c => `${c.n} ${esc(c.label)}`).join(', ')}</em>` : ''}</button>`).join('')}
    <button data-close>Never mind</button>`
}
function drawHint (d) {
  if (!d.label) return $('hint').classList.add('hidden')
  const k = (key, t) => t ? `<kbd>${key}</kbd>${t}` : ''
  $('hint').innerHTML = `<b>${esc(d.label)}</b> ${d.note ? `<span class="warn">&mdash; ${esc(d.note)}</span>` : d.snapped ? '<span class="ok">&mdash; fits here</span>' : ''}
    <div>${k('E', d.moving ? 'set down' : 'build')}${k('Backspace', d.moving ? 'cancel' : 'done')}${d.moving ? '' : k('G', 'the book')}${k('R', d.turn.toLowerCase())}${k('Wheel', 'turn')}${d.pen ? '' : k('Shift+Wheel', 'height')}${d.low ? k('Q', d.low.toLowerCase()) : ''}</div>
    <div>${d.pen ? k('Left / Right', 'turn slowly') + 'Look where the gate should be' : k('Arrows', 'slide') + k('Shift+Arrows', 'turn / height slowly') + k('Ctrl', 'finer') + k('Tab', `snapping ${d.snap ? 'on' : 'off'}`)}</div>`
  $('hint').classList.remove('hidden')
}

window.addEventListener('message', ({ data: d }) => {
  if (d.action === 'hint') return drawHint(d)
  hideAll()
  if (d.action === 'book') { book = d; drawBook(); $('book').classList.remove('hidden') }
  if (d.action === 'claim') { drawClaim(d); $('ledger').classList.remove('hidden') }
  if (d.action === 'piece') { drawPiece(d); $('piece').classList.remove('hidden') }
})
let sure = null
document.addEventListener('click', e => {
  const t = e.target.closest('[data-tab],[data-build],[data-act],[data-close]')
  if (!t) return
  const s = t.dataset
  if ('close' in s) return close()
  if (s.tab) { tab = s.tab; return drawBook() }
  if (s.build) { hideAll(); return post('build', { key: s.build }) }
  if (t.classList.contains('bad') && sure !== t) {            // ask once more before anything that cannot be undone
    sure = t; t.textContent = 'Sure? Press again'
    return
  }
  sure = null
  const data = { act: s.act }
  if (s.key) data.key = s.key
  if (s.id) data.id = +s.id
  if (s.who) data.who = +s.who
  if (!['person', 'drop', 'repairAll', 'raidsIn', 'raidsOut'].includes(s.act)) hideAll()
  if (s.self) { post('act', data); return close() }
  post('act', data)
})
document.addEventListener('keydown', e => { if (e.key === 'Escape' || e.key === 'Backspace') close() })

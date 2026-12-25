// The editor only ever runs in a current browser on the Mac, so modern JavaScript is fine here.
'use strict';
const $ = (selector) => document.querySelector(selector);
const admin = location.hash.slice(1) || sessionStorage.getItem('oldhand.admin') || '';
sessionStorage.setItem('oldhand.admin', admin);
history.replaceState(null, '', location.pathname);

const KINDS = { button: 'A button', clock: 'Clock', volume: 'Volume slider', micLevel: 'Microphone level slider', micMeter: 'Live microphone meter', nowPlaying: 'Now playing', player: 'Spotify player', battery: 'Batteries and AirPods', timer: 'Timer', pomodoro: 'Focus timer with breaks', stats: 'Mac stats', weather: 'Weather', calendar: 'Calendar, next meetings' };
const ACTION_GROUPS = {
  Sound: { playPause: 'Play or pause', next: 'Next track', previous: 'Previous track', volumeUp: 'Volume up', volumeDown: 'Volume down', setVolume: 'Set volume to',
    muteToggle: 'Mute speakers', micToggle: 'Mute microphone', soundOutput: 'Switch sound output' },
  'Open and close': { openApp: 'Open an app', quitApp: 'Quit an app', openFolder: 'Open a folder', openURL: 'Open a link', shortcut: 'Run a Shortcut', page: 'Go to a page' },
  Keyboard: { keys: 'Press a shortcut', typeText: 'Type some text' },
  'This Mac': { darkMode: 'Switch dark mode', focus: 'Focus (Do Not Disturb)', keepAwake: 'Keep the Mac awake', lock: 'Lock the Mac', sleep: 'Put the Mac to sleep', displayOff: 'Turn the screen off',
    brightnessUp: 'Screen brighter', brightnessDown: 'Screen dimmer', hideOthers: 'Hide other apps', screenshot: 'Snip to clipboard', screenshotFile: 'Screenshot to desktop' },
};
const ACTIONS = Object.assign({}, ...Object.values(ACTION_GROUPS));
// Ready-made buttons: name, icon, value. They fill in one of the actions above, so all of it stays editable.
const PRESETS = {
  'Mac extras': { action: 'openApp', items: [['Show all apps (F3)', 'grid', 'Mission Control'], ['Screen saver', 'star', 'ScreenSaverEngine'], ['Screenshot tools', 'camera', 'Screenshot']] },
  Editing: { action: 'keys', items: [['Copy', 'copy', 'cmd+c'], ['Paste', 'paste', 'cmd+v'], ['Cut', 'cut', 'cmd+x'], ['Undo', 'undo', 'cmd+z'], ['Redo', 'redo', 'cmd+shift+z'],
    ['Select all', 'text', 'cmd+a'], ['Save', 'save', 'cmd+s'], ['Find', 'search', 'cmd+f'], ['Print', 'print', 'cmd+p'], ['Emoji picker', 'smile', 'ctrl+cmd+space']] },
  'Browser tabs': { action: 'keys', items: [['New tab', 'plus', 'cmd+t'], ['Close tab', 'close', 'cmd+w'], ['Reopen tab', 'undo', 'cmd+shift+t'], ['Reload', 'reload', 'cmd+r'],
    ['Go back', 'left', 'cmd+['], ['Go forward', 'right', 'cmd+]'], ['Zoom in', 'plus', 'cmd+='], ['Zoom out', 'minus', 'cmd+-']] },
  Windows: { action: 'keys', items: [['Spotlight', 'search', 'cmd+space'], ['New window', 'window', 'cmd+n'], ['Full screen', 'expand', 'ctrl+cmd+f'], ['Minimize', 'minus', 'cmd+m'],
    ['Hide this app', 'hide', 'cmd+h'], ['Force quit menu', 'close', 'cmd+opt+esc']] },
};
const VALUES = {
  setVolume: ['Volume, 0 to 100', '30'], soundOutput: ['Output name (blank for the next one)', 'MacBook Pro Speakers'],
  quitApp: ['App name', 'Safari'], openFolder: ['Folder', '~/Downloads'],
  openApp: ['App name', 'Safari'], openURL: ['Link', 'https://example.com'], keys: ['Shortcut', 'cmd+shift+4'], typeText: ['Text to type', ''],
  shortcut: ['Shortcut name', 'As named in the Shortcuts app'], page: ['Page', ''], clock: ['Time zone (blank for this Mac)', 'Europe/Paris'],
  timer: ['Minutes', '5'], pomodoro: ['Minutes of focus', '25'], weather: ['City, state', 'Chicago, IL'], calendar: ['Calendars to show (blank for all)', 'Work, Home'],
};
// Each vendor's own Mac defaults. Meet lives in a browser tab, so there is no app to bring forward.
const MEETINGS = {
  Zoom: { app: 'us.zoom.xos', keys: { mic: 'cmd+shift+a', video: 'cmd+shift+v', share: 'cmd+shift+s', hand: 'opt+y' } },
  Teams: { app: 'com.microsoft.teams2', keys: { mic: 'cmd+shift+m', video: 'cmd+shift+o', hand: 'cmd+shift+k', leave: 'cmd+shift+h' } },
  Meet: { keys: { mic: 'cmd+d', video: 'cmd+e', hand: 'ctrl+cmd+h' } },
  'Slack huddle': { app: 'com.tinyspeck.slackmacgap', keys: { mic: 'cmd+shift+space', leave: 'cmd+shift+h' } },
};
const MEETING_WORDS = { mic: 'mic', video: 'camera', share: 'share', hand: 'hand', leave: 'leave' };
const SUGGESTED = { playPause: 'play', next: 'next', previous: 'previous', volumeUp: 'speaker', volumeDown: 'speaker', muteToggle: 'speaker', micToggle: 'mic', openApp: 'app', openURL: 'link', keys: 'key', typeText: 'text', shortcut: 'bolt', darkMode: 'moon', focus: 'moon', keepAwake: 'cup', lock: 'lock', displayOff: 'screen', screenshot: 'camera', page: 'folder',
  setVolume: 'speaker', soundOutput: 'headphones', quitApp: 'app', openFolder: 'folder', hideOthers: 'hide', screenshotFile: 'camera', sleep: 'moon', brightnessUp: 'sun', brightnessDown: 'dim' };

let board, revision, devices = [], pageIndex = 0, picked = null, dirty = false;
const appIcons = {}, pictures = {};
const iconApp = (t) => (['openApp', 'quitApp'].includes(t.action) ? t.value : ['keys', 'openURL'].includes(t.action) ? t.app : '') || '';
function showIcon(element, t) {
  if (!['app', 'image'].includes(t.icon)) { drawIcon(element, t.icon); return; }
  const image = t.icon === 'image' ? pictures[t.image] : appIcons[iconApp(t)];
  if (image) element.replaceChildren(...(t.icon === 'app' && t.iconSize === 'full' ? ['back', 'front'] : ['']).map((className) => el('img', { className, src: image, alt: '' }))); else drawIcon(element, 'window');
}
let looking = null;
// Asked for a moment after typing stops. A name that matches nothing is remembered too, as an empty string.
function findIcons() {
  clearTimeout(looking);
  looking = setTimeout(async () => {
    const names = new Set(board.pages.flatMap((p) => p.tiles).filter((t) => t.icon === 'app').map(iconApp).filter((name) => name && !(name in appIcons)));
    const wanted = new Set(board.pages.flatMap((p) => p.tiles).filter((t) => t.icon === 'image' && t.image && !(t.image in pictures)).map((t) => t.image));
    if (!names.size && !wanted.size) return;
    await Promise.all([...wanted].map(async (image) => { try { pictures[image] = (await api('POST', '/api/admin/icon', { image })).image; } catch { pictures[image] = ''; } }));
    await Promise.all([...names].map(async (app) => { try { appIcons[app] = (await api('POST', '/api/admin/icon', { app })).image; } catch { appIcons[app] = ''; } }));
    draw();
  }, 300);
}
const page = () => board.pages[pageIndex];
const tile = () => page().tiles.find((t) => t.id === picked);
const newID = () => 't' + Array.from(crypto.getRandomValues(new Uint8Array(6)), (b) => b.toString(16).padStart(2, '0')).join('');

async function api(method, path, body) {
  const response = await fetch(path, { method, headers: { 'X-OldHand-Admin': admin, 'Content-Type': 'application/json', ...(method === 'PUT' && { 'X-OldHand-Revision': revision }) }, body: body && JSON.stringify(body) });
  const data = await response.json();
  if (!response.ok) throw new Error(data.error || 'Old Hand did not answer.');
  return data;
}
function el(tag, props = {}, ...children) { const e = Object.assign(document.createElement(tag), props); e.append(...children); return e; }
function say(text) { $('#status').textContent = text; }
function changed() { for (const t of board.pages.flatMap((p) => p.tiles)) if (t.icon !== 'image') delete t.image; dirty = true; $('#save').disabled = false; say('Not saved yet'); draw(); }

const fits = (t, x, y, w, h) => x >= 0 && y >= 0 && x + w <= page().cols && y + h <= page().rows &&
  !page().tiles.some((o) => o !== t && x < o.x + o.w && o.x < x + w && y < o.y + o.h && o.y < y + h);

function draw() {
  $('#tabs').replaceChildren(...board.pages.map((p, i) => el('button', { type: 'button', textContent: p.name || 'Untitled', className: i === pageIndex ? 'on' : '', onclick() { pageIndex = i; picked = null; draw(); fill(); } })),
    el('button', { type: 'button', textContent: 'Add page', onclick() { board.pages.push({ id: newID(), name: 'New page', cols: 6, rows: 4, tiles: [] }); pageIndex = board.pages.length - 1; picked = null; changed(); fill(); } }));
  const grid = $('#grid'), p = page();
  grid.style.gridTemplateColumns = `repeat(${p.cols}, minmax(0, 1fr))`;
  grid.style.gridTemplateRows = `repeat(${p.rows}, minmax(0, 1fr))`;
  const cells = [];
  for (let y = 0; y < p.rows; y++) for (let x = 0; x < p.cols; x++) {
    const free = fits(null, x, y, 1, 1);
    const cell = el('button', { type: 'button', className: 'empty', textContent: free ? '+' : '', tabIndex: free ? 0 : -1, onclick() { if (free) add(x, y); } });
    cell.setAttribute('aria-label', `Add a tile at column ${x + 1}, row ${y + 1}`);
    if (!free) cell.setAttribute('aria-hidden', 'true');
    cell.style.gridArea = `${y + 1} / ${x + 1}`;
    cells.push(cell);
  }
  for (const t of p.tiles) {
    const icon = el('span', { className: 'icon' });
    if (t.kind === 'button') showIcon(icon, t);
    const button = el('button', { type: 'button', draggable: true, className: `tile ${t.kind === 'button' ? '' : 'widget'} ${t.id === picked ? 'picked' : ''} ${t.kind === 'button' && t.icon && t.iconSize === 'full' ? 'full' : ''} ${t.iconSize === 'full' && ['app', 'image'].includes(t.icon) ? 'bleed' : ''}`, onclick() { picked = t.id; draw(); fill(); } }, icon, el('span', { textContent: t.label || KINDS[t.kind] }));
    button.style.gridArea = `${t.y + 1} / ${t.x + 1} / span ${t.h} / span ${t.w}`;
    button.ondragstart = (e) => {
      const box = button.getBoundingClientRect();
      e.dataTransfer.setData('text/plain', JSON.stringify({ id: t.id, dx: Math.floor((e.clientX - box.left) / box.width * t.w), dy: Math.floor((e.clientY - box.top) / box.height * t.h) }));
    };
    cells.push(button);
  }
  grid.replaceChildren(...cells);
  for (const name of ['name', 'cols', 'rows', 'apps']) { const input = $('#page-form').elements[name]; if (document.activeElement !== input) input.value = p[name] ?? ''; }
  $('#remove-page').disabled = board.pages.length === 1;
  findIcons();
}

$('#grid').ondragover = (e) => e.preventDefault();
$('#grid').ondrop = (e) => {
  e.preventDefault();
  let data; try { data = JSON.parse(e.dataTransfer.getData('text/plain')); } catch { return; }
  const t = page().tiles.find((o) => o.id === data?.id); if (!t) return;
  const box = $('#grid').getBoundingClientRect();
  const x = Math.floor((e.clientX - box.left - 8) / (box.width - 16) * page().cols) - data.dx, y = Math.floor((e.clientY - box.top - 8) / (box.height - 16) * page().rows) - data.dy;
  if (!fits(t, x, y, t.w, t.h)) { say('No room for it there'); return; }
  t.x = x; t.y = y; picked = t.id; changed(); fill();
};

// Shrunk here, so the Mac only ever stores a small PNG and the original stays where it is.
async function usePicture(t, file) {
  try {
    const source = await new Promise((done, fail) => { const r = new FileReader(); r.onload = () => done(r.result); r.onerror = fail; r.readAsDataURL(file); });
    const img = new Image(); img.src = source; await img.decode();
    const w = img.naturalWidth || 512, h = img.naturalHeight || 512;
    let png;
    for (const most of [512, 384, 256]) {
      const scale = Math.min(file.type === 'image/svg+xml' ? Infinity : 1, most / Math.max(w, h)), canvas = el('canvas', { width: Math.max(1, Math.round(w * scale)), height: Math.max(1, Math.round(h * scale)) });
      canvas.getContext('2d').drawImage(img, 0, 0, canvas.width, canvas.height);
      png = canvas.toDataURL('image/png'); if (png.length < 900000) break;
    }
    const { image } = await api('POST', '/api/admin/image', { png: png.split(',')[1] });
    pictures[image] = png; t.icon = 'image'; t.image = image; changed(); fill();
  } catch (error) { say(error.message && !/decode/i.test(error.message) ? error.message : 'That file is not an image this browser can read.'); }
}

function add(x, y) {
  const t = { id: newID(), x, y, w: 1, h: 1, kind: 'button', label: 'Play', icon: 'play', action: 'playPause' };
  page().tiles.push(t); picked = t.id; changed(); fill();
}

function fill() {
  const t = tile(), form = $('#tile-form'), f = form.elements;
  form.hidden = !t; $('#hint').hidden = !!t;
  if (!t) return;
  f.kind.value = t.kind; f.action.value = t.action || 'playPause'; f.label.value = t.label || ''; f.icon.value = t.icon || ''; f.file.value = ''; f.w.value = t.w; f.h.value = t.h;
  const button = t.kind === 'button', spec = VALUES[button ? t.action : t.kind], toPage = button && t.action === 'page';
  form.querySelectorAll('[data-for=action],[data-for=icon]').forEach((e) => { e.hidden = !button; });
  form.querySelector('[data-for=label]').hidden = ['nowPlaying', 'player', 'stats', 'battery', 'calendar'].includes(t.kind);
  f.iconSize.value = t.iconSize || '';
  const app = form.querySelector('[data-for=app]'); app.hidden = !(button && ['keys', 'openURL'].includes(t.action)); f.app.value = t.app || '';
  app.querySelector('span').textContent = t.action === 'openURL' ? 'Use the logo of this app (blank for none)' : 'In this app (blank for whichever is in front)';
  const can = button && t.action !== 'page', offSpec = VALUES[t.offAction];
  form.querySelector('[data-for=onoff]').hidden = !can; f.onoff.checked = !!t.offAction;
  $('#off').hidden = !(can && t.offAction); f.offAction.value = t.offAction || 'playPause'; f.offValue.value = t.offValue || ''; f.offApp.value = t.offApp || '';
  f.offValue.parentNode.hidden = !offSpec; f.offApp.parentNode.hidden = t.offAction !== 'keys';
  if (offSpec) { f.offValue.previousElementSibling.textContent = offSpec[0]; f.offValue.placeholder = offSpec[1]; }
  const value = form.querySelector('[data-for=value]'); value.hidden = !spec;
  if (spec) {
    value.querySelector('span').textContent = spec[0]; f.value.placeholder = spec[1]; f.value.value = t.value || '';
    f.value.hidden = toPage; f.target.hidden = !toPage;
    f.target.replaceChildren(...board.pages.map((p) => new Option(p.name, p.id))); if (toPage) f.target.value = t.value;
  }
}

function noOff(t) { delete t.offAction; delete t.offValue; delete t.offApp; }
$('#tile-form').oninput = (e) => {
  const t = tile(), { name, value } = e.target; if (!t) return;
  if (name === 'file') { if (e.target.files[0]) usePicture(t, e.target.files[0]); return; }
  // Both presses start out the same, which is right for anything that uses one shortcut to go on and off.
  if (name === 'onoff') { if (e.target.checked) { t.offAction = t.action; if (t.value) t.offValue = t.value; if (t.app) t.offApp = t.app; } else noOff(t); fill(); changed(); return; }
  if (name === 'action' && value.startsWith('meeting:')) {
    const [, service, what] = value.split(':'), { app, keys } = MEETINGS[service];
    Object.assign(t, { action: 'keys', value: keys[what], icon: what, label: `${service} ${MEETING_WORDS[what]}` });
    if (app) t.app = app; else delete t.app;
    fill(); changed(); return;
  }
  if (name === 'action' && value.startsWith('preset:')) {
    const [, group, index] = value.split(':'), [label, icon, preset] = PRESETS[group].items[index];
    Object.assign(t, { action: PRESETS[group].action, value: preset, icon, label: label.replace(' (F3)', '') }); delete t.app;
    fill(); changed(); return;
  }
  if (name === 'w' || name === 'h') {
    const size = Number(value), w = name === 'w' ? size : t.w, h = name === 'h' ? size : t.h;
    if (!Number.isInteger(size) || size < 1) return;
    if (!fits(t, t.x, t.y, w, h)) { say('No room to grow there'); fill(); return; }
    t[name] = size; changed(); return;
  }
  // Naming an app for a link is asking for its logo.
  if (name === 'app' && t.action === 'openURL') { t.icon = value ? 'app' : SUGGESTED.openURL; $('#tile-form').elements.icon.value = t.icon; }
  if (name === 'target') t.value = value; else if (value) t[name] = value; else delete t[name];
  if (name === 'offAction') { delete t.offValue; delete t.offApp; fill(); }
  if (name === 'kind' || (name === 'action' && value === 'page')) noOff(t);
  if (name === 'kind') { delete t.value; delete t.icon; delete t.label; delete t.action; delete t.app; delete t.iconSize; if (value === 'button') { t.action = 'playPause'; t.icon = 'play'; t.label = 'Play'; } fill(); }
  if (name === 'action') { delete t.value; delete t.app; t.icon = SUGGESTED[value]; t.label = ACTIONS[value]; if (value === 'page') t.value = board.pages[0].id; fill(); }
  if (name === 'kind') { const [w, h] = { player: [3, 2], battery: [2, 1], calendar: [2, 1], micLevel: [1, 2] }[value] || [t.w, t.h]; if (fits(t, t.x, t.y, w, h)) { t.w = w; t.h = h; fill(); } }
  changed();
};
$('#tile-form').onsubmit = $('#page-form').onsubmit = (e) => { e.preventDefault(); save(); };
$('#remove-tile').onclick = () => { page().tiles = page().tiles.filter((t) => t.id !== picked); picked = null; changed(); fill(); };
$('#remove-page').onclick = () => {
  if (page().tiles.length && !confirm(`Delete "${page().name}" and its ${page().tiles.length} tiles?`)) return;
  board.pages.splice(pageIndex, 1); pageIndex = 0; picked = null; changed(); fill();
};
$('#page-form').oninput = (e) => {
  const { name, value } = e.target;
  if (name === 'name') { page().name = value; changed(); return; }
  if (name === 'apps') { if (value.trim()) page().apps = value; else delete page().apps; changed(); return; }
  const size = Number(value); if (!Number.isInteger(size) || size < 1 || size > 12) return;
  if (page().tiles.some((t) => (name === 'cols' ? t.x + t.w : t.y + t.h) > size)) { say('A tile is in the way'); return; }
  page()[name] = size; changed();
};
$('#themes').onchange = (e) => { board.theme = e.target.value; changed(); };
// A widget, a button and a button that is on, drawn with the theme's real styles.
function themeSample(theme) {
  const button = (on) => el('button', { type: 'button', className: 'tile' + (on ? ' on' : ''), tabIndex: -1, textContent: 'A' });
  const sample = el('span', { className: 'sample ' + theme }, el('span', { className: 'tile' }, el('span', { className: 'fill' }), el('b', { textContent: '40' })), button(false), button(true));
  sample.setAttribute('aria-hidden', 'true');
  return el('label', {}, el('input', { type: 'radio', name: 'theme', value: theme, checked: theme === board.theme }), sample, theme[0].toUpperCase() + theme.slice(1));
}

async function save() {
  if (!dirty) return;
  $('#save').disabled = true;
  const sent = JSON.stringify(board);
  try {
    revision = (await api('PUT', '/api/admin/board', board)).revision;
    if (JSON.stringify(board) === sent) { dirty = false; say('Saved. Your pads will update in a second.'); } else $('#save').disabled = false;
  } catch (error) { $('#save').disabled = false; say(error.message); }
}
$('#save').onclick = save;
addEventListener('keydown', (e) => { if (e.metaKey && e.key === 's') { e.preventDefault(); save(); } });
addEventListener('beforeunload', (e) => { if (dirty) e.preventDefault(); });

function drawDevices() {
  $('#devices').replaceChildren(...(devices.length ? devices.map((d) => el('li', {}, el('span', { textContent: `${d.name}, ${new Date(d.pairedAt).toLocaleDateString()}` }),
    el('button', { type: 'button', textContent: 'Forget', async onclick() { try { await api('POST', '/api/admin/forget', { id: d.id }); devices = devices.filter((o) => o !== d); drawDevices(); } catch (error) { say(error.message); } } }))) :
    [el('li', { textContent: 'None yet. Choose Pair a Device in the menu bar.' })]));
}

(async () => {
  try {
    const data = await api('GET', '/api/admin/board');
    board = data.board; revision = data.revision; devices = data.devices;
    $('#themes').append(...data.themes.map(themeSample));
    const f = $('#tile-form').elements;
    f.kind.replaceChildren(...Object.entries(KINDS).map(([k, v]) => new Option(v, k))); f.action.replaceChildren(
      ...Object.entries(ACTION_GROUPS).map(([group, actions]) => el('optgroup', { label: group }, ...Object.entries(actions).map(([k, v]) => new Option(v, k)))),
      ...Object.entries(PRESETS).map(([group, { items }]) => el('optgroup', { label: group }, ...items.map(([label], i) => new Option(label, `preset:${group}:${i}`)))),
      ...Object.entries(MEETINGS).map(([service, { keys }]) => el('optgroup', { label: service }, ...Object.keys(keys).map((what) => new Option(MEETING_WORDS[what][0].toUpperCase() + MEETING_WORDS[what].slice(1), `meeting:${service}:${what}`)))));
    f.offAction.replaceChildren(...Object.entries(ACTIONS).filter(([k]) => k !== 'page').map(([k, v]) => new Option(v, k)));
    $('#icons').replaceChildren(...Object.keys(ICONS).map((name) => { const b = el('button', { type: 'button', title: name, onclick() { tile().icon = name; changed(); fill(); } }); b.setAttribute('aria-label', name); drawIcon(b, name); return b; }));
    $('#app').hidden = false; draw(); drawDevices();
  } catch (error) { $('#fatal').textContent = error.message; $('#fatal').hidden = false; }
})();

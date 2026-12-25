/* The pad. Plain ES5, XMLHttpRequest, no libraries: it has to run on Safari from 2015. */
(function () {
  'use strict';
  var boardEl = document.getElementById('board'), dots = document.getElementById('dots');
  var pairForm = document.getElementById('pair'), toastEl = document.getElementById('toast');
  var memory = {}, token = load('token'), board = null, revision = null, state = null;
  var page = 0, updaters = [], skew = 0, misses = 0, polling = null, toastTimer = null, swipe = null;
  var DAYS = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];
  var MONTHS = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];

  /* Private browsing on old Safari throws on every write, so fall back to memory. */
  function load(key) { try { return localStorage.getItem('oldhand.' + key); } catch (e) { return memory[key] || null; } }
  function save(key, value) {
    memory[key] = value;
    try { if (value === null) { localStorage.removeItem('oldhand.' + key); } else { localStorage.setItem('oldhand.' + key, value); } } catch (e) { /* memory has it */ }
  }

  function call(method, path, body, done) {
    var request = new XMLHttpRequest();
    request.open(method, path, true);
    request.timeout = 5000;
    if (token) { request.setRequestHeader('X-OldHand-Token', token); }
    if (body) { request.setRequestHeader('Content-Type', 'application/json'); }
    request.onreadystatechange = function () {
      if (request.readyState !== 4) { return; }
      var data = null;
      try { data = JSON.parse(request.responseText); } catch (e) { /* offline or not JSON */ }
      if (request.status === 401 && path !== '/api/pair') { unpair(); return; }
      done(request.status === 200 ? null : (data && data.error) || 'Your Mac is not answering.', data || {}, request.status);
    };
    request.send(body ? JSON.stringify(body) : null);
  }

  function toast(text) {
    toastEl.textContent = text;
    toastEl.className = 'show';
    clearTimeout(toastTimer);
    toastTimer = setTimeout(function () { toastEl.className = ''; }, 3500);
  }

  function make(tag, className, parent, text) {
    var element = document.createElement(tag);
    if (className) { element.className = className; }
    if (text !== undefined) { element.textContent = text; }
    if (parent) { parent.appendChild(element); }
    return element;
  }
  function setText(element, text) { if (element.textContent !== text) { element.textContent = text; } }
  function toggle(element, name, on) { if (element.classList.contains(name) !== !!on) { if (on) { element.classList.add(name); } else { element.classList.remove(name); } } }
  function two(n) { return (n < 10 ? '0' : '') + n; }
  function now() { return Date.now() + skew; }

  /* Pairing */
  function unpair() {
    token = null; save('token', null); board = null; revision = null;
    clearTimeout(polling);
    boardEl.hidden = dots.hidden = true; pairForm.hidden = false;
    document.body.className = 'bench';
  }
  function deviceName() {
    var agent = navigator.userAgent;
    return /iPad/.test(agent) ? 'iPad' : /iPhone/.test(agent) ? 'iPhone' : /Silk|Kindle/.test(agent) ? 'Kindle' :
      /Android/.test(agent) ? 'Android device' : /Macintosh/.test(agent) ? (navigator.maxTouchPoints > 1 ? 'iPad' : 'Mac browser') : 'Browser';
  }
  pairForm.onsubmit = function (event) {
    event.preventDefault();
    var input = document.getElementById('code'), error = document.getElementById('pair-error');
    call('POST', '/api/pair', { code: input.value.replace(/\D/g, ''), name: deviceName() }, function (problem, data) {
      if (problem) { error.textContent = problem; return; }
      error.textContent = ''; input.value = ''; input.blur();
      token = data.token; save('token', token);
      fetchBoard();
    });
  };

  /* Polling. The page asks once a second, and backs off while the Mac is away. */
  function fetchBoard() {
    call('GET', '/api/board', null, function (problem, data) {
      if (problem) { schedule(3000); return; }
      board = data.board; revision = data.revision; appIcons = {};
      page = Math.min(page, board.pages.length - 1);
      pairForm.hidden = true; boardEl.hidden = dots.hidden = false;
      document.body.className = board.theme;
      render(); poll();
    });
  }
  function schedule(delay) { clearTimeout(polling); polling = setTimeout(board ? poll : fetchBoard, delay); }
  function poll() {
    clearTimeout(polling);
    call('GET', '/api/state', null, function (problem, data) {
      if (problem) {
        misses += 1;
        if (misses > 2) { toggle(document.body, 'offline', true); }
        schedule(Math.min(1000 * misses, 8000));
        return;
      }
      misses = 0; toggle(document.body, 'offline', false);
      skew = data.time - Date.now(); state = data;
      if (data.revision !== revision) { fetchBoard(); return; }
      refresh(); schedule(1000);
    });
  }
  function refresh() { for (var i = 0; i < updaters.length; i++) { updaters[i](); } }

  function act(method, path, body) {
    call(method, path, body, function (problem) { if (problem) { toast(problem); } else { poll(); } });
  }

  /* Taps fire on touchend, because old Safari holds a click back for 300 ms. */
  function onTap(element, tap, hold) {
    var start = null, held = false, timer = null, lastTouch = 0;
    function down() { element.classList.add('pressed'); held = false; if (hold) { timer = setTimeout(function () { held = true; hold(); }, 700); } }
    function up() { element.classList.remove('pressed'); clearTimeout(timer); }
    element.addEventListener('touchstart', function (e) { start = { x: e.touches[0].clientX, y: e.touches[0].clientY }; down(); }, false);
    element.addEventListener('touchmove', function (e) {
      if (start && Math.abs(e.touches[0].clientX - start.x) + Math.abs(e.touches[0].clientY - start.y) > 20) { start = null; up(); }
    }, false);
    element.addEventListener('touchcancel', function () { start = null; up(); }, false);
    element.addEventListener('touchend', function (e) {
      up(); lastTouch = Date.now(); e.preventDefault();
      if (start && !held) { tap(); }
      start = null;
    }, false);
    element.addEventListener('mousedown', function () { if (Date.now() - lastTouch > 800) { down(); } }, false);
    element.addEventListener('mouseup', up, false);
    element.addEventListener('mouseleave', up, false);
    element.addEventListener('click', function () { if (Date.now() - lastTouch > 800 && !held) { tap(); } held = false; }, false);
  }

  /* A drag belongs to the slider: it never reaches the page swipe. */
  function onDrag(element, move, end) {
    function touch(e) { e.stopPropagation(); e.preventDefault(); move(e.touches[0]); }
    element.addEventListener('touchstart', touch, false);
    element.addEventListener('touchmove', touch, false);
    element.addEventListener('touchend', function (e) { e.stopPropagation(); end(false); }, false);
    element.addEventListener('touchcancel', function () { end(true); }, false);
    element.addEventListener('mousedown', function (e) {
      move(e);
      function stop() { document.removeEventListener('mousemove', move, false); document.removeEventListener('mouseup', stop, false); end(false); }
      document.addEventListener('mousemove', move, false); document.addEventListener('mouseup', stop, false);
    }, false);
  }

  /* App icons come from the Mac once per board. Until one arrives, or if the app is gone, a window stands in. */
  var appIcons = {};
  function drawAppIcon(element, tile) {
    drawIcon(element, 'window');
    function show(image) { element.innerHTML = ''; var img = make('img', '', element); img.alt = ''; img.src = image; }
    if (appIcons[tile.id]) { show(appIcons[tile.id]); return; }
    call('POST', '/api/icon', { tile: tile.id }, function (problem, data) {
      if (!problem && data.image) { appIcons[tile.id] = data.image; show(data.image); }
    });
  }

  function clockTime(seconds) {
    var h = Math.floor(seconds / 3600), m = Math.floor(seconds / 60) % 60;
    return (h ? h + ':' + two(m) : m) + ':' + two(seconds % 60);
  }

  /* Tiles */
  var build = {
    button: function (tile, el) {
      var icon = make('span', 'icon', el), name = make('span', 'name', el, tile.label || ''), shown = null;
      function show(which) { if (which !== shown) { shown = which; if (which === 'app') { drawAppIcon(icon, tile); } else { drawIcon(icon, which); } toggle(icon, 'words', which !== 'app' && !ICONS[which]); } }
      show(tile.icon);
      onTap(el, function () {
        if (tile.action === 'page') { goTo(tile.value); } else { act('POST', '/api/press', { tile: tile.id }); }
      });
      return function () {
        var m = state.machine;
        if (tile.action === 'micToggle') {
          toggle(el, 'on', !m.micMuted); setText(name, m.micMuted ? 'Mic off' : 'Mic live');
          show(m.micMuted ? 'micoff' : tile.icon || 'mic'); el.setAttribute('aria-pressed', String(!m.micMuted));
        } else if (tile.action === 'muteToggle') { toggle(el, 'on', m.muted); el.setAttribute('aria-pressed', String(m.muted));
        } else if (tile.action === 'keepAwake') { toggle(el, 'on', m.awake); el.setAttribute('aria-pressed', String(m.awake));
        } else if (tile.action === 'playPause' && tile.icon === 'play') { show(m.now && m.now.playing ? 'pause' : 'play'); }
      };
    },
    clock: function (tile, el) {
      var middle = make('div', 'middle', el), figure = make('div', 'figure', middle), sub = make('div', 'sub', middle);
      return function () {
        var d = new Date(now() + (state.clocks[tile.id] || 0) * 1000);
        setText(figure, two(d.getUTCHours()) + ':' + two(d.getUTCMinutes()));
        var day = DAYS[d.getUTCDay()] + ' ' + d.getUTCDate() + ' ' + MONTHS[d.getUTCMonth()];
        setText(sub, tile.label ? tile.label + ', ' + day.slice(0, 3) : day);
      };
    },
    nowPlaying: function (tile, el) {
      var middle = make('div', 'middle', el), track = make('div', 'track', middle), sub = make('div', 'sub', middle);
      var bar = make('div', 'bar', middle), gone = make('em', '', bar), fill = make('span', '', make('i', '', bar)), total = make('em', 'total', bar);
      var line = fill.parentNode, dragging = false, wanted = null, askedAt = 0, nudge = null;
      bar.hidden = true;
      bar.setAttribute('role', 'slider'); bar.setAttribute('tabindex', '0'); bar.setAttribute('aria-label', 'Track position'); bar.setAttribute('aria-valuemin', '0');
      function length() { var n = state && state.machine.now; return (n && n.duration) || 0; }
      function heard() {
        var n = state.machine.now;
        return Math.max(0, Math.min(n.duration, Math.floor(n.position + (n.playing ? (now() - n.at) / 1000 : 0))));
      }
      function show(spot) {
        var all = length(), text = clockTime(spot);
        fill.style.width = spot / all * 100 + '%'; setText(gone, text); setText(total, clockTime(all));
        bar.setAttribute('aria-valuemax', String(all)); bar.setAttribute('aria-valuenow', String(spot)); bar.setAttribute('aria-valuetext', text + ' of ' + clockTime(all));
      }
      function seek() {
        nudge = null; askedAt = Date.now();
        call('POST', '/api/seek', { position: wanted }, function (problem) { if (problem) { wanted = null; toast(problem); } });
      }
      onDrag(bar, function (point) {
        var box = line.getBoundingClientRect();
        if (!length()) { return; }
        dragging = true;
        wanted = Math.round(Math.max(0, Math.min(1, (point.clientX - box.left) / box.width)) * length()); show(wanted);
      }, function (cancelled) {
        if (!dragging) { return; }
        dragging = false;
        if (cancelled) { wanted = null; } else { seek(); }
      });
      bar.addEventListener('keydown', function (e) {
        var step = { 38: 5, 39: 5, 40: -5, 37: -5 }[e.keyCode];
        if (!step || !length()) { return; }
        e.preventDefault();
        wanted = Math.max(0, Math.min(length(), (wanted === null ? heard() : wanted) + step)); show(wanted);
        clearTimeout(nudge); nudge = setTimeout(seek, 300);
      }, false);
      return function () {
        var n = state.machine.now;
        bar.hidden = !(n && n.duration);
        if (!bar.hidden && !dragging && !nudge) {
          /* Hold the new spot until the Mac reports it, so the bar does not jump back and forth. */
          if (wanted !== null && (Math.abs(heard() - wanted) < 5 || Date.now() - askedAt > 4000)) { wanted = null; }
          show(wanted === null ? heard() : Math.min(wanted, n.duration));
        }
        setText(track, n ? n.title : 'Nothing playing');
        setText(sub, n ? n.artist + (n.playing ? '' : ' (paused)') : 'Start something in Music or Spotify');
      };
    },
    volume: function (tile, el) {
      var fill = make('div', 'fill', el), level = make('div', 'level', el), dragging = false, sent = 0, wanted = 0, waiting = null;
      make('span', 'name', el, tile.label || 'Volume');
      el.setAttribute('role', 'slider'); el.setAttribute('tabindex', '0');
      el.setAttribute('aria-label', tile.label || 'Volume'); el.setAttribute('aria-valuemin', '0'); el.setAttribute('aria-valuemax', '100');
      function show(value) {
        fill.style.height = value + '%'; setText(level, String(value)); el.setAttribute('aria-valuenow', String(value));
      }
      function push() { waiting = null; sent = Date.now(); call('POST', '/api/volume', { level: wanted }, function (problem) { if (problem) { toast(problem); } }); }
      function want(value) {
        wanted = Math.max(0, Math.min(100, Math.round(value))); show(wanted);
        if (!waiting) { waiting = setTimeout(push, Math.max(0, 120 - (Date.now() - sent))); }
      }
      function at(y) { var box = el.getBoundingClientRect(); want((box.bottom - y) / box.height * 100); }
      onDrag(el, function (point) { dragging = true; at(point.clientY); }, function () { dragging = false; sent = Date.now(); });
      el.addEventListener('keydown', function (e) {
        var step = { 38: 5, 39: 5, 40: -5, 37: -5 }[e.keyCode];
        if (step) { e.preventDefault(); want((parseInt(level.textContent, 10) || 0) + step); }
      }, false);
      return function () {
        /* Do not yank the slider back to an old reading right after a drag. */
        if (dragging || waiting || Date.now() - sent < 1200) { return; }
        var v = state.machine.volume;
        if (typeof v === 'number') { show(v); if (state.machine.muted) { setText(level, 'Muted'); } } else { setText(level, 'Fixed'); }
      };
    },
    stats: function (tile, el) {
      var middle = make('div', 'middle', el), rows = {};
      function row(key, label) {
        var r = make('div', 'row', middle); make('b', '', r, label);
        rows[key] = { row: r, bar: make('span', '', make('i', '', r)), text: make('em', '', r) };
      }
      row('cpu', 'CPU'); row('memory', 'Memory'); row('battery', 'Battery');
      return function () {
        for (var key in rows) {
          var v = state.machine[key], known = typeof v === 'number';
          rows[key].row.hidden = key === 'battery' && !known;
          rows[key].bar.style.width = (known ? v : 0) + '%'; setText(rows[key].text, known ? v + '%' : '...');
        }
      };
    },
    weather: function (tile, el) {
      var middle = make('div', 'middle', el), figure = make('div', 'figure', middle), sub = make('div', 'sub', middle);
      return function () {
        var w = state.machine.weather[tile.id], problem = state.machine.weatherProblems[tile.id], name = tile.label || (w && w.place);
        setText(figure, w ? Math.round(w.temperature) + '\u00b0' + w.unit : '...');
        setText(sub, problem || (name ? name + ', ' : '') + (w ? sky(w.code) : 'waiting'));
      };
    },
    timer: function (tile, el) { return countdown(tile, el, [[parseInt(tile.value, 10) || 5, tile.label || 'Timer']]); },
    pomodoro: function (tile, el) { return countdown(tile, el, [[parseInt(tile.value, 10) || 25, tile.label || 'Focus'], [5, 'Break']]); }
  };

  /* WMO weather codes, grouped. */
  function sky(code) {
    return code === 0 ? 'clear' : code < 3 ? 'some cloud' : code === 3 ? 'overcast' : code < 50 ? 'fog' : code < 58 ? 'drizzle' :
      code < 70 ? 'rain' : code < 78 ? 'snow' : code < 83 ? 'showers' : code < 90 ? 'snow showers' : 'thunder';
  }

  /* Tap starts and pauses. Hold resets. The end time is stored, so a reload does not lose it. */
  function countdown(tile, el, phases) {
    var key = 'timer.' + tile.id, middle = make('div', 'middle', el), figure = make('div', 'figure', middle), sub = make('div', 'sub', middle), t = null;
    try { t = JSON.parse(load(key)); } catch (e) { /* start over */ }
    if (!t || !phases[t.phase]) { reset(); }
    function keep() { save(key, JSON.stringify(t)); }
    function reset() { t = { phase: 0, left: phases[0][0] * 60000, end: null }; keep(); draw(); }
    function draw() {
      var left = t.end ? t.end - now() : t.left, done = left <= 0, s = Math.max(0, Math.ceil(left / 1000));
      setText(figure, two(Math.floor(s / 60)) + ':' + two(s % 60));
      setText(sub, done ? (phases.length > 1 ? phases[t.phase][1] + ' done, tap for ' + phases[(t.phase + 1) % phases.length][1].toLowerCase() : 'Done, tap to reset') :
        phases[t.phase][1] + (t.end ? '' : left < phases[t.phase][0] * 60000 ? ', paused' : ', tap to start'));
      toggle(el, 'on', done);
    }
    onTap(el, function () {
      var left = t.end ? t.end - now() : t.left;
      if (left <= 0) {
        if (phases.length === 1) { reset(); return; }
        t.phase = (t.phase + 1) % phases.length; t.left = phases[t.phase][0] * 60000; t.end = now() + t.left;
      } else if (t.end) { t.left = left; t.end = null; } else { t.end = now() + t.left; }
      keep(); draw();
    }, reset);
    return draw;
  }

  function goTo(id) { for (var i = 0; i < board.pages.length; i++) { if (board.pages[i].id === id) { page = i; render(); return; } } }

  function render() {
    var current = board.pages[page];
    swipe = null; shift(0, false); /* A redraw takes away the element under the finger, and its touchend with it. */
    boardEl.innerHTML = ''; dots.innerHTML = ''; updaters = [];
    current.tiles.forEach(function (tile) {
      var slot = make('div', 'slot', boardEl);
      slot.style.left = tile.x / current.cols * 100 + '%'; slot.style.top = tile.y / current.rows * 100 + '%';
      slot.style.width = tile.w / current.cols * 100 + '%'; slot.style.height = tile.h / current.rows * 100 + '%';
      var presses = tile.kind === 'button' || tile.kind === 'timer' || tile.kind === 'pomodoro';
      var el = make(presses ? 'button' : 'div', 'tile ' + tile.kind + (tile.w > 1 && tile.h > 1 ? ' big' : '') + (presses && tile.icon && tile.iconSize === 'full' ? ' full' : ''), slot);
      if (presses) { el.type = 'button'; }
      updaters.push(build[tile.kind](tile, el));
    });
    if (board.pages.length > 1) {
      board.pages.forEach(function (p, i) {
        var dot = make('button', i === page ? 'on' : '', dots, p.name);
        dot.type = 'button';
        if (i === page) { dot.setAttribute('aria-current', 'page'); }
        onTap(dot, function () { page = i; render(); });
      });
    }
    if (state) { refresh(); }
  }

  /* Swipe between pages. The board follows the finger, and drags its heels where there is no page to go to. */
  function shift(x, glide) {
    toggle(boardEl, 'glide', glide);
    boardEl.style.webkitTransform = boardEl.style.transform = x ? 'translateX(' + x + 'px)' : '';
  }
  function pageAt(dx) { var to = page + (dx < 0 ? 1 : -1); return to >= 0 && to < board.pages.length ? to : -1; }
  function sideways(dx, dy, least) { return Math.abs(dx) >= least && Math.abs(dx) >= Math.abs(dy) * 1.5; }
  boardEl.addEventListener('touchstart', function (e) {
    if (e.touches.length > 1) { swipe = null; shift(0, true); return; }
    swipe = { x: e.touches[0].clientX, y: e.touches[0].clientY, moving: false };
  }, false);
  boardEl.addEventListener('touchmove', function (e) {
    if (!swipe || !board) { return; }
    var dx = e.touches[0].clientX - swipe.x, dy = e.touches[0].clientY - swipe.y;
    if (!swipe.moving && !sideways(dx, dy, 20)) { return; }
    swipe.moving = true; shift(pageAt(dx) < 0 ? dx / 4 : dx, false);
  }, false);
  boardEl.addEventListener('touchend', function (e) {
    if (!swipe || !board) { return; }
    var dx = e.changedTouches[0].clientX - swipe.x, dy = e.changedTouches[0].clientY - swipe.y, to = pageAt(dx);
    swipe = null;
    if (to < 0 || !sideways(dx, dy, 70)) { shift(0, true); return; }
    page = to; render();
    shift((dx < 0 ? 1 : -1) * Math.round(boardEl.offsetWidth / 3), false);
    boardEl.offsetWidth; /* Reading this makes Safari start from here instead of skipping to the end. */
    shift(0, true);
  }, false);
  boardEl.addEventListener('touchcancel', function () { swipe = null; shift(0, true); }, false);
  document.addEventListener('touchmove', function (e) { if (board && token) { e.preventDefault(); } }, { passive: false });
  document.addEventListener('keydown', function () { document.documentElement.classList.add('keyboard'); }, false);
  document.addEventListener('mousedown', function () { document.documentElement.classList.remove('keyboard'); }, false);
  document.addEventListener('visibilitychange', function () { if (!document.hidden && token && board) { poll(); } }, false);
  setInterval(function () { if (state && board) { refresh(); } }, 250);

  keepAwake(function () { return !!(token && board); });
  if (token) { fetchBoard(); } else { unpair(); }
}());

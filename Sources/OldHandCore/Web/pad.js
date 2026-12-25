/* The pad. Plain ES5, XMLHttpRequest, no libraries: it has to run on Safari from 2015. */
(function () {
  'use strict';
  var boardEl = document.getElementById('board'), dots = document.getElementById('dots');
  var pairForm = document.getElementById('pair'), toastEl = document.getElementById('toast');
  var memory = {}, token = load('token'), board = null, revision = null, state = null;
  var page = 0, updaters = [], skew = 0, misses = 0, polling = null, toastTimer = null, swipe = null;
  var editing = false, held = null, saving = false, unsaved = false, pageDots = [], slots = [], press = null, carried = null, rowsBefore = {}, themes = [], looking = false, undos = [];
  var follows = false, pinned = load('pinned') === '1', front, cameFrom = null, touched = 0;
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
    token = null; save('token', null); board = null; revision = null; editing = saving = unsaved = looking = false; undos = []; held = carried = null;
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
      if (held || saving) { schedule(1000); return; }
      board = data.board; revision = data.revision; themes = data.themes; follows = data.follows; undos = []; appIcons = {};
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
      if (data.revision !== revision && !held && !saving) { fetchBoard(); return; }
      follow(); refresh(); schedule(1000);
    });
  }
  /* Turn to the page for the app in front on the Mac, and back again once it is not. A page someone turned to by
     hand is left alone until the app changes. Never in the middle of a touch, which would lose it. */
  function follow() {
    var next = state.front || null, here = board.pages[page].id;
    if (!follows || pinned || editing || held || saving || next === front || (touched && Date.now() - touched < 10000)) { return; }
    var arrived = front && here === front;
    if (next) { if (!arrived) { cameFrom = here; } } else if (arrived && cameFrom) { here = cameFrom; cameFrom = null; }
    front = next;
    if ((next || here) !== board.pages[page].id) { goTo(next || here); }
  }
  function refresh() { for (var i = 0; i < updaters.length; i++) { updaters[i](); } }

  function act(method, path, body) {
    call(method, path, body, function (problem) { if (problem) { toast(problem); } else { poll(); } });
  }

  /* Taps fire on touchend, because old Safari holds a click back for 300 ms. */
  function onTap(element, tap) {
    var start = null, lastTouch = 0;
    function down() { element.classList.add('pressed'); }
    function up() { element.classList.remove('pressed'); }
    element.addEventListener('touchstart', function (e) { start = { x: e.touches[0].clientX, y: e.touches[0].clientY }; down(); }, false);
    element.addEventListener('touchmove', function (e) {
      if (start && Math.abs(e.touches[0].clientX - start.x) + Math.abs(e.touches[0].clientY - start.y) > 20) { start = null; up(); }
    }, false);
    element.addEventListener('touchcancel', function () { start = null; up(); }, false);
    element.addEventListener('touchend', function (e) {
      up(); lastTouch = Date.now(); e.preventDefault();
      if (start) { tap(e); }
      start = null;
    }, false);
    element.addEventListener('mousedown', function () { if (Date.now() - lastTouch > 800) { down(); } }, false);
    element.addEventListener('mouseup', up, false);
    element.addEventListener('mouseleave', up, false);
    element.addEventListener('click', function (e) { if (Date.now() - lastTouch > 800) { tap(e); } }, false);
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

  /* App icons and your own pictures come from the Mac once per board. Until one arrives, or if the app is gone, a window stands in. */
  var appIcons = {};
  function drawAppIcon(element, tile) {
    drawIcon(element, 'window');
    function show(image) {
      element.innerHTML = '';
      /* A Mac icon has round corners. On a whole-button logo, a larger copy behind it fills them with its own colors. */
      var full = tile.iconSize === 'full' && tile.icon === 'app';
      [full ? 'back' : '', ''].slice(full ? 0 : 1).forEach(function (which) { var img = make('img', which, element); img.alt = ''; img.src = image; });
    }
    if (appIcons[tile.id]) { show(appIcons[tile.id]); return; }
    call('POST', '/api/icon', { tile: tile.id }, function (problem, data) {
      if (!problem && data.image) { appIcons[tile.id] = data.image; show(data.image); }
    });
  }

  function clockTime(seconds) {
    var h = Math.floor(seconds / 3600), m = Math.floor(seconds / 60) % 60;
    return (h ? h + ':' + two(m) : m) + ':' + two(seconds % 60);
  }

  /* Where the track is, and a way to move through it. Returns its updater. */
  function trackBar(middle) {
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
    };
  }

  function trackControls(parent) {
    var box = make('div', 'controls', parent), play = null, playing = null;
    function control(icon, label, command) {
      var button = make('button', 'control', box);
      button.type = 'button'; button.setAttribute('aria-label', label); drawIcon(button, icon);
      onTap(button, function () { act('POST', '/api/player', { command: command }); });
      return button;
    }
    control('previous', 'Back', 'previous'); play = control('play', 'Play or pause', 'playPause'); control('next', 'Skip', 'next');
    return { el: box, update: function () {
      var n = state.machine.now, on = !!(n && n.playing);
      if (on !== playing) { playing = on; drawIcon(play, on ? 'pause' : 'play'); }
    } };
  }

  function nameTrack(track, sub) {
    var n = state.machine.now;
    setText(track, n ? n.title : 'Nothing playing');
    setText(sub, n ? n.artist + (n.playing ? '' : ' (paused)') : 'Start something in Spotify');
  }

  /* A tall slider: drag anywhere on it. */
  function levelSlider(tile, el, title, path, read) {
    var fill = make('div', 'fill', el), level = make('div', 'level', el), dragging = false, sent = 0, wanted = 0, waiting = null;
    make('span', 'name', el, tile.label || title);
    el.setAttribute('role', 'slider'); el.setAttribute('tabindex', '0');
    el.setAttribute('aria-label', tile.label || title); el.setAttribute('aria-valuemin', '0'); el.setAttribute('aria-valuemax', '100');
    function show(value) {
      fill.style.height = value + '%'; setText(level, String(value)); el.setAttribute('aria-valuenow', String(value));
    }
    function push() { waiting = null; sent = Date.now(); call('POST', path, { level: wanted }, function (problem) { if (problem) { toast(problem); } }); }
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
      var now = read(state.machine);
      if (typeof now.level === 'number') { show(now.level); if (now.off) { setText(level, now.off); } } else { setText(level, 'Fixed'); }
    };
  }

  /* Tiles */
  var build = {
    button: function (tile, el) {
      var icon = make('span', 'icon', el), name = make('span', 'name', el, tile.label || ''), shown = null;
      function show(which) { if (which !== shown) { shown = which; toggle(icon, 'picture', which === 'image'); toggle(el, 'bleed', tile.iconSize === 'full' && (which === 'app' || which === 'image')); if (which === 'app' || which === 'image') { drawAppIcon(icon, tile); } else { drawIcon(icon, which); } toggle(icon, 'words', which !== 'app' && which !== 'image' && !ICONS[which]); } }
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
        } else if (tile.offAction) { toggle(el, 'on', state.on.indexOf(tile.id) >= 0); el.setAttribute('aria-pressed', String(state.on.indexOf(tile.id) >= 0));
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
      var middle = make('div', 'middle', el), track = make('div', 'track', middle), sub = make('div', 'sub', middle), bar = trackBar(middle), controls = trackControls(middle);
      return function () {
        /* Under the track when there is room, beside its name when there is not. */
        var short = el.offsetHeight < 165;
        toggle(el, 'beside', short && el.offsetWidth >= 260); controls.el.hidden = short && el.offsetWidth < 260;
        bar(); nameTrack(track, sub); controls.update();
      };
    },
    player: function (tile, el) {
      var art = make('div', 'art', el), info = make('div', 'info', el), track = make('div', 'track', info), sub = make('div', 'sub', info);
      var bar = trackBar(info), controls = trackControls(info), asked = null;
      function cover(id) {
        if (id === asked) { return; }
        asked = id;
        if (!id) { drawIcon(art, 'headphones'); return; }
        call('POST', '/api/art', {}, function (problem, data) {
          if (problem) { asked = null; return; }
          if (asked !== id) { return; }
          art.innerHTML = ''; var img = make('img', '', art); img.alt = ''; img.src = data.image;
        });
      }
      drawIcon(art, 'headphones');
      /* Beside the words when the tile is wide, above them when it is tall. */
      function layOut() {
        var w = el.offsetWidth, h = el.offsetHeight, wide = w > h * 1.15, gap = 14;
        var size = Math.max(0, Math.round(wide ? Math.min(h - gap * 2, w * 0.48) : Math.min(w - gap * 2, h - 190)));
        art.style.width = art.style.height = size + 'px'; art.hidden = size < 40;
        art.style.left = (wide ? gap : Math.round((w - size) / 2)) + 'px'; art.style.top = (wide ? Math.round((h - size) / 2) : gap) + 'px';
        toggle(el, 'roomy', wide ? h > 300 : w > 420);
        info.style.left = (wide && !art.hidden ? size + gap * 2 : gap) + 'px';
        info.style.top = Math.round(wide || art.hidden ? (h - info.offsetHeight) / 2 : size + gap * 2) + 'px';
      }
      return function () {
        var n = state.machine.now;
        bar(); nameTrack(track, sub); controls.update(); cover((n && n.art) || null); layOut();
      };
    },
    battery: function (tile, el) {
      var middle = make('div', 'middle', el), drawn = null, rows = [];
      return function () {
        var list = state.machine.batteries, names = list.map(function (b) { return b.name; }).join('|');
        if (names !== drawn) {
          drawn = names; middle.innerHTML = '';
          rows = list.map(function (b) {
            var r = make('div', 'row long', middle); make('b', '', r, b.name);
            return { bar: make('span', '', make('i', '', r)), text: make('em', '', r) };
          });
          if (!list.some(function (b) { return b.name !== 'This Mac'; })) { make('div', 'sub', middle, 'No AirPods connected'); }
        }
        list.forEach(function (b, i) {
          rows[i].bar.style.width = b.level + '%'; toggle(rows[i].bar, 'low', b.level <= 20); setText(rows[i].text, b.level + '%');
        });
      };
    },
    volume: function (tile, el) {
      return levelSlider(tile, el, 'Volume', '/api/volume', function (m) { return { level: m.volume, off: m.muted && 'Muted' }; });
    },
    micLevel: function (tile, el) {
      return levelSlider(tile, el, 'Mic level', '/api/mic', function (m) { return { level: m.micLevel, off: m.micMuted && 'Mic off' }; });
    },
    micMeter: function (tile, el) {
      var box = make('div', 'segs', el), lights = [], name = make('span', 'name', el), busy = false, hush = '';
      for (var i = 0; i < 10; i++) { lights.unshift(make('span', '', make('i', '', make('div', 'row', box)))); }
      el.setAttribute('role', 'img');
      function show(level) { lights.forEach(function (light, n) { light.style.width = level > n * 10 ? '100%' : '0'; toggle(light, 'low', n > 8); }); }
      /* The Mac only listens while this keeps asking, so it stops as soon as the meter is off the screen. */
      function ask() {
        busy = document.body.contains(el) && !document.hidden;
        if (!busy) { return; }
        call('POST', '/api/meter', {}, function (problem, data) {
          hush = problem || ''; show(problem || state.machine.micMuted ? 0 : data.level);
          setTimeout(ask, problem ? 2500 : 120);
        });
      }
      return function () {
        var text = hush || (state.machine.micMuted ? 'Mic off' : tile.label || 'Mic');
        setText(name, text); toggle(name, 'wrap', !!hush); el.setAttribute('aria-label', 'Microphone meter. ' + text);
        if (!busy) { ask(); }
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
      el.setAttribute('role', 'button'); el.setAttribute('tabindex', '0'); el.style.cursor = 'pointer';
      function open() { act('POST', '/api/press', { tile: tile.id }); }
      onTap(el, open);
      el.addEventListener('keydown', function (e) { if (e.keyCode === 13 || e.keyCode === 32) { e.preventDefault(); open(); } }, false);
      return function () {
        var w = state.machine.weather[tile.id], problem = state.machine.weatherProblems[tile.id], name = tile.label || (w && w.place);
        setText(figure, w ? Math.round(w.temperature) + '\u00b0' + w.unit : '...');
        setText(sub, problem || (name ? name + ', ' : '') + (w ? sky(w.code) : 'waiting'));
      };
    },
    calendar: function (tile, el) {
      var middle = make('div', 'middle', el), drawn = null, items = [];
      el.setAttribute('role', 'group'); el.setAttribute('aria-label', 'Next meetings'); el.style.cursor = 'pointer';
      onTap(el, function (e) { if (!e.target || !/join/.test(e.target.className)) { act('POST', '/api/press', { tile: tile.id }); } });
      function clock(ms, offset) { var d = new Date(ms + offset * 1000); return two(d.getUTCHours()) + ':' + two(d.getUTCMinutes()); }
      function when(m) {
        var wait = Math.ceil((m.start - now()) / 60000), day = Math.floor((m.start / 1000 + m.offset) / 86400) - Math.floor((now() / 1000 + m.offset) / 86400);
        if (wait <= 0) { return 'Now, until ' + clock(m.end, m.offset); }
        return (day === 0 ? '' : day === 1 ? 'Tomorrow ' : DAYS[new Date(m.start + m.offset * 1000).getUTCDay()].slice(0, 3) + ' ') + clock(m.start, m.offset) + (wait <= 60 ? ', in ' + wait + ' min' : '');
      }
      function item(m, first, wide) {
        var box = make('div', first ? 'meeting' : 'meeting later', middle), join = m.joins && m.start - now() < 600000;
        make('div', 'track', box, m.title);
        if (join) {
          toggle(box, 'joins', wide);
          var button = make('button', 'join', box, 'Join');
          button.type = 'button'; button.setAttribute('aria-label', 'Join ' + m.title);
          onTap(button, function () { act('POST', '/api/join', { meeting: m.id }); });
        }
        return { m: m, sub: box.insertBefore(make('div', 'sub', box), box.childNodes[1] || null) };
      }
      return function () {
        var list = (state.machine.meetings[tile.id] || []).filter(function (m) { return m.end > now(); }), lead = 0, problem = state.machine.meetingsProblem;
        /* The one to walk into: the latest that has begun or is about to. Otherwise whatever is next. */
        list.forEach(function (m, i) { if (m.start - now() < 600000) { lead = i; } });
        if (lead) { list.unshift(list.splice(lead, 1)[0]); }
        var wide = el.offsetWidth >= 220, room = Math.max(1, 1 + Math.floor((el.offsetHeight - (wide ? 114 : 154)) / 50));
        list = list.slice(0, room);
        var key = [wide, problem].concat(list.map(function (m) { return m.id + (m.joins && m.start - now() < 600000); })).join('|');
        if (key !== drawn) {
          drawn = key; middle.innerHTML = '';
          items = list.map(function (m, i) { return item(m, i === 0, wide); });
          if (!list.length) { make('div', 'track', middle, problem ? 'Calendar' : 'All clear'); make('div', 'sub wrap', middle, problem || 'Nothing in the next 7 days'); }
        }
        items.forEach(function (i) { setText(i.sub, when(i.m)); });
        /* Lights up from five minutes before until five minutes in. */
        toggle(el, 'on', list.length > 0 && Math.abs(list[0].start - now()) < 300000);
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

  /* Tap starts and pauses. The end time is stored, so a reload does not lose it. */
  function countdown(tile, el, phases) {
    var key = 'timer.' + tile.id, middle = make('div', 'middle', el), figure = make('div', 'figure', middle), sub = make('div', 'sub', middle), again = make('span', 'reset', el, 'Reset'), t = null;
    try { t = JSON.parse(load(key)); } catch (e) { /* start over */ }
    if (!t || !phases[t.phase]) { reset(); }
    function keep() { save(key, JSON.stringify(t)); }
    function reset() { t = { phase: 0, left: phases[0][0] * 60000, end: null }; keep(); draw(); }
    function draw() {
      var left = t.end ? t.end - now() : t.left, done = left <= 0, s = Math.max(0, Math.ceil(left / 1000));
      setText(figure, two(Math.floor(s / 60)) + ':' + two(s % 60));
      setText(sub, done ? (phases.length > 1 ? phases[t.phase][1] + ' done, tap for ' + phases[(t.phase + 1) % phases.length][1].toLowerCase() : 'Done, tap to reset') :
        phases[t.phase][1] + (t.end ? '' : left < phases[t.phase][0] * 60000 ? ', paused' : ', tap to start'));
      again.hidden = done || (!t.end && left >= phases[t.phase][0] * 60000 && !t.phase);
      toggle(el, 'on', done);
    }
    onTap(el, function (e) {
      if (e.target === again) { reset(); return; }
      var left = t.end ? t.end - now() : t.left;
      if (left <= 0) {
        if (phases.length === 1) { reset(); return; }
        t.phase = (t.phase + 1) % phases.length; t.left = phases[t.phase][0] * 60000; t.end = now() + t.left;
      } else if (t.end) { t.left = left; t.end = null; } else { t.end = now() + t.left; }
      keep(); draw();
    });
    return draw;
  }

  function goTo(id) { for (var i = 0; i < board.pages.length; i++) { if (board.pages[i].id === id) { page = i; render(); return; } } }

  function render() {
    var current = board.pages[page];
    swipe = null; shift(0, false); /* A redraw takes away the element under the finger, and its touchend with it. */
    boardEl.innerHTML = ''; updaters = []; slots = [];
    current.tiles.forEach(function (tile) {
      var slot = make('div', 'slot', boardEl);
      slot.style.left = tile.x / current.cols * 100 + '%'; slot.style.top = tile.y / current.rows * 100 + '%';
      slot.style.width = tile.w / current.cols * 100 + '%'; slot.style.height = tile.h / current.rows * 100 + '%';
      var presses = tile.kind === 'button' || tile.kind === 'timer' || tile.kind === 'pomodoro';
      var el = make(presses ? 'button' : 'div', 'tile ' + tile.kind + (tile.w > 1 && tile.h > 1 ? ' big' : '') + (presses && tile.icon && tile.iconSize === 'full' ? ' full' : ''), slot);
      if (presses) { el.type = 'button'; }
      updaters.push(build[tile.kind](tile, el));
      slots.push({ el: slot, tile: tile, hand: editing ? cover(slot, tile) : null });
    });
    toggle(boardEl, 'editing', editing); toggle(document.body, 'arranging', editing); drawDots();
    if (state) { refresh(); }
  }
  function drawDots() {
    dots.innerHTML = ''; pageDots = [];
    if (board.pages.length > 1) {
      board.pages.forEach(function (p, i) {
        var dot = make('button', i === page ? 'on' : '', dots, p.name);
        dot.type = 'button'; pageDots.push(dot);
        if (i === page) { dot.setAttribute('aria-current', 'page'); }
        onTap(dot, function () { page = i; render(); });
      });
    }
    if (follows && !editing) {
      var pin = make('button', 'pin', dots, pinned ? 'Pinned' : 'Following');
      pin.type = 'button'; pin.setAttribute('aria-label', 'Follow the app in front on the Mac'); pin.setAttribute('aria-pressed', String(!pinned));
      onTap(pin, function () {
        pinned = !pinned; save('pinned', pinned ? '1' : null); front = undefined; cameFrom = null; drawDots();
        toast(pinned ? 'Pages stay put. Tap Pinned to follow your Mac again.' : 'Pages follow the app you are using.');
      });
    }
    if (editing) {
      if (undos.length) { var back = make('button', 'undo', dots, 'Undo'); back.type = 'button'; onTap(back, undo); }
      var done = make('button', 'done', dots, 'Done');
      done.type = 'button'; onTap(done, stopEditing);
      var look = make('button', 'look', dots, 'Theme');
      look.type = 'button'; look.setAttribute('aria-expanded', String(looking)); onTap(look, function () { looking = !looking; drawDots(); });
      if (looking) {
        /* The board behind is the preview. */
        var sheet = make('div', 'looks', dots);
        themes.forEach(function (theme) {
          var pick = make('button', theme === board.theme ? 'mine' : '', sheet, theme.charAt(0).toUpperCase() + theme.slice(1));
          pick.type = 'button'; pick.setAttribute('aria-pressed', String(theme === board.theme));
          onTap(pick, function () { if (theme === board.theme) { return; } remember(layout()); board.theme = theme; document.body.className = theme; toggle(document.body, 'arranging', true); drawDots(); keepLayout(); });
        });
      }
    }
  }

  /* Editing. A cover over each tile takes the touches, so nothing is pressed by accident. */
  function cover(slot, tile) {
    var sheet = make('div', 'cover', slot);
    grab(make('div', 'corner', sheet), slot, tile, true);
    return grab(sheet, slot, tile, false);
  }
  function dotAt(point) {
    for (var i = 0; i < pageDots.length; i++) {
      var box = pageDots[i].getBoundingClientRect();
      if (i !== page && point.clientX >= box.left && point.clientX <= box.right && point.clientY >= box.top - 12) { return i; }
    }
    return -1;
  }
  /* How many cells a drag covers. A third of the way into the next one is far enough. */
  function cells(distance, cell) { return Math.round(distance / cell + (distance > 0 ? 0.17 : -0.17)); }
  function grab(element, slot, tile, sizing) {
    var from = null, last = null, wide = slot.offsetWidth, tall = slot.offsetHeight;
    function down(point) {
      if (held) { return; }
      held = tile; from = last = { clientX: point.clientX, clientY: point.clientY };
      wide = slot.offsetWidth; tall = slot.offsetHeight; toggle(slot, 'lifted', true);
    }
    function move(point) {
      if (!from) { return; }
      last = { clientX: point.clientX, clientY: point.clientY };
      var dx = last.clientX - from.clientX, dy = last.clientY - from.clientY, over = sizing ? -1 : dotAt(last);
      if (sizing) {
        /* It jumps from cell to cell, so what you see is what you get. */
        var here = board.pages[page], cw = boardEl.offsetWidth / here.cols, ch = boardEl.offsetHeight / here.rows;
        slot.style.width = Math.max(1, Math.min(here.cols - tile.x, tile.w + cells(dx, cw))) * cw + 'px';
        slot.style.height = Math.max(1, Math.min(here.rows - tile.y, tile.h + cells(dy, ch))) * ch + 'px';
      }
      else { slot.style.webkitTransform = slot.style.transform = 'translate(' + dx + 'px,' + dy + 'px)'; }
      pageDots.forEach(function (dot, i) { toggle(dot, 'target', i === over); });
    }
    function up(cancelled) {
      if (!from) { return; }
      var here = board.pages[page], count = sizing ? cells : function (distance, cell) { return Math.round(distance / cell); };
      var dx = count(last.clientX - from.clientX, boardEl.offsetWidth / here.cols), dy = count(last.clientY - from.clientY, boardEl.offsetHeight / here.rows), over = sizing ? -1 : dotAt(last), fits = true, before = layout();
      from = held = null;
      if (!cancelled && over >= 0) { fits = ARRANGE.send(here, board.pages[over], tile); }
      else if (!cancelled && (dx || dy)) {
        fits = sizing ? ARRANGE.resize(here, tile, tile.w + dx, tile.h + dy) :
          ARRANGE.place(here, tile, tile.x + dx, tile.y + dy, tile.w, tile.h);
      } else { over = -1; cancelled = true; }
      if (!cancelled && fits) { remember(before); ARRANGE.trim(here, rowsBefore[here.id]); }
      render();
      if (!fits) { toast(over >= 0 ? 'No room on ' + board.pages[over].name + '.' : 'No room there.'); }
      else if (!cancelled) { if (over >= 0) { toast('Moved to ' + board.pages[over].name + '.'); } keepLayout(); }
    }
    function on(name, work) { element.addEventListener(name, function (e) { e.stopPropagation(); e.preventDefault(); work(e); }, false); }
    on('touchstart', function (e) { down(e.targetTouches[0]); });
    on('touchmove', function (e) { move(e.targetTouches[0]); });
    on('touchend', function () { up(false); });
    on('touchcancel', function () { up(true); });
    on('mousedown', function (e) {
      down(e);
      function stop() { document.removeEventListener('mousemove', move, false); document.removeEventListener('mouseup', stop, false); up(false); }
      document.addEventListener('mousemove', move, false); document.addEventListener('mouseup', stop, false);
    });
    return { down: down, move: move, up: up };
  }

  /* Press and hold anywhere to start, as on a phone's home screen. The tile under the finger comes along at once.
     Nothing is redrawn here: that would take away the element the touch belongs to. Sliders are left alone, since
     resting a finger on one is how it is used. */
  function startEditing(point, target, carry) {
    editing = true; swipe = null; shift(0, true); toggle(boardEl, 'editing', true); toggle(document.body, 'arranging', true);
    board.pages.forEach(function (p) { rowsBefore[p.id] = p.rows; });
    slots.forEach(function (slot) {
      slot.hand = cover(slot.el, slot.tile);
      if (carry && slot.el.contains(target)) { carried = slot.hand; }
    });
    drawDots();
    if (carried) { carried.down(point); }
    if (!load('knows-editing')) { save('knows-editing', '1'); toast('Drag to move, or drag a blue corner to resize. Tap Done when finished.'); }
  }
  function stopEditing() { editing = looking = false; render(); }
  function pressStart(target, point, touch) {
    pressEnd();
    press = { x: point.clientX, y: point.clientY, wasEditing: editing, timer: null };
    for (var el = target; el && el !== boardEl; el = el.parentNode) { if (el.getAttribute('role') === 'slider') { return; } }
    var at = { clientX: point.clientX, clientY: point.clientY };
    if (!editing) { press.timer = setTimeout(function () { startEditing(at, target, touch); }, 500); }
  }
  function pressMove(point) { if (press && Math.abs(point.clientX - press.x) + Math.abs(point.clientY - press.y) > 10) { clearTimeout(press.timer); } }
  function pressEnd() { if (press) { clearTimeout(press.timer); } }
  /* These run before the tile's own handlers, and once a tile is carried they keep the touch to themselves. */
  function carry(name, work) {
    boardEl.addEventListener(name, function (e) {
      if (!carried) { return; }
      e.stopPropagation(); e.preventDefault(); work(e);
    }, true);
  }
  boardEl.addEventListener('touchstart', function (e) { if (e.touches.length > 1) { pressEnd(); } else { pressStart(e.target, e.touches[0], true); } }, true);
  boardEl.addEventListener('touchmove', function (e) { pressMove(e.touches[0]); }, true);
  boardEl.addEventListener('touchend', pressEnd, true);
  boardEl.addEventListener('touchcancel', pressEnd, true);
  boardEl.addEventListener('mousedown', function (e) { pressStart(e.target, e, false); }, true);
  boardEl.addEventListener('mousemove', pressMove, true);
  boardEl.addEventListener('mouseup', pressEnd, true);
  carry('touchmove', function (e) { carried.move(e.touches[0]); });
  carry('touchend', function () { var hand = carried; carried = null; hand.up(false); });
  carry('touchcancel', function () { var hand = carried; carried = null; hand.up(true); });
  /* A tap on empty space finishes, as long as it is not the press that started this. */
  boardEl.addEventListener('click', function (e) { if ((e.target === boardEl || e.target.classList.contains('slot')) && editing && press && press.wasEditing) { stopEditing(); } }, false);
  function layout() {
    return { theme: board.theme, pages: board.pages.map(function (p) {
      return { id: p.id, rows: p.rows, tiles: p.tiles.map(function (t) { return { id: t.id, x: t.x, y: t.y, w: t.w, h: t.h }; }) };
    }) };
  }
  /* Undo puts back how things looked before a change, page and all. A board changed on the Mac clears the list. */
  function remember(before) { before.page = page; undos.push(before); if (undos.length > 50) { undos.shift(); } }
  function undo() {
    if (held || !undos.length) { return; }
    var last = undos.pop(), tiles = {};
    board.pages.forEach(function (p) { p.tiles.forEach(function (t) { tiles[t.id] = t; }); });
    last.pages.forEach(function (was, i) {
      board.pages[i].rows = was.rows;
      board.pages[i].tiles = was.tiles.map(function (spot) { var t = tiles[spot.id]; t.x = spot.x; t.y = spot.y; t.w = spot.w; t.h = spot.h; return t; });
    });
    board.theme = last.theme; document.body.className = board.theme; page = last.page;
    render(); keepLayout();
  }
  /* One save at a time. Each needs the revision the last one made. */
  function keepLayout() {
    if (saving) { unsaved = true; return; }
    saving = true; unsaved = false;
    var now = layout(); now.revision = revision;
    call('POST', '/api/layout', now, function (problem, data) {
      saving = false;
      if (problem) { unsaved = false; toast(problem); fetchBoard(); return; }
      revision = data.revision;
      if (unsaved) { keepLayout(); }
    });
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
  ['touchstart', 'touchmove', 'mousedown'].forEach(function (name) { document.addEventListener(name, function () { touched = Date.now(); }, true); });
  ['touchend', 'touchcancel', 'mouseup'].forEach(function (name) { document.addEventListener(name, function () { touched = 0; }, true); });
  document.addEventListener('keydown', function () { document.documentElement.classList.add('keyboard'); }, false);
  document.addEventListener('mousedown', function () { document.documentElement.classList.remove('keyboard'); }, false);
  document.addEventListener('visibilitychange', function () { if (document.hidden) { if (editing && !held) { stopEditing(); } } else if (token && board) { poll(); } }, false);
  setInterval(function () { if (state && board) { refresh(); } }, 250);

  keepAwake(function () { return !!(token && board); });
  if (token) { fetchBoard(); } else { unpair(); }
}());

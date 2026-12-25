/* Drawn for Old Hand on a 24 by 24 grid. ES5 only: the pad page runs on very old Safari. */
var ICONS = {
  play: '<path d="M7 4l13 8-13 8z" fill="currentColor"/>',
  pause: '<path d="M7 4h4v16H7zM14 4h4v16h-4z" fill="currentColor"/>',
  next: '<path d="M4 5l11 7-11 7z" fill="currentColor"/><path d="M19 5v14"/>',
  previous: '<path d="M20 5L9 12l11 7z" fill="currentColor"/><path d="M5 5v14"/>',
  speaker: '<path d="M3 9h4l5-4v14l-5-4H3z" fill="currentColor"/><path d="M16 9q3 3 0 6M19 6q6 6 0 12"/>',
  mic: '<rect x="9" y="2" width="6" height="12" rx="3" fill="currentColor"/><path d="M5 11q0 7 7 7t7-7M12 18v4M8 22h8"/>',
  micoff: '<rect x="9" y="2" width="6" height="12" rx="3"/><path d="M5 11q0 7 7 7t7-7M12 18v4M8 22h8M3 3l18 18"/>',
  window: '<rect x="3" y="4" width="18" height="16" rx="2"/><path d="M3 9h18M6 6.5h1M9 6.5h1"/>',
  link: '<path d="M14 4h6v6M20 4l-9 9M10 5H4v15h15v-6"/>',
  key: '<rect x="3" y="3" width="18" height="18" rx="4"/><path d="M8 16l4-9 4 9M9.5 13h5"/>',
  text: '<path d="M4 6h16M4 11h16M4 16h9"/>',
  bolt: '<path d="M13 2L5 14h6l-1 8 9-13h-6z" fill="currentColor"/>',
  moon: '<path d="M20 14A9 9 0 1 1 10 4a7 7 0 0 0 10 10z" fill="currentColor"/>',
  cup: '<path d="M4 9h13v6a5 5 0 0 1-5 5H9a5 5 0 0 1-5-5zM17 11h2a2 2 0 0 1 0 5h-2M8 3v3M12 3v3"/>',
  lock: '<rect x="4" y="11" width="16" height="10" rx="2" fill="currentColor"/><path d="M8 11V8a4 4 0 0 1 8 0v3"/>',
  screen: '<rect x="2" y="4" width="20" height="13" rx="2"/><path d="M8 21h8M12 17v4"/>',
  camera: '<path d="M3 8V4h4M17 4h4v4M21 16v4h-4M7 20H3v-4"/><circle cx="12" cy="12" r="3.5"/>',
  video: '<rect x="2" y="6" width="13" height="12" rx="2" fill="currentColor"/><path d="M15 11l7-4v10l-7-4z" fill="currentColor"/>',
  share: '<rect x="2" y="4" width="20" height="13" rx="2"/><path d="M8 21h8M12 14V8M9 10.500l3-3 3 3"/>',
  hand: '<path d="M7 13V6.500a1.500 1.500 0 0 1 3 0V11V4.500a1.500 1.500 0 0 1 3 0V11V5.500a1.500 1.500 0 0 1 3 0V12V8.500a1.500 1.500 0 0 1 3 0V15a7 7 0 0 1-7 7c-3 0-4.500-1.500-6-4l-2.500-4a1.500 1.500 0 0 1 2.500-1.700z"/>',
  leave: '<path d="M3 15c0-8 18-8 18 0v1.500l-5-1v-3q-4-1.500-8 0v3l-5 1z" fill="currentColor"/>',
  folder: '<path d="M3 6h7l2 3h9v11H3z"/>',
  star: '<path d="M12 3l3 6 6 1-4.500 4.500 1 6.500-5.500-3-5.500 3 1-6.500L3 10l6-1z" fill="currentColor"/>',
  sun: '<circle cx="12" cy="12" r="4.500" fill="currentColor"/><path d="M12 2v2M12 20v2M2 12h2M20 12h2M5 5l1.400 1.400M17.600 17.600L19 19M5 19l1.400-1.400M17.600 6.400L19 5"/>',
  dim: '<circle cx="12" cy="12" r="4.500"/><path d="M12 4v.1M12 20v.1M4 12h.1M20 12h.1M6.300 6.300h.1M17.700 17.700h.1M6.300 17.700h.1M17.700 6.300h.1"/>',
  headphones: '<path d="M4 16v-4a8 8 0 0 1 16 0v4"/><rect x="3" y="14" width="5" height="7" rx="2" fill="currentColor"/><rect x="16" y="14" width="5" height="7" rx="2" fill="currentColor"/>',
  copy: '<rect x="8" y="8" width="13" height="13" rx="2"/><path d="M4 16a1 1 0 0 1-1-1V5a2 2 0 0 1 2-2h10a1 1 0 0 1 1 1"/>',
  paste: '<rect x="4" y="4" width="16" height="17" rx="2"/><rect x="8" y="2" width="8" height="4" rx="1" fill="currentColor"/><path d="M8 11h8M8 15h5"/>',
  cut: '<circle cx="6" cy="18" r="3"/><circle cx="18" cy="18" r="3"/><path d="M8 16L17 3M16 16L7 3"/>',
  undo: '<path d="M8 4L3 9l5 5M3 9h11a6 6 0 0 1 0 12h-4"/>',
  redo: '<path d="M16 4l5 5-5 5M21 9H10a6 6 0 0 0 0 12h4"/>',
  save: '<path d="M12 3v11M7 10l5 5 5-5M4 17v4h16v-4"/>',
  print: '<path d="M7 8V3h10v5M7 17H3V8h18v9h-4"/><rect x="7" y="14" width="10" height="7"/>',
  search: '<circle cx="10.500" cy="10.500" r="6.500"/><path d="M15.500 15.500L21 21"/>',
  reload: '<path d="M20 12a8 8 0 1 1-2.500-5.800M20 3v5h-5"/>',
  left: '<path d="M15 4l-8 8 8 8"/>',
  right: '<path d="M9 4l8 8-8 8"/>',
  plus: '<path d="M12 4v16M4 12h16"/>',
  minus: '<path d="M4 12h16"/>',
  close: '<path d="M5 5l14 14M19 5L5 19"/>',
  expand: '<path d="M14 4h6v6M20 4l-7 7M10 20H4v-6M4 20l7-7"/>',
  hide: '<path d="M2 12s4-7 10-7 10 7 10 7-4 7-10 7S2 12 2 12z"/><circle cx="12" cy="12" r="3"/><path d="M4 3l16 18"/>',
  grid: '<path d="M4 4h6v6H4zM14 4h6v6h-6zM4 14h6v6H4zM14 14h6v6h-6z" fill="currentColor"/>',
  smile: '<circle cx="12" cy="12" r="9"/><path d="M8 14q4 5 8 0M9 9v.1M15 9v.1"/>',
  heart: '<path d="M12 21C2 14 2 9 4 6.500s6-2.500 8 1.500c2-4 6-4 8-1.500S22 14 12 21z" fill="currentColor"/>'
};

/* A known name becomes a drawing. Anything else is shown as text, so emoji and "F5" both work. */
function drawIcon(element, name) {
  while (element.firstChild) { element.removeChild(element.firstChild); }
  if (!name) { return; }
  if (Object.prototype.hasOwnProperty.call(ICONS, name)) {
    element.innerHTML = '<svg viewBox="0 0 24 24" aria-hidden="true" fill="none" stroke="currentColor" ' +
      'stroke-width="2" stroke-linecap="round" stroke-linejoin="round">' + ICONS[name] + '</svg>';
  } else {
    element.appendChild(document.createTextNode(name));
  }
}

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

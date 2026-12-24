/* Show only the steps for this device. Show both when unsure. ES5, like the pad. */
(function () {
  'use strict';
  var agent = navigator.userAgent, hide = null;
  if (/iPad|iPhone/.test(agent) || (/Macintosh/.test(agent) && navigator.maxTouchPoints > 1)) { hide = 'android'; }
  if (/Android|Silk/.test(agent)) { hide = 'ios'; }
  if (hide) { document.getElementById(hide).className = 'gone'; }
}());

/* Where tiles go when one is dragged or resized. ES5 only, like the pad. */
var ARRANGE = (function () {
  'use strict';
  function hits(a, b) { return a.x < b.x + b.w && b.x < a.x + a.w && a.y < b.y + b.h && b.y < a.y + a.h; }
  function free(page, spot, others) {
    if (spot.x < 0 || spot.y < 0 || spot.x + spot.w > page.cols || spot.y + spot.h > page.rows) { return false; }
    return !others.some(function (o) { return hits(spot, o); });
  }
  /* The free spot closest to where the tile already is, or null. */
  function nearest(page, tile, others) {
    var best = null, least = Infinity;
    for (var y = 0; y + tile.h <= page.rows; y++) {
      for (var x = 0; x + tile.w <= page.cols; x++) {
        var spot = { x: x, y: y, w: tile.w, h: tile.h }, far = Math.abs(x - tile.x) + Math.abs(y - tile.y);
        if (far < least && free(page, spot, others)) { best = spot; least = far; }
      }
    }
    return best;
  }
  /* Puts a tile at a spot and moves whatever was there: into the gap it left if that fits, else to the nearest gap.
     Changes nothing and returns false if something would have nowhere to go. */
  function place(page, tile, x, y, w, h) {
    w = Math.max(1, Math.min(page.cols, w)); h = Math.max(1, Math.min(page.rows, h));
    var to = { x: Math.max(0, Math.min(page.cols - w, x)), y: Math.max(0, Math.min(page.rows - h, y)), w: w, h: h };
    var others = page.tiles.filter(function (o) { return o !== tile; });
    var pushed = others.filter(function (o) { return hits(to, o); }).sort(function (a, b) { return b.w * b.h - a.w * a.h; });
    var settled = others.filter(function (o) { return pushed.indexOf(o) < 0; }).concat([to]), moves = [];
    for (var i = 0; i < pushed.length; i++) {
      var o = pushed[i], back = { x: o.x + tile.x - to.x, y: o.y + tile.y - to.y, w: o.w, h: o.h };
      var spot = free(page, back, settled) ? back : nearest(page, o, settled);
      if (!spot) { return false; }
      settled.push(spot); moves.push(spot);
    }
    moves.forEach(function (spot, n) { pushed[n].x = spot.x; pushed[n].y = spot.y; });
    tile.x = to.x; tile.y = to.y; tile.w = to.w; tile.h = to.h;
    return true;
  }
  /* Resizes a tile where it stands. On a full page there is no gap to push the others into, so the page gets another row. */
  function resize(page, tile, w, h) {
    var rows = page.rows;
    do {
      if (place(page, tile, tile.x, tile.y, Math.min(page.cols - tile.x, w), Math.min(page.rows - tile.y, h))) { return true; }
      page.rows++;
    } while (page.rows <= 12);
    page.rows = rows;
    return false;
  }
  /* Takes back empty rows at the bottom, down to what the page had before. */
  function trim(page, least) {
    function used(row) { return page.tiles.some(function (t) { return t.y + t.h > row; }); }
    while (page.rows > least && !used(page.rows - 1)) { page.rows--; }
  }
  /* Moves a tile to the first gap on another page. */
  function send(from, to, tile) {
    var spot = nearest(to, { x: 0, y: 0, w: tile.w, h: tile.h }, to.tiles);
    if (!spot) { return false; }
    from.tiles.splice(from.tiles.indexOf(tile), 1); to.tiles.push(tile);
    tile.x = spot.x; tile.y = spot.y;
    return true;
  }
  return { place: place, resize: resize, trim: trim, send: send };
}());

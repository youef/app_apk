"use strict";
const assert = require("node:assert/strict");
const fs = require("node:fs");
const html = fs.readFileSync("web/torrent.html", "utf8");
const js = fs.readFileSync("web/js/torrent.js", "utf8");
const css = fs.readFileSync("web/css/torrent.css", "utf8");
const docs = fs.readFileSync("docs/WEBTORRENT_PLAYER.md", "utf8");
for (const id of ["video", "subtitleTrack", "subtitleInput", "captionToggle", "resumeButton", "torrentFileInput", "magnetInput"]) {
  assert.match(html, new RegExp('id="' + id + '"'), "missing player control: " + id);
}
for (const feature of ["function applySubtitle", "function setSourceKey", "function saveResume", "video.addEventListener(\"timeupdate\"", "document.addEventListener(\"keydown\"", "torrent:\"+torrent.infoHash", "cleanPrevious();objectUrl=URL.createObjectURL(f);setSourceKey(null)"]) {
  assert.ok(js.includes(feature), "missing player feature: " + feature);
}
assert.match(js, /WEBVTT\\n\\n/);
assert.match(js, /\\d\{2\}:\\d\{2\}:\\d\{2\}/);
assert.match(css, /\.resume-btn/);
assert.match(docs, /VTT وSRT/);
assert.match(html, /اختصارات/);
console.log("PASS: torrent player subtitles, resume, shortcuts and controls are wired.");

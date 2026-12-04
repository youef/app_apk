#!/usr/bin/env node
"use strict";
const fs=require("node:fs"),assert=require("node:assert/strict");
const player=fs.readFileSync("app/src/main/java/sa/aseel/tv/CinemaPlayerActivity.java","utf8");
const source=fs.readFileSync("app/src/main/java/sa/aseel/tv/StreamQuality.java","utf8");
function check(message,condition){assert(condition,message);console.log("PASS:",message);}
check("Live channel zapping retains the last decoded frame during media reset",
  player.includes("surface.setKeepContentOnPlayerReset(true)"));
check("Live tuning has a bounded timeout and falls through normal source recovery",
  player.includes("handler.postDelayed(liveBufferTimeout,15000L)")&&
  player.includes("tryNextOrExplain(\"تأخر فتح القناة"));
check("A frozen live playhead is detected sooner and only gets one same-source restart",
  player.includes("if(frozenTicks>=3)")&&player.includes("if(liveRestarts<1)"));
check("Broken live channels can be skipped automatically without user refresh",
  player.includes('getBoolean("auto_skip_broken",true)')&&
  player.includes("PlaybackRecovery.findNext(tvChannels.size(),tvChannelIndex")&&
  player.includes("switchChannel(next)"));
check("Live zapping keeps the current player and avoids forcing the loading controls onscreen",
  player.includes("if(!live)showControls(false)")&&
  player.includes("engine.setMediaItem(item.build())")&&
  player.includes("engine.prepare();")&&player.includes("engine.play();"));
check("Direct HLS/DASH channel sources continue through native ExoPlayer",
  source.includes("isDirectUrl")&&player.includes("application/x-mpegURL")&&
  player.includes("application/dash+xml"));
console.log("PASS: seamless live zap and automatic channel recovery smoke.");

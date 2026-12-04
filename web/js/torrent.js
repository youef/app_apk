(function(){
"use strict";
var video=document.getElementById("video"),fileInput=document.getElementById("fileInput"),torrentFileInput=document.getElementById("torrentFileInput"),urlInput=document.getElementById("urlInput"),magnetInput=document.getElementById("magnetInput"),torrentUrlInput=document.getElementById("torrentUrlInput"),placeholder=document.getElementById("placeholder"),busy=document.getElementById("busy"),busyText=document.getElementById("busyText"),status=document.getElementById("status"),mediaName=document.getElementById("mediaName"),progressBar=document.getElementById("progressBar"),playUrl=document.getElementById("playUrl"),playMagnet=document.getElementById("playMagnet"),playTorrentUrl=document.getElementById("playTorrentUrl"),torrentMeta=document.getElementById("torrentMeta");
var client=null,currentTorrent=null,objectUrl=null,statsTimer=null;
function say(message,isError){status.textContent=message;status.style.color=isError?"#ff9b9b":"#e7c27c";}
function loading(on,message){busy.hidden=!on;if(message)busyText.textContent=message;[playMagnet,playTorrentUrl].forEach(function(button){if(button)button.disabled=on;});}
function cleanPrevious(){if(statsTimer){clearInterval(statsTimer);statsTimer=null;}if(currentTorrent&&client){try{client.remove(currentTorrent.infoHash);}catch(e){}}currentTorrent=null;torrentMeta.hidden=true;video.pause();video.removeAttribute("src");video.load();if(objectUrl){URL.revokeObjectURL(objectUrl);objectUrl=null;}}
function showVideo(name){placeholder.hidden=true;mediaName.textContent=name;video.style.display="block";}
function playSource(src,name){cleanPrevious();video.src=src;showVideo(name);say("تم تحميل المصدر");video.play().catch(function(){say("اضغط تشغيل لبدء الفيديو");});}
function startTorrent(torrentId,sourceLabel){
 if(!window.WebTorrent){say("تعذر تحميل WebTorrent. تحقق من الاتصال ثم أعد تحميل الصفحة.",true);return;}
 cleanPrevious();
 if(client){try{client.destroy();}catch(e){}client=null;}
 if(WebTorrent.WEBRTC_SUPPORT===false){say("هذا المتصفح لا يدعم WebRTC اللازم لتشغيل التورنت.",true);return;}
 loading(true,"جارٍ قراءة بيانات التورنت والاتصال…");say("جارٍ الاتصال بمصدر التورنت");
 try{
  client=new WebTorrent();
  client.on("error",function(err){loading(false);say("تعذر الاتصال: "+(err.message||"خطأ غير معروف"),true);});
  client.add(torrentId,function(torrent){
   currentTorrent=torrent;
   var playable=torrent.files.filter(function(f){return /\.(mp4|webm|ogv|ogg|m4v|mov|mkv|3gp)$/i.test(f.name);});
   if(!playable.length){loading(false);say("تمت قراءة التورنت، لكن لا يوجد ملف فيديو معروف داخله",true);return;}
   playable.sort(function(a,b){return b.length-a.length;});
   var selected=playable[0];
   try{selected.renderTo(video,{autoplay:false});}catch(err){loading(false);say("تعذر تجهيز الفيديو: "+(err.message||"صيغة غير مدعومة"),true);return;}
   showVideo(selected.name);loading(false);say("تم العثور على الفيديو — "+sourceLabel);
   torrentMeta.hidden=false;
   statsTimer=setInterval(function(){
    if(!currentTorrent)return;
    document.getElementById("downloadSpeed").textContent=(torrent.downloadSpeed/1024).toFixed(1)+" KB/s";
    document.getElementById("torrentProgress").textContent=(torrent.progress*100).toFixed(1)+"%";
    document.getElementById("peerCount").textContent=String(torrent.numPeers);
    progressBar.style.width=(torrent.progress*100).toFixed(1)+"%";
   },1000);
   torrent.on("done",function(){say("اكتمل تنزيل أجزاء الملف");});
   torrent.on("error",function(err){say("خطأ في التورنت: "+(err.message||"تعذر قراءة البيانات"),true);});
  });
 }catch(e){loading(false);say("تعذر بدء WebTorrent: "+(e.message||"خطأ غير معروف"),true);}
}
fileInput.addEventListener("change",function(){var f=fileInput.files&&fileInput.files[0];if(!f)return;cleanPrevious();objectUrl=URL.createObjectURL(f);playSource(objectUrl,f.name);});
torrentFileInput.addEventListener("change",function(){var f=torrentFileInput.files&&torrentFileInput.files[0];if(!f)return;if(!/\.torrent$/i.test(f.name)){say("اختر ملفًا بامتداد .torrent",true);return;}if(!window.WebTorrent){say("تعذر تحميل WebTorrent",true);return;}var reader=new FileReader();reader.onload=function(){startTorrent(new Uint8Array(reader.result),f.name);};reader.onerror=function(){say("تعذرت قراءة ملف التورنت",true);};reader.readAsArrayBuffer(f);});
playUrl.addEventListener("click",function(){var value=urlInput.value.trim();if(!/^https?:\/\//i.test(value)){say("أدخل رابط HTTP أو HTTPS صحيحًا",true);return;}try{var u=new URL(value);if(u.protocol!=="https:"&&u.protocol!=="http:")throw new Error();playSource(u.href,u.pathname.split("/").pop()||"فيديو من رابط");}catch(e){say("الرابط غير صالح",true);}});
playTorrentUrl.addEventListener("click",function(){var value=torrentUrlInput.value.trim();if(!/^https?:\/\//i.test(value)){say("أدخل رابط HTTP أو HTTPS لملف .torrent",true);return;}try{var u=new URL(value);if(u.protocol!=="https:"&&u.protocol!=="http:")throw new Error();startTorrent(u.href,"ملف .torrent من رابط");}catch(e){say("رابط ملف التورنت غير صالح",true);}});
playMagnet.addEventListener("click",function(){var magnet=magnetInput.value.trim();if(!/^magnet:\?/i.test(magnet)){say("أدخل رابط Magnet صحيحًا",true);return;}startTorrent(magnet,"Magnet");});
video.addEventListener("error",function(){if(video.error)say("تعذر تشغيل الملف. قد يكون الترميز غير مدعوم أو الرابط يمنع التشغيل.",true);});
var zone=document.getElementById("dropZone");zone.addEventListener("dragover",function(e){e.preventDefault();zone.style.outline="2px solid #e7c27c";});zone.addEventListener("dragleave",function(){zone.style.outline="";});zone.addEventListener("drop",function(e){e.preventDefault();zone.style.outline="";var f=e.dataTransfer.files&&e.dataTransfer.files[0];if(f&&f.type.indexOf("video/")===0){fileInput.files=e.dataTransfer.files;fileInput.dispatchEvent(new Event("change"));}});
window.addEventListener("beforeunload",function(){cleanPrevious();if(client)try{client.destroy();}catch(e){}});
video.addEventListener("loadedmetadata",function(){placeholder.hidden=true;});
})();
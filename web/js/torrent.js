(function(){
"use strict";
var video=document.getElementById("video"),fileInput=document.getElementById("fileInput"),torrentFileInput=document.getElementById("torrentFileInput"),urlInput=document.getElementById("urlInput"),magnetInput=document.getElementById("magnetInput"),torrentUrlInput=document.getElementById("torrentUrlInput"),placeholder=document.getElementById("placeholder"),busy=document.getElementById("busy"),busyText=document.getElementById("busyText"),status=document.getElementById("status"),mediaName=document.getElementById("mediaName"),progressBar=document.getElementById("progressBar"),playUrl=document.getElementById("playUrl"),playMagnet=document.getElementById("playMagnet"),playTorrentUrl=document.getElementById("playTorrentUrl"),torrentMeta=document.getElementById("torrentMeta"),torrentFileSelect=document.getElementById("torrentFileSelect"),torrentFilesBox=document.getElementById("torrentFilesBox");
var client=null,currentTorrent=null,objectUrl=null,subtitleUrl=null,statsTimer=null,metadataTimer=null,selectedFiles=[],activeSourceKey=null,resumePoint=0,lastResumeWrite=0;
var subtitleInput=document.getElementById("subtitleInput"),subtitleTrack=document.getElementById("subtitleTrack"),captionToggle=document.getElementById("captionToggle"),resumeButton=document.getElementById("resumeButton");
var WEBRTC_TRACKERS=["wss://tracker.openwebtorrent.com","wss://tracker.btorrent.xyz"];

var backendBaseInput=document.getElementById("backendBaseInput"),backendApiKeyInput=document.getElementById("backendApiKeyInput"),playBackendMagnet=document.getElementById("playBackendMagnet"),backendFileSelect=document.getElementById("backendFileSelect"),backendPollTimer=null,backendJobId=null,playbackActions=document.getElementById("playbackActions"),copyStreamButton=document.getElementById("copyStreamButton"),downloadStreamLink=document.getElementById("downloadStreamLink"),backendCompatibilityNote=document.getElementById("backendCompatibilityNote"),activeBackendStreamUrl="";
if(backendBaseInput){try{backendBaseInput.value=localStorage.getItem("alezz.backend.url")||"";backendApiKeyInput.value=localStorage.getItem("alezz.backend.key")||"";}catch(e){}}
function backendBase(){var value=(backendBaseInput&&backendBaseInput.value||"").trim();if(value.endsWith("/"))value=value.slice(0,-1);if(value.indexOf("https://")!==0)throw new Error("أدخل رابط Render بصيغة https://…onrender.com");try{new URL(value);}catch(e){throw new Error("رابط Backend غير صالح");}try{localStorage.setItem("alezz.backend.url",value);}catch(e){}return value;}
function backendHeaders(){var key=(backendApiKeyInput&&backendApiKeyInput.value||"").trim();if(!key)throw new Error("أدخل مفتاح API الخاص بالخادم");try{localStorage.setItem("alezz.backend.key",key);}catch(e){}return {"X-API-Key":key};}
function stopBackendPoll(){if(backendPollTimer){clearInterval(backendPollTimer);backendPollTimer=null;}}
function playbackHint(name){var ext=(String(name).match(/\.([a-z0-9]+)$/i)||[])[1]||"";ext=ext.toLowerCase();if(ext==="mkv")return "صيغة MKV لا تعمل في كثير من المتصفحات، وقد يكون ترميز HEVC/x265 غير مدعوم. استخدم VLC عبر رابط البث أدناه.";if(ext==="mov"||ext==="m4v")return "دعم هذه الصيغة يعتمد على الترميز والجهاز. إذا تعذر التشغيل، افتح رابط البث في VLC.";return "إذا ظهر خطأ فك ترميز، فالمتصفح أو الجهاز لا يدعم ترميز هذا الملف. جرّب VLC عبر رابط البث.";}
function showBackendPlaybackActions(url,name){activeBackendStreamUrl=url;if(playbackActions)playbackActions.hidden=false;if(downloadStreamLink){downloadStreamLink.href=url+(url.indexOf("?")>=0?"&":"?")+"download=1";downloadStreamLink.download=String(name||"video").split(/[\\/]/).pop();}if(backendCompatibilityNote)backendCompatibilityNote.textContent=playbackHint(name);}
function hideBackendPlaybackActions(){activeBackendStreamUrl="";if(playbackActions)playbackActions.hidden=true;}
async function copyText(value){try{if(navigator.clipboard&&window.isSecureContext){await navigator.clipboard.writeText(value);return true;}}catch(e){}try{var area=document.createElement("textarea");area.value=value;area.style.position="fixed";area.style.opacity="0";document.body.appendChild(area);area.select();var ok=document.execCommand("copy");area.remove();return ok;}catch(e){return false;}}
if(copyStreamButton)copyStreamButton.addEventListener("click",async function(){if(!activeBackendStreamUrl)return;var ok=await copyText(activeBackendStreamUrl);say(ok?"تم نسخ رابط البث. افتح VLC ثم «فتح موقع شبكة» والصقه.":"تعذر النسخ تلقائيًا؛ حاول النسخ من الرابط يدويًا.",!ok);});
async function releaseBackendJob(base,id){if(!id)return;try{await fetch(base+"/api/torrents/"+encodeURIComponent(id),{method:"DELETE",headers:backendHeaders(),cache:"no-store"});}catch(e){}if(backendJobId===id)backendJobId=null;}
async function pollBackend(base,id){
 stopBackendPoll();var attempts=0,finished=false;
 async function tick(){
  if(finished)return;
  attempts++;
  try{
   var response=await fetch(base+"/api/torrents/"+encodeURIComponent(id),{cache:"no-store",headers:backendHeaders()});
   if(!response.ok)throw new Error("Backend HTTP "+response.status);
   var data=await response.json();
   document.getElementById("peerCount").textContent=String(data.peers||0);
   document.getElementById("downloadSpeed").textContent=formatBytes(data.download_speed||0)+"/s";
   document.getElementById("torrentProgress").textContent=(data.progress||0).toFixed(1)+"%";
   torrentMeta.hidden=false;
   if(data.error&&data.state==="error")throw new Error(data.error);
   if(Array.isArray(data.files)&&data.files.length){
    finished=true;stopBackendPoll();loading(false);
    var videos=data.files.filter(function(file){return /\.(mp4|m4v|mov|webm|mkv|ogv|ogg)$/i.test(file.name);});
    if(!videos.length)throw new Error("اكتملت بيانات التورنت لكن لم يظهر ملف فيديو");
    backendFileSelect.innerHTML="";
    videos.forEach(function(file){var option=document.createElement("option");option.value=String(file.index);option.textContent=file.name+" — "+formatBytes(file.size);backendFileSelect.appendChild(option);});
    backendFileSelect.hidden=videos.length<2;
    function playSelected(){
     var selected=videos.find(function(file){return String(file.index)===backendFileSelect.value;})||videos[0];
     var src=base+"/api/torrents/"+encodeURIComponent(id)+"/files/"+selected.index+"/stream?stream_key="+encodeURIComponent(data.stream_key);
     cleanPrevious();backendJobId=id;video.src=src;showVideo(selected.name);setSourceKey("backend:"+id+":"+selected.index);showBackendPlaybackActions(src,selected.name);
     say("تم جلب بيانات الملف من Python Backend — جارٍ انتظار أجزاء الفيديو");
     video.play().catch(function(){say("الملف جاهز؛ اضغط تشغيل لبدء البث");});
    }
    backendFileSelect.onchange=playSelected;backendFileSelect.value=String(videos[0].index);playSelected();
    return;
   }
   say("Backend: "+(data.state==="metadata"?"جارٍ قراءة البيانات":"جارٍ الاتصال بالأقران")+" — "+(data.peers||0)+" أقران");
   if(attempts>240){finished=true;stopBackendPoll();loading(false);say("انتهت مهلة انتظار بيانات التورنت من الخادم",true);}
  }catch(error){finished=true;stopBackendPoll();loading(false);say("خطأ Backend: "+(error.message||error),true);}
 }
 await tick();if(!finished)backendPollTimer=setInterval(tick,2000);
}
async function startBackendMagnet(){
 var magnet=magnetInput.value.trim();if(!/^magnet:\?/i.test(magnet)){say("أدخل رابط Magnet صحيحًا",true);return;}
 var base;try{base=backendBase();}catch(e){say(e.message,true);return;}
 stopBackendPoll();var previousJob=backendJobId;backendJobId=null;if(previousJob){try{await fetch(base+"/api/torrents/"+encodeURIComponent(previousJob),{method:"DELETE",headers:backendHeaders(),cache:"no-store"});}catch(e){}}cleanPrevious();loading(true,"جارٍ إرسال رابط Magnet إلى Python Backend…");
 try{
  var response=await fetch(base+"/api/torrents",{method:"POST",headers:Object.assign({"Content-Type":"application/json"},backendHeaders()),body:JSON.stringify({magnet:magnet})});
  var data=await response.json().catch(function(){return {};});
  if(!response.ok)throw new Error(data.detail||("Backend HTTP "+response.status));
  backendJobId=data.id;rememberBackendMagnet(magnet,magnetLabel(magnet));refreshBackendJobs();say("وصل الرابط إلى الخادم — جارٍ قراءة بيانات التورنت");await pollBackend(base,data.id);
 }catch(e){loading(false);say("تعذر الاتصال بـ Python Backend: "+(e.message||e),true);}
}
if(playBackendMagnet)playBackendMagnet.addEventListener("click",startBackendMagnet);

var backendJobsList=document.getElementById("backendJobsList"),refreshBackendJobsButton=document.getElementById("refreshBackendJobs");
function readBackendHistory(){try{var value=JSON.parse(localStorage.getItem("alezz.torrent.history.v1")||"[]");return Array.isArray(value)?value:[];}catch(e){return [];}}
function writeBackendHistory(items){try{localStorage.setItem("alezz.torrent.history.v1",JSON.stringify(items.slice(0,30)));}catch(e){}}
function magnetLabel(magnet){try{var match=String(magnet||"").match(/[?&]dn=([^&]+)/i);if(match)return decodeURIComponent(match[1].replace(/\+/g," "));}catch(e){}return "تورنت محفوظ";}
function rememberBackendMagnet(magnet,label){var items=readBackendHistory().filter(function(item){return item.magnet!==magnet;});items.unshift({magnet:magnet,label:label||magnetLabel(magnet),updatedAt:Date.now()});writeBackendHistory(items);}
function removeBackendHistory(magnet){writeBackendHistory(readBackendHistory().filter(function(item){return item.magnet!==magnet;}));}
function jobStateLabel(item){if(item.state==="metadata")return "قراءة البيانات";if(item.state==="downloading")return "نشط / جارٍ التنزيل";if(item.state==="error")return "خطأ";return item.state||"نشط";}
function renderBackendJobs(activeItems){
 if(!backendJobsList)return;
 var history=readBackendHistory(),activeMagnets={};
 (activeItems||[]).forEach(function(item){if(item.magnet)activeMagnets[item.magnet]=true;});
 backendJobsList.innerHTML="";
 var rows=(activeItems||[]).map(function(item){return {active:true,item:item,magnet:item.magnet||"",label:item.name||magnetLabel(item.magnet)};});
 history.forEach(function(item){if(!activeMagnets[item.magnet])rows.push({active:false,item:item,magnet:item.magnet,label:item.label||magnetLabel(item.magnet)});});
 if(!rows.length){var empty=document.createElement("p");empty.className="jobs-empty";empty.textContent="لا توجد طلبات نشطة أو روابط محفوظة حتى الآن.";backendJobsList.appendChild(empty);return;}
 rows.forEach(function(row){
  var card=document.createElement("div");card.className="backend-job";
  var top=document.createElement("div");top.className="backend-job__top";
  var name=document.createElement("div");name.className="backend-job__name";name.textContent=row.label;
  var state=document.createElement("span");state.className="backend-job__state";state.textContent=row.active?jobStateLabel(row.item):"محفوظ — غير نشط";
  top.appendChild(name);top.appendChild(state);card.appendChild(top);
  var meta=document.createElement("div");meta.className="backend-job__meta";
  if(row.active){var p=Number(row.item.progress||0).toFixed(1);meta.textContent="التقدم "+p+"% · الأقران "+(row.item.peers||0)+" · السرعة "+formatBytes(row.item.download_speed||0)+"/s";}
  else{meta.textContent="آخر حفظ: "+new Date(row.item.updatedAt||Date.now()).toLocaleString("ar");}
  card.appendChild(meta);
  var actions=document.createElement("div");actions.className="backend-job__actions";
  var play=document.createElement("button");play.type="button";play.className="job-play";play.textContent=row.active?"تشغيل الطلب":"إعادة تشغيل الرابط";
  play.addEventListener("click",function(){if(row.active)openExistingBackendJob(row.item.id);else{magnetInput.value=row.magnet;startBackendMagnet();}});
  var del=document.createElement("button");del.type="button";del.className="job-delete";del.textContent=row.active?"حذف الطلب":"حذف من السجل";
  del.addEventListener("click",function(){deleteBackendHistoryRow(row);});
  actions.appendChild(play);actions.appendChild(del);card.appendChild(actions);backendJobsList.appendChild(card);
 });
}
async function refreshBackendJobs(){
 if(!backendJobsList)return;
 try{
  var base=backendBase(),response=await fetch(base+"/api/torrents",{cache:"no-store",headers:backendHeaders()});
  if(!response.ok)throw new Error("HTTP "+response.status);
  var data=await response.json();renderBackendJobs(Array.isArray(data.items)?data.items:[]);
 }catch(e){if(backendJobsList&&!backendJobsList.children.length){var empty=document.createElement("p");empty.className="jobs-empty";empty.textContent="تعذر جلب الطلبات: "+(e.message||e);backendJobsList.appendChild(empty);}say("تعذر تحديث قائمة التورنت: "+(e.message||e),true);}
}
async function openExistingBackendJob(id){
 var base;try{base=backendBase();}catch(e){say(e.message,true);return;}
 stopBackendPoll();cleanPrevious();backendJobId=id;loading(true,"جارٍ استعادة طلب التورنت…");say("جارٍ استعادة الطلب النشط من الخادم");await pollBackend(base,id);
}
async function deleteBackendHistoryRow(row){
 var base;try{base=backendBase();}catch(e){say(e.message,true);return;}
 if(row.active){
  try{var response=await fetch(base+"/api/torrents/"+encodeURIComponent(row.item.id),{method:"DELETE",headers:backendHeaders(),cache:"no-store"});if(!response.ok)throw new Error("HTTP "+response.status);
   if(backendJobId===row.item.id){stopBackendPoll();backendJobId=null;cleanPrevious();video.pause();video.removeAttribute("src");video.load();placeholder.hidden=false;mediaName.textContent="لم يتم اختيار فيديو";}
  }catch(e){say("تعذر حذف الطلب: "+(e.message||e),true);return;}
 }
 if(row.magnet)removeBackendHistory(row.magnet);
 await refreshBackendJobs();say(row.active?"تم حذف الطلب وإيقافه على الخادم":"تم حذف الرابط من السجل");
}
if(refreshBackendJobsButton)refreshBackendJobsButton.addEventListener("click",refreshBackendJobs);
if(backendBaseInput&&backendApiKeyInput&&backendBaseInput.value&&backendApiKeyInput.value){refreshBackendJobs();setInterval(refreshBackendJobs,15000);}


function say(message,isError){status.textContent=message;status.style.color=isError?"#ff9b9b":"#e7c27c";}
function clearSubtitle(){if(subtitleTrack){subtitleTrack.removeAttribute("src");try{subtitleTrack.track.mode="disabled";}catch(e){}}if(subtitleUrl){URL.revokeObjectURL(subtitleUrl);subtitleUrl=null;}if(captionToggle)captionToggle.hidden=true;}
function setSourceKey(key){
 activeSourceKey=key||null;resumePoint=0;if(resumeButton)resumeButton.hidden=true;if(!activeSourceKey)return;
 try{
  var saved=JSON.parse(localStorage.getItem("alezz.player.resume.v1")||"{}");
  if(saved&&saved.key){var legacy={};legacy[saved.key]={time:saved.time,updatedAt:saved.updatedAt};saved=legacy;}
  var point=saved&&saved[activeSourceKey];
  if(point&&Number(point.time)>5&&Date.now()-Number(point.updatedAt)<2592000000){resumePoint=Number(point.time);resumeButton.hidden=false;resumeButton.textContent="استئناف عند "+formatTime(resumePoint);}
 }catch(e){}
}
function formatTime(seconds){seconds=Math.max(0,Math.floor(Number(seconds)||0));var h=Math.floor(seconds/3600),m=Math.floor(seconds%3600/60),s=seconds%60;return h? h+":"+String(m).padStart(2,"0")+":"+String(s).padStart(2,"0"):m+":"+String(s).padStart(2,"0");}
function saveResume(force){
 if(!activeSourceKey||!Number.isFinite(video.currentTime)||!Number.isFinite(video.duration)||video.duration<10)return;
 if(!force&&Date.now()-lastResumeWrite<4000)return;
 lastResumeWrite=Date.now();
 try{
  var map=JSON.parse(localStorage.getItem("alezz.player.resume.v1")||"{}");
  if(!map||typeof map!=="object")map={};
  if(map.key){var legacy={};legacy[map.key]={time:map.time,updatedAt:map.updatedAt};map=legacy;}
  if(video.currentTime>video.duration-12)delete map[activeSourceKey];
  else if(video.currentTime>5)map[activeSourceKey]={time:video.currentTime,updatedAt:Date.now()};
  Object.keys(map).forEach(function(key){if(!map[key]||Date.now()-Number(map[key].updatedAt)>2592000000)delete map[key];});
  localStorage.setItem("alezz.player.resume.v1",JSON.stringify(map));
  if(video.currentTime>video.duration-12&&resumeButton)resumeButton.hidden=true;
 }catch(e){}
}
function applySubtitle(file){
 if(!file)return;
 if(!/\.(vtt|srt)$/i.test(file.name)){say("اختر ملف ترجمة VTT أو SRT",true);return;}
 var reader=new FileReader();
 reader.onload=function(){
  var raw=String(reader.result||"").replace(/^\uFEFF/,"");
  var vtt=/^WEBVTT(?:\s|$)/i.test(raw)?raw:"WEBVTT\n\n"+raw.replace(/(\d{2}:\d{2}:\d{2}),(\d{3})/g,"$1.$2");
  clearSubtitle();
  subtitleUrl=URL.createObjectURL(new Blob([vtt],{type:"text/vtt;charset=utf-8"}));
  subtitleTrack.src=subtitleUrl;
  captionToggle.hidden=false;
  captionToggle.textContent="إظهار الترجمة";
  try{subtitleTrack.track.mode="hidden";}catch(e){}
  say("تم تحميل الترجمة: "+file.name+" — اضغط إظهار الترجمة");
 };
 reader.onerror=function(){say("تعذرت قراءة ملف الترجمة",true);};
 reader.readAsText(file,"UTF-8");
}
function loading(on,message){busy.hidden=!on;if(message)busyText.textContent=message;[playMagnet,playTorrentUrl].forEach(function(button){if(button)button.disabled=on;});}
function cleanPrevious(){
 stopBackendPoll();hideBackendPlaybackActions();clearSubtitle();setSourceKey(null);
 if(statsTimer){clearInterval(statsTimer);statsTimer=null;}
 if(metadataTimer){clearTimeout(metadataTimer);metadataTimer=null;}
 if(client){try{client.destroy();}catch(e){}client=null;}
 currentTorrent=null;selectedFiles=[];torrentMeta.hidden=true;torrentFilesBox.hidden=true;
 if(torrentFileSelect)torrentFileSelect.innerHTML="";
 video.pause();video.removeAttribute("src");video.load();
 if(objectUrl){URL.revokeObjectURL(objectUrl);objectUrl=null;}
 progressBar.style.width="0%";
}
function showVideo(name){placeholder.hidden=true;mediaName.textContent=name;video.style.display="block";}
function playSource(src,name,sourceKey){cleanPrevious();setSourceKey(sourceKey);video.src=src;showVideo(name);say("تم تحميل المصدر");video.play().catch(function(){say("اضغط تشغيل لبدء الفيديو");});}
function isVideoFile(file){return /\.(mp4|webm|ogv|ogg|m4v|mov|mkv|3gp|m4a|mp3)$/i.test(file.name);}
function renderFile(file){
 if(!file)return;
 cleanRenderedSource();
 showVideo(file.name);say("جارٍ تجهيز "+file.name+"…");
 try{
  if(typeof file.renderTo==="function"){
   file.renderTo(video,{autoplay:false},function(err){
    if(err)renderBlobFallback(file,err);
    else say("الفيديو جاهز — اضغط تشغيل");
   });
   return;
  }
 }catch(err){renderBlobFallback(file,err);return;}
 renderBlobFallback(file,null);
}
function cleanRenderedSource(){
 video.pause();video.removeAttribute("src");video.load();
 if(objectUrl){URL.revokeObjectURL(objectUrl);objectUrl=null;}
}
function renderBlobFallback(file,previousError){
 say("جارٍ تجهيز الملف للتشغيل… قد يستغرق ذلك وقتًا للملفات الكبيرة");
 var blobPromise;
 try{
  if(typeof file.blob==="function")blobPromise=file.blob();
  else if(typeof file.getBlob==="function")blobPromise=new Promise(function(resolve,reject){file.getBlob(function(err,blob){if(err)reject(err);else resolve(blob);});});
  else throw new Error("واجهة تشغيل الملف غير متاحة في هذا المتصفح");
 }catch(e){say("تعذر تجهيز الفيديو: "+(e.message||"خطأ غير معروف"),true);return;}
 Promise.resolve(blobPromise).then(function(blob){
  objectUrl=URL.createObjectURL(blob);video.src=objectUrl;showVideo(file.name);
  say("اكتمل تجهيز الملف — اضغط تشغيل");
 }).catch(function(err){say("تعذر تجهيز الفيديو: "+((err&&err.message)|| (previousError&&previousError.message)||"فشل تنزيل أجزاء الملف"),true);});
}
function populateFiles(torrent){
 var videos=torrent.files.filter(isVideoFile).sort(function(a,b){return b.length-a.length;});
 selectedFiles=videos;
 if(!videos.length){loading(false);say("وصلنا إلى بيانات التورنت لكن لم نجد ملف فيديو معروفًا داخله",true);return;}
 torrentFilesBox.hidden=false;torrentFileSelect.innerHTML="";
 videos.forEach(function(file,index){
  var option=document.createElement("option");
  option.value=String(index);
  option.textContent=file.name+" — "+formatBytes(file.length);
  torrentFileSelect.appendChild(option);
 });
 torrentFileSelect.onchange=function(){var file=selectedFiles[Number(torrentFileSelect.value)];if(file){renderFile(file);setSourceKey("torrent:"+torrent.infoHash+":"+file.name);}};
 loading(false);
 say("تمت قراءة التورنت: "+videos.length+" ملف فيديو — اختر الملف المطلوب");
 renderFile(videos[0]);setSourceKey("torrent:"+torrent.infoHash+":"+videos[0].name);
 torrentMeta.hidden=false;
}
function formatBytes(bytes){
 if(!bytes)return "0 B";
 var units=["B","KB","MB","GB","TB"],i=0,n=bytes;
 while(n>=1024&&i<units.length-1){n/=1024;i++;}
 return n.toFixed(i?1:0)+" "+units[i];
}
function attachTorrentEvents(torrent){
 currentTorrent=torrent;
 torrent.on("error",function(err){loading(false);say("خطأ في التورنت: "+((err&&err.message)||"تعذر قراءة البيانات"),true);});
 torrent.on("warning",function(err){say("تنبيه من التورنت: "+((err&&err.message)||"تحقق من الاتصال"));});
 torrent.on("done",function(){say("اكتمل تنزيل أجزاء التورنت");});
 statsTimer=setInterval(function(){
  if(!currentTorrent)return;
  document.getElementById("downloadSpeed").textContent=formatBytes(torrent.downloadSpeed)+"/s";
  document.getElementById("torrentProgress").textContent=(torrent.progress*100).toFixed(1)+"%";
  document.getElementById("peerCount").textContent=String(torrent.numPeers);
  progressBar.style.width=(torrent.progress*100).toFixed(1)+"%";
  if(torrent.numPeers===0&&torrent.progress===0)say("لا يوجد أقران WebRTC حتى الآن — التورنت التقليدي قد لا يقبل الاتصال من المتصفح");
 },1500);
}
function normalizeTorrentId(torrentId){
 if(typeof torrentId!=="string"||!/^magnet:\?/i.test(torrentId))return torrentId;
 try{var parsed=new URL(torrentId);parsed.searchParams.delete("tr");WEBRTC_TRACKERS.forEach(function(tracker){parsed.searchParams.append("tr",tracker);});return parsed.href;}catch(e){return torrentId;}
}
function startTorrent(torrentId,sourceLabel){
 if(!window.WebTorrent){
  if(window.__webtorrentReady){
   loading(true,"جارٍ تحميل محرك التورنت…");say("جارٍ تجهيز محرك التورنت من مصدر بديل");
   window.__webtorrentReady.then(function(){loading(false);startTorrent(torrentId,sourceLabel);}).catch(function(err){
    loading(false);say((err&&err.message)||"تعذر تحميل محرك التورنت. تحقق من الاتصال وأعد تحميل الصفحة.",true);
   });
   return;
  }
  say("تعذر تحميل محرك التورنت. تحقق من الاتصال وأعد تحميل الصفحة.",true);return;
 }
 if(WebTorrent.WEBRTC_SUPPORT===false){say("هذا المتصفح لا يدعم WebRTC. جرّب متصفح Chrome حديثًا أو تطبيق Android الأصلي.",true);return;}
 cleanPrevious();
 if(client){try{client.destroy();}catch(e){}client=null;}
 loading(true,"جارٍ قراءة بيانات التورنت…");say("جارٍ بدء الاتصال");
 try{
  client=new WebTorrent({maxConns:80});
  client.on("error",function(err){loading(false);say("تعذر الاتصال: "+((err&&err.message)||"خطأ غير معروف"),true);});
  metadataTimer=setTimeout(function(){if(!currentTorrent){loading(false);say("انتهت مهلة قراءة بيانات التورنت. تحقق من الرابط أو جرّب تنزيل ملف .torrent وفتحه محليًا.",true);}},45000);
  client.add(normalizeTorrentId(torrentId),{announce:WEBRTC_TRACKERS},function(torrent){
   if(metadataTimer){clearTimeout(metadataTimer);metadataTimer=null;}
   attachTorrentEvents(torrent);populateFiles(torrent);
   if(sourceLabel)say("تمت قراءة المصدر: "+sourceLabel+" — بانتظار أقران WebRTC");
  });
 }catch(e){loading(false);say("تعذر بدء WebTorrent: "+((e&&e.message)||"خطأ غير معروف"),true);}
}
function startTorrentUrl(url){
 loading(true,"جارٍ تنزيل ملف التورنت وقراءته…");
 fetch(url,{method:"GET",mode:"cors",credentials:"omit",cache:"no-store"}).then(function(response){
  if(!response.ok)throw new Error("خادم التورنت أعاد HTTP "+response.status);
  var length=Number(response.headers.get("content-length")||0);
  if(length>8*1024*1024)throw new Error("حجم ملف التورنت أكبر من الحد المسموح (8 MB)");
  return response.arrayBuffer();
 }).then(function(buffer){
  if(!buffer||buffer.byteLength<20)throw new Error("الاستجابة ليست ملف تورنت صالحًا");
  if(buffer.byteLength>8*1024*1024)throw new Error("حجم ملف التورنت أكبر من 8 MB");
  startTorrent(new Uint8Array(buffer),"رابط .torrent");
 }).catch(function(err){
  loading(false);
  var message=(err&&err.message)||"تعذر تنزيل ملف التورنت";
  if(message.indexOf("Failed to fetch")>=0||message.indexOf("CORS")>=0)message="الموقع يمنع قراءة الملف من المتصفح (CORS). نزّل ملف .torrent واختره من جهازك.";
  say(message,true);
 });
}
fileInput.addEventListener("change",function(){var f=fileInput.files&&fileInput.files[0];if(!f)return;cleanPrevious();objectUrl=URL.createObjectURL(f);setSourceKey(null);video.src=objectUrl;showVideo(f.name);say("تم تحميل المصدر");video.play().catch(function(){say("اضغط تشغيل لبدء الفيديو");});});
torrentFileInput.addEventListener("change",function(){
 var f=torrentFileInput.files&&torrentFileInput.files[0];if(!f)return;
 if(!/\.torrent$/i.test(f.name)){say("اختر ملفًا بامتداد .torrent",true);return;}
 if(f.size>8*1024*1024){say("ملف التورنت أكبر من الحد المسموح (8 MB)",true);return;}
 var reader=new FileReader();reader.onload=function(){startTorrent(new Uint8Array(reader.result),f.name);};
 reader.onerror=function(){say("تعذرت قراءة ملف التورنت",true);};reader.readAsArrayBuffer(f);
});
playUrl.addEventListener("click",function(){
 var value=urlInput.value.trim();if(!/^https?:\/\//i.test(value)){say("أدخل رابط HTTP أو HTTPS صحيحًا",true);return;}
 try{var u=new URL(value);playSource(u.href,u.pathname.split("/").pop()||"فيديو من رابط","url:"+u.href);}catch(e){say("الرابط غير صالح",true);}
});
playTorrentUrl.addEventListener("click",function(){
 var value=torrentUrlInput.value.trim();if(!/^https?:\/\//i.test(value)){say("أدخل رابط HTTP أو HTTPS لملف .torrent",true);return;}
 try{var u=new URL(value);startTorrentUrl(u.href);}catch(e){say("رابط ملف التورنت غير صالح",true);}
});
playMagnet.addEventListener("click",function(){var magnet=magnetInput.value.trim();if(!/^magnet:\?/i.test(magnet)){say("أدخل رابط Magnet صحيحًا",true);return;}startTorrent(magnet,"Magnet");});
video.addEventListener("error",function(){if(!video.error)return;var code=video.error.code,message=code===2?"حدث خطأ في نقل البيانات أو انقطع اتصال البث. تحقق من اتصالك ثم أعد المحاولة.":code===3?"وصلت بيانات الفيديو لكن تعذر فك ترميزها؛ غالبًا الصيغة أو الترميز غير مدعوم على هذا الجهاز.":code===4?"المتصفح لا يتعرف على صيغة الملف أو نوعه.":"تعذر تشغيل الفيديو.";if(activeBackendStreamUrl&&backendCompatibilityNote)backendCompatibilityNote.textContent=message+" "+(backendCompatibilityNote.textContent||"");say(message+" "+(activeBackendStreamUrl?"استخدم رابط VLC أدناه.":"جرّب صيغة MP4 بترميز H.264."),true);});
video.addEventListener("timeupdate",function(){saveResume(false);});
video.addEventListener("pause",function(){saveResume(true);});
video.addEventListener("ended",function(){if(activeSourceKey){try{var map=JSON.parse(localStorage.getItem("alezz.player.resume.v1")||"{}");delete map[activeSourceKey];localStorage.setItem("alezz.player.resume.v1",JSON.stringify(map));}catch(e){}}if(resumeButton)resumeButton.hidden=true;});
if(resumeButton)resumeButton.addEventListener("click",function(){if(resumePoint>0&&Number.isFinite(video.duration)){video.currentTime=Math.min(resumePoint,Math.max(0,video.duration-1));resumePoint=0;resumeButton.hidden=true;video.play().catch(function(){});say("تم استئناف المشاهدة");}});
if(subtitleInput)subtitleInput.addEventListener("change",function(){var f=subtitleInput.files&&subtitleInput.files[0];if(f)applySubtitle(f);});
if(captionToggle)captionToggle.addEventListener("click",function(){try{var showing=subtitleTrack.track.mode==="showing";subtitleTrack.track.mode=showing?"hidden":"showing";captionToggle.textContent=showing?"إظهار الترجمة":"إخفاء الترجمة";}catch(e){say("هذا المتصفح لا يدعم عرض الترجمة هنا",true);}});
document.addEventListener("keydown",function(e){var tag=(e.target&&e.target.tagName||"").toLowerCase();if(tag==="input"||tag==="textarea"||tag==="select"||e.altKey||e.ctrlKey||e.metaKey)return;var k=e.key.toLowerCase();if(k===" "){e.preventDefault();if(video.paused)video.play().catch(function(){});else video.pause();}else if(k==="arrowright"){e.preventDefault();if(Number.isFinite(video.duration))video.currentTime=Math.min(video.duration,video.currentTime+10);}else if(k==="arrowleft"){e.preventDefault();video.currentTime=Math.max(0,video.currentTime-10);}else if(k==="m"){video.muted=!video.muted;}else if(k==="f"){if(document.fullscreenElement)document.exitFullscreen().catch(function(){});else if(video.requestFullscreen)video.requestFullscreen().catch(function(){});}});
var zone=document.getElementById("dropZone");
zone.addEventListener("dragover",function(e){e.preventDefault();zone.style.outline="2px solid #e7c27c";});
zone.addEventListener("dragleave",function(){zone.style.outline="";});
zone.addEventListener("drop",function(e){
 e.preventDefault();zone.style.outline="";
 var f=e.dataTransfer.files&&e.dataTransfer.files[0];if(!f)return;
 if(/\.torrent$/i.test(f.name)){torrentFileInput.files=e.dataTransfer.files;torrentFileInput.dispatchEvent(new Event("change"));}
 else if(/\.(vtt|srt)$/i.test(f.name)){applySubtitle(f);}
 else if(f.type.indexOf("video/")===0||isVideoFile(f)){fileInput.files=e.dataTransfer.files;fileInput.dispatchEvent(new Event("change"));}
});
window.addEventListener("beforeunload",function(){cleanPrevious();if(client)try{client.destroy();}catch(e){}});
video.addEventListener("loadedmetadata",function(){placeholder.hidden=true;if(activeBackendStreamUrl)say("تم التعرف على بيانات الفيديو — جارٍ تحميل أجزاء التشغيل");});
})();
const fs=require("fs"),assert=require("assert");
const read=p=>fs.readFileSync(p,"utf8");
const home=read("app/src/main/java/sa/aseel/tv/TVHomeActivity.java");
const post=read("app/src/main/java/sa/aseel/tv/PosterLoader.java");
const grad=read("app/build.gradle");
const manifest=read("app/src/main/AndroidManifest.xml");
const workflow=read(".github/workflows/android-huidi-kitkat.yml");
for(const token of ["DeviceCapacity.isConstrained(this)","cardGridStep=18","browsePageSize=18","liveGuideStep=24","onLowMemory()","onTrimMemory(int level)"])assert(home.includes(token),token);
assert(home.includes("new LinearLayout.LayoutParams(dp(112),dp(63))"),
  "live channel guide uses a larger 16:9 preview image");
assert(home.includes("LinearLayout.LayoutParams outer=space(-1,dp(100),4)"),
  "live channel cards have enough height for readable artwork");
assert(home.includes("Google TV-style top navigation"),
  "home and section navigation is redesigned for remote-first TV use");
assert(home.includes("مساء السينما") && home.includes("تصفّح العز"),
  "home screen uses the cinematic discovery layout");
assert(home.includes("اختيارات العز") && home.includes("أحدث الأفلام") &&
  home.includes("مسلسلات تستحق المشاهدة"),
  "home screen contains curated horizontal content shelves");
assert(home.includes("Full-width cinematic detail hero") &&
  home.includes("قد يعجبك أيضاً"),
  "content details include a cinematic hero and related titles");
assert(home.includes("dp(wide?176:159)") &&
  home.includes("dp(wide?260:241)"),
  "horizontal TV shelves use larger poster cards");
assert(workflow.includes('workflow_run:') &&
  workflow.includes('Al Ezz TV — Stable signed release and in-app updates'),
  "Huidi build waits for the signed stable release workflow");
assert(workflow.includes("ref: main"),
  "Huidi build reads the stable manifest after it has been updated");
assert(post.includes("SDK_INT<=19?480:720"));
assert(post.includes("SDK_INT<=19?1:2"));
assert(grad.includes("huidi-armv7"));
assert(manifest.includes('android:minSdkVersion="19"'));
assert(read("scripts/verify_apk.py").includes('ABI_MODE=="huidi-armv7"'));
console.log("PASS Huidi Android 4.4.4 low-RAM and ARMv7 profile");

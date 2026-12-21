// node native/tests/web_media.cjs
const assert = require("node:assert/strict");
const fs = require("node:fs");
const vm = require("node:vm");
const scanner = fs.readFileSync(__dirname + "/../resources/web/media.js", "utf8");
const template = fs.readFileSync(__dirname + "/../resources/web/example.js", "utf8");
const host = "video.example.org";
const base = "https://" + host;
function element(src, top = 0) {
  return {
    paused: true, currentTime: 12, duration: 40, style: {}, playbackRate: 1,
    getAttribute: name => name === "data-source" ? src : null,
    getBoundingClientRect: () => ({left:24, width:320, height:180, top, bottom:top+180}),
    querySelectorAll: () => [], textTracks:[{kind:"captions",mode:"disabled"}],
    play() { this.paused = false; return Promise.resolve(); },
    pause() { this.paused = true; },
  };
}
const player = element("/lazy.m3u8?tag=29");
const media = [element("/preview.mp4", 1500), player];
const anchors = [];
const document = {baseURI:base, querySelectorAll(selector) {
  if (selector === "video,audio") return media.slice();
  if (selector === "a[data-video-url]") return anchors;
  return [];
}};
const resources = ["/other.m3u8", "javascript:alert(1)", "blob:a", "https://a:b@example.org/v.mp4", "/x.ts"];
const scope = { URL, innerHeight:800, document, location:{hostname:host,protocol:"https:"},
  performance: { getEntriesByType: () => resources.map(name => ({name})) },
  getComputedStyle: e => ({objectFit:e.style.objectFit || "contain"}) };
const scan = vm.runInNewContext(scanner, scope);
player.paused = false;
player.readyState = 4;
player.buffered = {length:2,start:i=>[0,20][i],end:i=>[14,40][i]};
assert.equal(scan({}).needsBuffer,true);
player.buffered.end = i=>[18,40][i];
assert.equal(scan({}).needsBuffer,false);
player.playbackRate = 2;
assert.equal(scan({}).needsBuffer,true);
player.currentTime = 39;
assert.equal(scan({}).needsBuffer,false);
player.seeking = true;
assert.equal(scan({}).needsBuffer,true);
player.paused = true;
assert.equal(scan({}).needsBuffer,false);
Object.assign(player,{currentTime:12,playbackRate:1,seeking:false});
let skipped = 0;
const skip = { disabled: true, style: {}, getAttribute: () => null, closest: () => null,
  matches: () => true, getBoundingClientRect: () => ({top:10,bottom:50,width:90,height:40}), click: () => skipped++ };
const query = document.querySelectorAll;
document.querySelectorAll = selector => selector.startsWith("button") ? [skip] : query(selector);
scope.getComputedStyle = e => ({visibility:"visible", objectFit:e.style.objectFit || "contain"});
scan({blockAds:true});
skip.disabled = false;
scan({});
assert.equal(skipped, 0);
scan({blockAds:true});
assert.equal(skipped, 1);
assert.equal(player.currentTime, 12);
skip.matches = () => false;
skip.textContent = "跳过广告";
scan({blockAds:true});
assert.equal(skipped, 2);
skip.textContent = "Skip intro";
scan({blockAds:true});
assert.equal(skipped, 2);
const ad = {...element("/ad.mp4"), paused:false, seekable:{length:1,end:()=>40}};
const withButtons = document.querySelectorAll;
document.querySelectorAll = selector => selector.startsWith("video[data-ad-video]") ? [ad] : withButtons(selector);
scan({});
assert.equal(ad.currentTime,12);
scan({blockAds:true});
assert.equal(ad.currentTime,40);
assert.equal(player.currentTime,12);
player.closest = () => ({getAttribute: () => JSON.stringify({video:{url:"/movie.m3u8"}})});
assert.equal(scan({}).source, base + "/movie.m3u8");
delete player.closest;
const run = (action = "", script = "", domain = host) => scan({action,host:domain,script});
assert.equal(run().source, base + "/lazy.m3u8?tag=29");
assert.deepEqual(Array.from(run().links), [base+"/lazy.m3u8?tag=29",base+"/preview.mp4",base+"/other.m3u8"]);
assert.equal(run("forward").time,22000);
assert.equal(run("back").time,12000);
assert.equal(run("fit").fit,"cover");
assert.equal(run("speed").rate,1.25);
const speed = rate => scan({action:"speed", rate});
for (const value of [0.1, 0.5, 1.25, 8, 12.5, 30]) {
  assert.equal(speed(value).rate, value);
}
for (const value of [0, -1, NaN, 30.01, Infinity]) {
  assert.equal(speed(value).rateError, true);
  assert.equal(player.playbackRate, 30);
}
player.currentSrc = base + "/movie.m3u8?quality=best";
assert.equal(scan({action:"speed",rate:3,apple:true}).rate,3);
assert.equal(scan({action:"speed",rate:3}).rate,3);
player.currentSrc = base + "/movie.mp4";
assert.equal(scan({action:"speed",rate:3,apple:true}).rate,3);
delete player.currentSrc;
speed(1.25);
assert.equal(run("cc").captions,true);
assert.equal(run("play").playing,true);
assert.equal(run("pause").playing,false);
assert.match(template, /^\/\/ @kotolia-host video\.example\.com\n/);
assert.ok(Buffer.byteLength(template) <= 65536);
const builtin = Array.from(run().links);
assert.deepEqual(Array.from(run("", template).links), builtin);
const get = player.getAttribute;
player.getAttribute = name => name === "data-video-url" ? "../extra.mp4?q=1" : get(name);
assert.deepEqual(Array.from(run("", template).links), [base+"/extra.mp4?q=1", ...builtin]);
player.getAttribute = get;
media.length = 0;
assert.equal(run("", template).error, false);
assert.deepEqual(Array.from(run("", template).links), [base+"/other.m3u8"]);
anchors.push({getAttribute: name => name === "data-video-url" ? "/linked.mkv" : null});
assert.deepEqual(Array.from(run("", template).links), [base+"/linked.mkv",base+"/other.m3u8"]);
anchors.length = 0;
media.push(element("/preview.mp4", 1500), player);
const adapter = 'return ["./custom.webm", "file:///private/file.mp4", "blob:placeholder", "./custom.webm"]';
assert.deepEqual(Array.from(run("",adapter).links),[base+"/custom.webm"]);
assert.equal(run("",adapter,"other.example.org").links.length,3);
scope.location.protocol = "http:";
assert.equal(run("",adapter).links.length,3);
scope.location.protocol = "https:";
assert.equal(run("","invalid syntax").error,true);
assert.equal(run("","throw Error()").links.length,3);
player.mediaKeys={};
assert.equal(run("",adapter).links.length,0);

// Simulate a browser that rejects rates above 8, including release during a scan.
const events = {};
const on = (type, listener) => { events[type] = listener; };
class Video {
  constructor() {
    Object.assign(this, element("/test.mp4"), {paused:false, muted:false, isConnected:true, seekable:{length:1}});
  }
  get playbackRate() { return this.speed; }
  set playbackRate(value) {
    if (value > 8) throw new Error("unsupported rate");
    this.speed = value;
  }
}
const video = new Video();
let tick, now = 0, hold, badge;
const web = vm.runInNewContext(scanner, {
  ...scope, HTMLVideoElement:Video, window:{addEventListener:on},
  document:{baseURI:base, querySelectorAll:()=>[video], addEventListener:on,
    createElement:()=>({style:{}, remove(){}}), body:{appendChild(el){badge=el;}}},
  performance:{...scope.performance, now:()=>now},
  setTimeout:fn=>{hold=fn;}, clearTimeout:()=>{hold=null;},
  setInterval:fn=>{tick=fn;}, clearInterval:()=>{tick=null;},
});
const set = rate => web({action:"speed", rate, holdSpeed:30, fastLabel:"早送り中"});
assert.equal(set(1.5).rate, 1.5);
const press = () => {
  events.pointerdown({isTrusted:true,isPrimary:true,target:video});
  hold();
};
press();
assert.equal(badge.textContent, "30×");
assert.match(badge.style.cssText, /left:184px;transform:translateX\(-50%\)/);
assert.equal(badge.ariaLabel, "30× 早送り中");
assert.equal(video.muted, true);
assert.equal(web({}).rate, 30);
now += 200;
tick();
assert.ok(video.currentTime > 17);
events.pointerup();
assert.equal(tick, null);
assert.equal(video.playbackRate, 1.5);
assert.equal(video.muted, false);
assert.equal(set(12.5).rate, 12.5);
assert.equal(set(1).rate, 1);
assert.equal(tick, null);
video.seekable.length = 0;
assert.equal(set(30).rateError, true);
assert.equal(video.playbackRate, 1);
assert.equal(video.muted, false);
console.log("Media controls, script template, lazy URLs, domain checks, override, fallback and protected video checks passed");

delete player.mediaKeys;
const extension = `
const plugin = {
  onLoad(api) { document.loaded = (document.loaded || 0) + 1; this.count = 0; },
  onPlayerReady(api) { document.ready = (document.ready || 0) + 1; },
  detectVideos(api) {
    return [{ url: "/stream.mp4", quality:"1080p", current:true, title:String(++this.count) }, "/alt.mp4"];
  },
  detectSubtitles(api) { return [{url:"/a.vtt", language:"ja"}, "/a.vtt", "javascript:x", "file:///a.srt"]; },
  onUnload() { document.unloaded = (document.unloaded || 0) + 1; }
};`;
const structured = run("", extension);
assert.equal(structured.videos[0].quality, "1080p");
assert.equal(structured.source, base + "/stream.mp4");
assert.equal(structured.subtitles.length, 1);
assert.equal(structured.subtitles[0].language, "ja");
assert.equal(run("", extension).videos[0].title, "2");
assert.equal(document.loaded, 1);
assert.equal(document.ready, 1);
run();
assert.equal(document.unloaded, 1);
assert.equal(run("", "const plugin = {detectVideos(){ throw Error() }}").error, true);
assert.equal(run("", "const plugin = {detectVideos(){ return [] }}").links.length, 0);
assert.equal(run("", adapter).links.length, 1);
console.log("Plugin lifecycle, structured resources and legacy adapters passed");

const queryTracks = player.querySelectorAll;
player.querySelectorAll = selector => selector === "track"
  ? [{kind:"subtitles", src:"/captions.vtt#active", srclang:"ja", label:"Japanese"},
     {kind:"metadata", src:"/chapters.vtt"}] : queryTracks(selector);
resources.push("/captions.vtt", "/extra.srt?rev=2");
const detected = run();
assert.deepEqual(Array.from(detected.subtitles, t => t.url),
  [base+"/captions.vtt",base+"/extra.srt?rev=2"]);
assert.equal(detected.subtitles[0].language, "ja");
assert.equal(detected.subtitles[0].title, "Japanese");
assert.equal(run("", "const plugin={ detectSubtitles() { return []; } }").subtitles.length, 0);
assert.equal(run("", extension).videos[0].title, "1");
player.currentSrc = base + "/next.mp4";
run("", extension);
assert.equal(document.ready, 3);
player.mediaKeys = {};
assert.equal(run("", extension).links.length, 0);
assert.equal(document.unloaded, 2);
console.log("Subtitle tracks, source changes and protected page cleanup passed");

// A single card per video, even with signed alternatives, unrelated manifests and subtitles.
{
  const movie = {...element("/movie-720p.mp4?token=1"), tagName:"VIDEO", paused:false,
    querySelectorAll: selector => selector === "source" ? [
      {src:"/movie-720p.mp4?token=2"}, {src:"/full.mp4", getAttribute:key => key === "size" ? "1080" : null}
    ] : []};
  const trailer = element("/preview.mp4", 1500);
  const entries = ["/master.m3u8", "/audio.m3u8", "/1080p.m3u8", "/sub.vtt", "/part.ts"];
  const test = vm.runInNewContext(scanner, {...scope,
    document:{baseURI:base, querySelectorAll:q => q === "video,audio" ? [trailer, movie] : []},
    performance:{getEntriesByType:() => entries.map(name => ({name}))}});
  const panel = test({});
  assert.equal(panel.source, base + "/movie-720p.mp4?token=1");
  assert.equal(panel.links.length, 7);
  assert.equal(panel.subtitles.length, 1);
  assert.deepEqual(Array.from(panel.videos.filter(v => v.primary), v => v.url), [panel.source, base + "/preview.mp4"]);
  assert.deepEqual(Array.from(panel.videos.filter(v => v.alternative), v => v.quality), ["1080p"]);
  assert.equal(panel.videos[0].quality, "720p");
  assert.equal(panel.videos[0].group, panel.videos.find(v => v.alternative).group);
  assert.ok(panel.videos.filter(v => v.format === "m3u8").every(v => !v.group));
  movie.getAttribute = () => null;
  movie.querySelectorAll = () => [];
  entries.length = 0;
  assert.equal(test({}).source, "");
  movie.mediaKeys = {};
  assert.equal(test({}).links.length, 0);
}

// WKWebView replaces native HLS with an MSE blob. Keep the original source
// identity and progress, including release before the first frame is ready.
{
  const source = base + "/movie.m3u8?quality=best";
  const v = {...element(source), src:source, currentSrc:source, paused:false, tagName:"VIDEO",
    disableRemotePlayback:false, isConnected:true, getAttribute:name=>name==="src"?source:null,
    setAttribute(name,value){this[name]=value;}, load(){this.currentSrc=this.src;},
    addEventListener(name,callback){this[name]=callback;}};
  const page = {baseURI:base, addEventListener(){}, querySelectorAll:selector=>selector==="video,audio"?[v]:[]};
  const context = {...scope, location:new URL(base), document:page, window:{ManagedMediaSource:true, addEventListener(){}},
    setTimeout, clearTimeout, AbortController};
  const setup = vm.runInNewContext(fs.readFileSync(__dirname+"/../resources/web/fast-hls.js","utf8"), context);
  let engine;
  class FakeHls {
    static Events = {ERROR:"error"};
    static isSupported(){return true;}
    constructor(config){engine=this; this.config=config;}
    on(name,callback){this[name]=callback;}
    attachMedia(video){video.currentSrc=video.src="blob:local"; video.currentTime=0; video.duration=NaN;}
    loadSource(value){this.url=value;}
    destroy(){this.destroyed=true;}
  }
  setup(()=>FakeHls);
  const read = vm.runInNewContext(scanner, context);
  const change = rate => read({apple:true, action:"speed", rate});
  const before = read({apple:true});
  change(1.5);
  assert.equal(engine, undefined);
  assert.equal(change(3).rate, 3);
  assert.equal(engine.config.startPosition,12);
  assert.equal(engine.url,source);
  const pending = read({apple:true});
  assert.equal(pending.source,source);
  assert.equal(pending.webSource,before.webSource);
  assert.equal(pending.time,12000);
  assert.equal(pending.duration,40000);
  change(1.5);
  v.currentTime=12;
  v.duration=40;
  v.loadeddata();
  assert.equal(v.playbackRate,1.5);
  change(3);
  v.currentTime=19;
  engine.error(null,{fatal:true});
  assert.equal(engine.destroyed,true);
  assert.equal(v.src,source);
  assert.equal(v.currentTime,19);
  assert.equal(v.disableRemotePlayback,false);
  assert.equal(v.paused,false);
  v.mediaKeys={};
  const previous=engine;
  change(3);
  assert.equal(engine,previous);
}

// Run with Playwright and Chromium installed. Uses synthetic page content only.
const assert = require("node:assert/strict");
const fs = require("node:fs");
const { chromium } = require("playwright");
const media = fs.readFileSync(__dirname + "/../resources/web/media.js", "utf8");
const inline = fs.readFileSync(__dirname + "/../resources/web/inline.js", "utf8");

(async () => {
  const browser = await chromium.launch({executablePath: process.env.CHROMIUM_BIN});
  try {
    const page = await browser.newPage({viewport:{width:390, height:780}});
    await page.route("**/*", route => route.abort());
    // Expose the closed root only in this test to use semantic locators.
    const exposeControls = () => {
      const attach = Element.prototype.attachShadow;
      Element.prototype.attachShadow = function () { return attach.call(this, {mode:"open"}); };
    };
    await page.evaluate(exposeControls);
    await page.setContent(`<base href="https://example.org/">
      <style>body{margin:0;height:3000px}main{position:relative;margin-top:230px}
      video{display:block;width:100%;height:220px}</style>
      <main><video controls preload="none" src="movie.mp4"></video></main>`);
    const ui = {ticket:"test",controlKey:"app",orientation:"Rotate",lock:"Lock",unlock:"Unlock",hold:3,stop:"Stop",exit:"Exit",
      play:"Play",rate:"Speed",position:"Position",download:"Download",back:"Back",forward:"Forward",more:"More",
      cc:"Subtitles",show:"Show",hide:"Hide",create:"Create",sound:"Sound",full:"Full"};
    const scan = (enabled=true) => page.evaluate(media+"("+JSON.stringify(enabled?{ui}:{})+","+inline+")");
    const box = () => page.locator("video + div").boundingBox();
    const button = name => page.getByRole("button",{name,exact:true}).first();
    const video = page.locator("video");
    await scan();
    assert.equal((await box()).width,390);
    assert.equal(await video.evaluate(e=>e.controls),false);
    await page.evaluate(()=>window.scrollBy(0,120));
    assert.equal((await box()).y,110);
    const scrolled = await page.evaluate(()=>document[Symbol.for("kotolia.inline")].frame());
    assert.deepEqual(scrolled.documentRect,[0,230,390,220,390]);
    // Exercise both platform styles while the web page, rather than the video, is magnified.
    const viewport=await page.context().newCDPSession(page);
    for (const apple of [true,false]) {
      await scan(false);
      ui.apple=apple;
      await scan();
      await viewport.send("Emulation.setPageScaleFactor",{pageScaleFactor:1.5});
      for (const [width,height,y] of [[240,135,100],[296,166,170],[390,220,120]]) {
        await video.evaluate((el,[w,h,offset])=>{
          el.style.width=w+"px"; el.style.height=h+"px"; el.style.margin="auto";
          window.scrollTo(0,offset);
        },[width,height,y]);
        await scan();
        const bounds=await video.boundingBox();
        assert.deepEqual(await box(),bounds);
        const playBox=await button("Play").boundingBox();
        assert.ok(playBox.x>=bounds.x && playBox.y>=bounds.y && playBox.y+playBox.height<=bounds.y+height);
        if (height>=148) assert.equal(playBox.x+playBox.width/2,bounds.x+width/2);
        const moreBox=await button("More").boundingBox();
        assert.ok(moreBox.x+moreBox.width<=bounds.x+width && moreBox.y>=bounds.y);
        assert.ok(await button("More").isVisible());
      }
      await viewport.send("Emulation.setPageScaleFactor",{pageScaleFactor:1});
      await video.evaluate(el=>{for (const key of ["width","height","margin"]) el.style.removeProperty(key);});
    }
    await viewport.detach();
    await button("Speed").click();
    assert.equal((await scan()).rate,1.25);
    await video.evaluate(e=>{
      e.style.marginTop="11px";
      e.style.left="3px";
      e.style.borderTopLeftRadius="6px";
      document.body.style.overflowX="hidden";
    });
    await page.evaluate(()=>{
      const hidden=document.createElement("video");
      hidden.hidden=true;
      hidden.style.display="none";
      hidden.preload="none";
      hidden.src="preview.mp4";
      Object.defineProperty(hidden,"paused",{value:false});
      document.body.prepend(hidden);
    });
    assert.equal((await scan()).source,"https://example.org/movie.mp4");
    await page.locator("video[hidden]").evaluate(e=>e.remove());
    const originalPage = page.url();
    const before = await video.boundingBox();
    await button("Full").click();
    await page.setViewportSize({width:780,height:390});
    assert.equal((await scan()).expanded,1);
    await button("Exit").click();
    await page.setViewportSize({width:390,height:780});
    assert.equal((await scan()).expanded,0);
    assert.deepEqual(await video.boundingBox(),before);
    assert.deepEqual(await box(),before);
    await button("Full").click();
    assert.equal((await scan()).expanded,1);
    assert.equal((await box()).height,780);
    assert.equal((await scan()).rotation.direction,"video");
    await button("Rotate").click();
    assert.equal((await scan()).rotation.direction,"landscape");
    await page.setViewportSize({width:780,height:390});
    await button("Rotate").click();
    await button("Lock").click();
    assert.deepEqual((await scan()).rotation,{ticket:"test",locked:1,direction:"portrait"});
    assert.equal(await button("Rotate").isDisabled(),true);
    await button("Unlock").click();
    await page.setViewportSize({width:390,height:780});
    await button("Exit").click();
    for (const value of ["video","system","landscape","portrait"]) {
      ui.defaultDirection=value;
      await scan();
      await button("Full").click();
      assert.deepEqual((await scan()).rotation,{ticket:"test",locked:0,direction:value});
      await button("Exit").click();
    }
    ui.defaultDirection="video";
    await button("Full").click();
    assert.equal((await scan()).rotation.direction,"video");
    assert.equal((await box()).y,0);
    const openSettings=async()=>{
      await button("More").click();
      const {inlineSettings:settings,settingsID}=await scan();
      assert.equal(settings.ticket,"test");
      assert.equal(settings.id,settingsID);
      assert.equal((await scan()).inlineSettings,undefined);
      return settings;
    };
    const configure=(settings,key,value=0)=>page.evaluate(([id,key,value])=>
      document[Symbol.for("kotolia.inline")].configure(id,key,value,"app"),[settings.id,key,value]);
    await button("More").evaluate(e=>e.click());
    assert.equal((await scan()).inlineSettings,undefined);
    const menu=await openSettings();
    assert.equal(menu.zoom,100);
    assert.equal(menu.hold,3);
    assert.equal(await configure(menu,"hold",2.5),true);
    assert.equal(await configure(menu,"speed",31),false);
    assert.equal(await configure(menu,"speed",1.8),true);
    assert.equal((await scan()).rate,1.8);
    assert.equal((await scan()).inlineIntent,undefined);
    assert.equal(await configure(menu,"zoom",250),true);
    assert.equal(await configure(menu,"close"),true);
    assert.equal(await configure(menu,"speed",2),false);
    const reopened=await openSettings();
    assert.equal(reopened.hold,2.5);
    assert.equal(reopened.zoom,250);
    assert.equal(await configure(menu,"save"),false);
    await configure(reopened,"hold",3);
    await configure(reopened,"close");
    await button("Exit").click();
    assert.equal((await scan()).expanded,0);
    assert.equal((await box()).height,220);
    assert.deepEqual(await video.evaluate(e=>[e.style.marginTop,e.style.left,e.style.borderTopLeftRadius,
      document.body.style.overflowX,e.getBoundingClientRect().width]),["11px","3px","6px","hidden",390]);
    assert.equal(page.url(),originalPage);
    assert.equal((await scan()).inlineIntent,undefined);
    await button("Play").waitFor({state:"visible"});
    assert.equal(await button("Forward").count(),0);
    await video.evaluate(e=>Object.defineProperties(e,{
      duration:{value:60}, currentTime:{value:5,writable:true},
      seekable:{value:{length:1,start:()=>0,end:()=>60}}
    }));
    await scan();
    ui.active=true;
    ui.captionRanges=[{start:0,end:10000},{start:30000,end:45000}];
    ui.downloaded=[{start:15000,end:25000},{start:35000,end:41000}];
    await video.evaluate(e=>Object.defineProperty(e,"buffered",{value:{length:1,start:()=>42,end:()=>55}}));
    await scan();
    const pixels=await page.locator(".timeline canvas").evaluate(c=>{
      const pixel=(second,y)=>Array.from(c.getContext("2d").getImageData(Math.floor(c.width*second/60),y,1,1).data);
      return [pixel(2,1),pixel(2,9),pixel(7,1),pixel(20,1),pixel(43,1),pixel(43,9),pixel(20,9),pixel(32,9),pixel(50,9),pixel(27,1),pixel(27,9),pixel(37,1),pixel(37,9)];
    });
    const both=[221,221,221,255], light=[170,170,170,255], gray=[119,119,119,255], gap=[0,0,0,0];
    const white=[255,255,255,255];
    assert.deepEqual(pixels,[white,white,light,gray,both,both,gray,light,gray,gap,gap,both,both]);
    const rail=await page.locator(".timeline canvas").boundingBox();
    const slider=await page.locator(".timeline input").boundingBox();
    assert.equal(rail.y+rail.height/2,slider.y+slider.height/2);
    await page.mouse.click(rail.x+rail.width/2,rail.y+rail.height/2);
    assert.ok(Math.abs((await scan()).time-30000)<500);
    await video.evaluate(e=>e.currentTime=5);
    await scan();
    ui.active=false;
    ui.downloaded=[];
    await scan();
    await button("Forward").click();
    assert.equal((await scan()).time,15000);
    await button("Back").click();
    await button("Back").click();
    assert.equal((await scan()).time,0);
    assert.equal((await scan()).playing,false);
    // Real multi-touch input must move only the picture, never the webpage or playhead.
    const cdp=await page.context().newCDPSession(page);
    const touch=(type,...points)=>cdp.send("Input.dispatchTouchEvent",{
      type,touchPoints:points.map(([x,y],id)=>({x,y,id:id+1}))
    });
    const transform=()=>video.evaluate(e=>({
      scale:parseFloat(getComputedStyle(e).scale),translate:e.style.translate,
      x:e.getBoundingClientRect().left,viewport:visualViewport.scale
    }));
    await button("Full").click();
    await touch("touchStart",[145,390],[245,390]);
    await touch("touchMove",[95,390],[295,390]);
    await page.waitForFunction(()=>parseFloat(document.querySelector("video").style.scale)>1.95);
    const hint=await page.evaluate(()=>{
      const layer=document[Symbol.for("kotolia.inline")];
      const frame=layer.nativeStatus(layer.layerID);
      return frame.zoomHint;
    });
    assert.equal(hint,200);
    await touch("touchEnd");
    const enlarged=await transform();
    assert.ok(Math.abs(enlarged.scale-2)<.02);
    assert.equal(enlarged.viewport,1);
    await touch("touchStart",[165,410]);
    await touch("touchMove",[245,410]);
    await touch("touchEnd");
    assert.ok((await transform()).x>enlarged.x+60);
    assert.equal((await scan()).time,0);
    const pinchSettings=await openSettings();
    assert.equal(pinchSettings.zoom,200);
    await configure(pinchSettings,"zoom",100);
    await configure(pinchSettings,"close");
    assert.equal((await transform()).x,0);
    await button("Exit").click();
    assert.equal((await transform()).translate,"");
    assert.deepEqual(await video.boundingBox(),before);
    await cdp.detach();
    ui.nativePinch=true;
    await scan();
    await button("Full").click();
    await page.evaluate(()=>{
      const layer=document[Symbol.for("kotolia.inline")];
      layer.pinch(layer.layerID,"app",1.72,0,0,0,0);
      layer.pinch(layer.layerID,"app");
    });
    const nativePinchMenu=await openSettings();
    assert.equal(nativePinchMenu.zoom,172);
    await configure(nativePinchMenu,"close");
    await button("Exit").click();
    assert.equal((await transform()).translate,"");
    ui.nativePinch=false;
    await scan();
    const saveMenu=await openSettings();
    assert.equal(saveMenu.save,true);
    await configure(saveMenu,"save");
    const saved = (await scan()).inlineIntent;
    assert.equal(saved.name,"save");
    assert.equal(saved.time,0);
    assert.equal(saved.cover,undefined);
    ui.saved=true;
    await scan();
    const savedMenu=await openSettings();
    assert.equal(savedMenu.saved,true);
    assert.equal(await configure(savedMenu,"save"),false);
    await configure(savedMenu,"close");
    const area=await box();
    const swipe=async (from,to,dy=0)=>{
      const y=area.y+area.height/2;
      await page.mouse.move(area.x+from,y);
      await page.mouse.down();
      await page.mouse.move(area.x+to,y+dy,{steps:8});
      if (from===80 && to===275) {
        const card=await page.locator(".scrub").boundingBox();
        assert.ok(card.width<200 && Math.abs(card.x+card.width/2-area.x-area.width/2)<1);
        assert.equal((await scan()).visibleControls,0);
        assert.match(await page.locator(".scrub span").textContent(),/00:05 +\+00:05/);
      }
      const before=await video.evaluate(e=>e.currentTime);
      await page.mouse.up();
      return before;
    };
    assert.equal(await swipe(80,275),0);
    assert.equal((await scan()).time,5000);
    await swipe(275,80);
    assert.equal((await scan()).time,0);
    await swipe(10,220);
    await swipe(80,110,65);
    // A swipe that starts on a centre button must survive the pointer capture moving to the picture.
    const cdpSwipe=await page.context().newCDPSession(page);
    const drag=async (x,y,to)=>{
      const send=(type,...points)=>cdpSwipe.send("Input.dispatchTouchEvent",{type,touchPoints:points.map(([x,y])=>({x,y,id:1}))});
      await send("touchStart",[x,y]);
      for (let i=1;i<=8;++i) await send("touchMove",[x+(to-x)*i/8,y]);
      await send("touchEnd");
    };
    const play=await button("Play").boundingBox();
    await drag(play.x+play.width/2,play.y+play.height/2,play.x+play.width/2+area.width/2);
    assert.equal((await scan()).time,5000);
    await video.evaluate(e=>e.currentTime=0);
    await scan();
    // Away from its thumb the rail is part of the picture: the swipe is relative, never a jump to the finger.
    const line=await page.locator(".timeline input").boundingBox();
    await drag(line.x+line.width*.4,line.y+line.height/2,line.x+line.width*.4+area.width*.4);
    assert.ok(Math.abs((await scan()).time-4000)<200);
    await video.evaluate(e=>e.currentTime=0);
    await scan();
    await drag(line.x+8,line.y+line.height/2,line.x+line.width/2);
    assert.ok(Math.abs((await scan()).time-30000)<1500);
    await video.evaluate(e=>e.currentTime=0);
    await scan();
    await cdpSwipe.detach();
    assert.equal((await scan()).time,0);
    assert.equal((await scan()).playing,false);
    await button("Download").evaluate(e=>e.click());
    assert.equal((await scan()).inlineIntent,undefined);
    await button("Download").click();
    assert.equal((await scan()).inlineIntent.name,"download");
    assert.equal((await scan()).inlineIntent,undefined);
    assert.equal(await button("Create").getAttribute("aria-pressed"),"false");
    await button("Create").click();
    assert.equal((await scan()).inlineIntent.name,"generate");
    ui.active=true;
    await scan();
    assert.equal(await button("Stop").getAttribute("aria-pressed"),"true");
    await button("Stop").click();
    assert.equal((await scan()).inlineIntent.name,"stop");
    ui.active=false;
    assert.equal((await scan()).inlineIntent,undefined);
    await video.evaluate(e=>e.addTextTrack("subtitles","Captions","en"));
    await scan();
    assert.equal(await button("Show").getAttribute("aria-pressed"),"false");
    await button("Show").click();
    assert.equal((await scan()).captions,true);
    assert.equal(await button("Hide").getAttribute("aria-pressed"),"true");
    const options=await openSettings();
    assert.deepEqual(options.tracks,["Captions"]);
    assert.equal(options.track,0);
    await configure(options,"fit",1);
    assert.equal((await scan()).fit,"cover");
    assert.equal((await scan()).inlineIntent,undefined);
    await configure(options,"fit",3);
    assert.equal(Math.round((await box()).width),390);
    await configure(options,"track",-1);
    assert.equal((await scan()).captions,false);
    await configure(options,"track",0);
    assert.equal((await scan()).captions,true);
    await configure(options,"track",-1);
    await configure(options,"speed",1.75);
    await configure(options,"close");
    assert.equal((await scan()).rate,1.75);
    await video.evaluate(e=>Object.defineProperty(e,"paused",{value:false,configurable:true}));
    await scan();
    assert.equal(await button("Forward").count(),1);
    const frame=await box();
    await page.mouse.move(frame.x+frame.width/2,frame.y+frame.height/2);
    await page.mouse.down();
    await page.waitForFunction(()=>document.querySelector("video").playbackRate===3,null,{timeout:2000});
    const boost = page.locator(".boost");
    assert.equal(await boost.textContent(),"3×  Fast-forwarding");
    const badge = await boost.boundingBox();
    assert.ok(badge.width < 200);
    assert.ok(Math.abs(badge.x + badge.width/2 - frame.x - frame.width/2) < 1);
    assert.equal(badge.y, frame.y + 12);
    assert.equal((await scan()).visibleControls,0);
    await page.mouse.up();
    assert.equal(await boost.isVisible(),false);
    assert.equal((await scan()).rate,1.75);
    await video.evaluate(e=>delete e.paused);
    await scan(false);
    assert.equal(await page.locator("main > div").count(),0);
    assert.equal(await video.evaluate(e=>e.controls),true);
    await scan();
    await video.evaluate(old=>{
      const e = document.createElement("video");
      e.preload="none";
      e.dataset.source="lazy.mp4";
      e.play = async () => { e.dataset.played = e.src; };
      old.replaceWith(e);
    });
    await scan();
    await button("Play").click();
    assert.equal((await scan()).inlineIntent,undefined);
    assert.equal(await video.getAttribute("data-played"),"https://example.org/lazy.mp4");
    assert.equal(page.url(),"about:blank");
    await video.evaluate(e=>{e.src="other.mp4";});
    await scan();
    assert.equal(await page.locator("main > div").count(),1);
    await video.evaluate(e=>Object.defineProperty(e,"duration",{value:Infinity}));
    assert.equal((await scan()).liveStream,1);
    assert.equal(await button("Download").count(),0);
    const liveMenu=await openSettings();
    assert.equal(liveMenu.save,false);
    assert.equal(liveMenu.generate,true);
    await configure(liveMenu,"generate");
    assert.equal((await scan()).inlineIntent.name,"generate");
    // Polling the sheet bridge must never replace or relocate the DOM controls.
    const id=(await scan()).layerID;
    // Read it as both clients do: the layer may already have removed itself, which also means no status.
    const status=key=>page.evaluate(key=>document[Symbol.for("kotolia.inline")]?.nativeStatus(key)??null,key);
    assert.equal(await status(-1),null);
    await status(id);
    assert.equal((await status(id)).scan,false);
    await button("Full").click();
    assert.equal((await status(id)).scan,true);
    assert.equal((await scan()).expanded,1);
    await button("More").click();
    assert.equal((await status(id)).scan,true);
    const nativeSettings=(await scan()).inlineSettings;
    assert.equal(await configure(nativeSettings,"close"),true);
    await button("Exit").click();
    await scan();
    await video.evaluate(e=>Object.defineProperty(e,"mediaKeys",{value:{}}));
    assert.equal(await status(id),null);
    await scan();
    assert.equal(await page.locator("main > div").count(),0);
    // An MSE video may load a master, a rendition and an unrelated preview.
    await page.unrouteAll();
    await page.route("https://example.org/**",route=>route.fulfill({
      contentType:"text/html",body:'<video preload="none" controls style="width:360px;height:210px"></video>'}));
    await page.goto("https://example.org/watch");
    await page.evaluate(exposeControls);
    await page.evaluate(()=>{
      const movie=document.querySelector("video");
      Object.defineProperty(movie,"currentSrc",{value:"blob:https://example.org/video"});
      window.manifests=["/master.m3u8"];
      performance.getEntriesByType=()=>manifests.map(name=>({name}));
    });
    assert.equal((await scan()).inlineControls,true);
    await page.evaluate(()=>{
      manifests.push("/preview.mp4");
      document.querySelector("video").style.height="128px";
    });
    assert.equal((await scan()).source,"https://example.org/master.m3u8");
    assert.ok(await button("Download").isVisible());
    await page.evaluate(()=>{
      manifests.shift();
    });
    assert.equal((await scan()).source,"https://example.org/master.m3u8");
    await page.evaluate(()=>{
      manifests.unshift("/master.m3u8");
      document.querySelector("video").style.height="210px";
      window.firstLayer=document.querySelector("video + div");
      manifests.push("/rendition.m3u8");
    });
    const ambiguous=await scan();
    assert.equal(ambiguous.inlineControls,true);
    assert.equal(ambiguous.source,"");
    assert.ok(await page.evaluate(()=>firstLayer.isConnected && !document.querySelector("video").controls));
    await page.evaluate(()=>{manifests.length=1});
    assert.equal((await scan()).source,"https://example.org/master.m3u8");
    assert.ok(await page.evaluate(()=>firstLayer.isConnected));
    // A missing MSE sample and a cached sample must occupy the same space throughout one drag.
    await video.evaluate(movie=>{
      Object.defineProperties(movie,{
        duration:{value:60},currentTime:{value:0,writable:true},videoWidth:{value:320},videoHeight:{value:180},
        readyState:{value:4},seekable:{value:{length:1,start:()=>0,end:()=>60}}
      });
      const draw=CanvasRenderingContext2D.prototype.drawImage;
      CanvasRenderingContext2D.prototype.drawImage=function(source,...args) {
        if (source===movie) return this.fillRect(0,0,this.canvas.width,this.canvas.height);
        return draw.call(this,source,...args);
      };
      movie.currentTime=5;
      movie.dispatchEvent(new Event("timeupdate"));
      movie.currentTime=0;
    });
    await scan();
    const player=await box(), y=player.y+player.height/2;
    await page.mouse.move(player.x+80,y);
    await page.mouse.down();
    await page.mouse.move(player.x+145,y);
    const stamp=page.locator(".scrub span"), target=page.locator(".scrub .target");
    const initial=await stamp.boundingBox();
    assert.equal((await target.boundingBox()).height,74);
    assert.equal(await target.evaluate(e=>e.classList.contains("ready")),false);
    await page.mouse.move(player.x+260,y);
    await page.locator(".scrub .target.ready").waitFor({timeout:2500});
    assert.equal((await stamp.boundingBox()).y,initial.y);
    assert.equal(await video.evaluate(e=>e.currentTime),0);
    await page.mouse.move(player.x+335,y);
    await page.locator(".scrub .target:not(.ready)").waitFor({timeout:2500});
    assert.equal((await stamp.boundingBox()).y,initial.y);
    await page.mouse.up();
    assert.equal(await stamp.isVisible(),false);
    console.log("Inline geometry, controls, trusted clicks, lazy playback and cleanup passed");
  } finally {
    await browser.close();
  }
})();

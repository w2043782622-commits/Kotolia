// The site retains the media pipeline (including MSE). Only replace the controls.
// Native actions carry no URL. Consume them on a fresh scan of the same source.
((video, result, ui, speed, setSpeed, needsBuffer, readClock = el => el,
  labels = {fast:"Fast-forwarding",play:"Playing"}) => {
  const key = Symbol.for("kotolia.inline");
  const prior = document[key];
  const failed = Symbol.for("kotolia.inline.failed");
  if (!ui && video) delete video[failed];
  const eligible = ui && video?.tagName === "VIDEO" && !result.blocked && !video.error &&
    (result.source || result.webSource) && video.isConnected && video.parentElement && !video.closest("a[href]") &&
    (video.currentSrc || video.src || video.querySelector("source[src]") || video.hasAttribute("data-source") || video.hasAttribute("data-src"));
  // The element owns controls. A changing list of manifest candidates must not
  // interrupt playback or associate an old download action with a different URL.
  const identity = result.webSource || result.source;
  if (prior && (!eligible || prior.video !== video || prior.identity !== identity || !prior.node.isConnected))
    prior.remove();
  if (!eligible) return;
  if (video[failed] === identity && video.paused) return;
  delete video[failed];
  result.videoWidth=video.videoWidth;
  result.videoHeight=video.videoHeight;
  if (document[key]) {
    const intent = document[key].refresh(ui, result.source);
    result.liveStream = (video.duration===Infinity || video.readyState>=1 && !Number.isFinite(video.duration)) ? 1 : 0;
    result.visibleControls = document[key]?.visible ? 1 : 0;
    result.expanded = document[key]?.expanded ? 1 : 0;
    if (result.expanded) result.rotation = document[key].rotation;
    result.inlineControls = nodeActive();
    if (intent) result.inlineIntent = intent;
    const layer=document[key];
    if (layer) result.layerID=layer.layerID;
    if (layer?.settingsID) {
      result.settingsID=layer.settingsID;
      if (layer.opening) result.inlineSettings=layer.takeSettings();
    }
    return;
  }
  function nodeActive() { return !!document[key]?.node?.isConnected; }
  const box = video.getBoundingClientRect();
  if (box.width < 200 || box.height < 100 || getComputedStyle(video).visibility === "hidden") return;
  const node = document.createElement("div");
  if (ui.apple) node.setAttribute("data-apple","");
  const root = node.attachShadow({mode:"closed"});
  const saved = new Map();
  function override(prop,value) {
    if (saved.has(prop)) saved.get(prop)[2]=value;
    else saved.set(prop,[video.style.getPropertyValue(prop),video.style.getPropertyPriority(prop),value]);
    video.style.setProperty(prop,value,"important");
  }
  const controls = video.controls, inline = video.playsInline;
  const controller = new AbortController();
  const listen = (el,name,fn) => el.addEventListener(name,fn,{signal:controller.signal});
  const controlKey=ui.controlKey;
  const layerID=1+Math.floor(Math.random()*2147483646);
  let timeout, pending, holding, holdTimer, held = false, changed=false;
  function remove() {
    collapse();
    controller.abort();
    release();
    if (ui.apple) document[Symbol.for("kotolia.hls")]?.release(video);
    clearTimeout(tapTimer);
    clearTimeout(timeout);
    node.remove();
    for (const [prop,[value,priority,applied]] of saved)
      if (video.style.getPropertyValue(prop) === applied) video.style.setProperty(prop,value,priority);
    video.controls = controls;
    video.playsInline = inline;
    if (document[key]?.node === node) delete document[key];
  }
  const style = document.createElement("style");
  style.textContent = `
    :host {position:absolute!important;z-index:2147483646!important;display:block!important;
      overflow:hidden!important;isolation:isolate;direction:ltr;color-scheme:dark;container-type:inline-size}
    *{box-sizing:border-box;color:white;font:600 13px system-ui,sans-serif;user-select:none;
      -webkit-user-select:none;-webkit-touch-callout:none;-webkit-tap-highlight-color:transparent}
    section{position:absolute;inset:0;transition:opacity .18s;background:linear-gradient(#0005,transparent 35%,transparent 50%,#000c)}
    section.off{opacity:0} section.off button,section.off input{pointer-events:none}
    button{padding:0 6px;min-width:40px;height:40px;border:0;border-radius:22px;background:transparent;
      display:flex;align-items:center;justify-content:center;cursor:pointer;touch-action:manipulation;text-shadow:0 1px 3px #000}
    button:active,button:focus-visible{background:#ffffff38}
    svg{width:22px;height:22px;fill:none;stroke:currentColor;stroke-width:2;stroke-linecap:round;stroke-linejoin:round}
    header,footer{position:absolute;display:flex;align-items:center;gap:2px}
    .center{position:absolute;top:50%;left:50%;transform:translate(-50%,-50%);border-radius:50%}
    .jump{position:absolute;top:50%;transform:translate(-50%,-50%);width:42px;height:42px}
    .jump svg{position:absolute}
    .jump span{margin-top:3px}
    input{flex:1;min-width:20px;width:20px;height:32px;accent-color:#fff;margin:0 3px}
    .timeline{position:relative;flex:1;min-width:20px;margin:0 3px}
    .timeline input{display:block;width:100%;margin:0;position:relative;z-index:1;appearance:none;
      -webkit-appearance:none;background:transparent;padding:0;border:0}
    .timeline input::-webkit-slider-runnable-track{background:transparent;height:6px}
    .timeline input::-webkit-slider-thumb{-webkit-appearance:none;width:14px;height:14px;border-radius:50%;
      background:white;margin-top:-4px;box-shadow:0 1px 3px #0006}
    .timeline canvas{position:absolute;left:7px;top:50%;transform:translateY(-50%);width:calc(100% - 14px);
      height:6px;border-radius:3px;background:#444;pointer-events:none}
    time{font:500 11px system-ui;font-variant-numeric:tabular-nums}
    .side{position:absolute;top:50%;transform:translateY(-50%)}
    /* A landscape measurement must not widen the page during the return to portrait. */
    :host(:not([data-expanded])){max-width:100vw!important}
    :host([data-expanded]){position:fixed!important;inset:0!important;width:100%!important;height:100%!important}
    :host([data-expanded]) section{touch-action:none!important}
    :host([data-expanded]) header{top:max(4px,env(safe-area-inset-top))}
    :host([data-expanded]) footer{bottom:max(4px,env(safe-area-inset-bottom))}
    .scrub{position:absolute;top:50%;left:50%;transform:translate(-50%,-50%);display:flex;
      align-items:center;flex-direction:column;gap:5px;background:#101116db;border-radius:14px;
      padding:7px 10px;pointer-events:none;white-space:pre;font-variant-numeric:tabular-nums}
    .scrub .frames{position:relative;width:132px;height:74px;border-radius:9px;overflow:hidden;background:#000}
    .scrub canvas{position:absolute;inset:0;width:100%;height:100%;object-fit:contain;background:#000;opacity:.62}
    .scrub .target{opacity:0;transition:opacity .12s ease-out}
    .scrub .target.ready{opacity:1}
    @media(prefers-reduced-motion:reduce){.scrub .target{transition:none}}
    .scrub span{font-size:14px;letter-spacing:.2px}
    :host([data-apple]) .scrub{border:1px solid #ffffff30;backdrop-filter:blur(16px)}
    /* The player and the picture share one document coordinate system. */
    section{--unit:var(--scale,1);--icon:calc(22px * var(--unit));--disc:calc(44px * var(--unit));
      --gap:calc(64px * var(--unit));--edge:max(5px,calc(10px * var(--unit)))}
    header,footer{left:var(--edge);right:var(--edge)}
    header{top:var(--edge);justify-content:space-between}
    header div{display:flex;align-items:center;border-radius:24px}
    header button,.side{min-width:40px;height:40px}
    header svg,.side svg,.cc svg{width:var(--icon);height:var(--icon)}
    .center,.jump,.side{background:transparent;isolation:isolate}
    .center{width:max(44px,calc(54px * var(--unit)));height:max(44px,calc(54px * var(--unit)))}
    .center svg{width:calc(28px * var(--unit));height:calc(28px * var(--unit))}
    .center svg path{fill:currentColor;stroke-width:2.4}
    .center[data-icon=pause] svg path{stroke-width:5}
    .jump.back{left:calc(50% - var(--gap))}
    .jump.forward{left:calc(50% + var(--gap))}
    .jump svg{width:calc(26px * var(--unit));height:calc(26px * var(--unit))}
    .jump span{font-size:max(9px,calc(10px * var(--unit)))}
    .side{right:var(--edge)}
    .center::before,.jump::before,.side::before{content:"";position:absolute;z-index:-1;
      width:var(--disc);height:var(--disc);border-radius:50%;background:#0007;pointer-events:none}
    .center::before{width:calc(54px * var(--unit));height:calc(54px * var(--unit));background:#0009}
    .center:active::before,.jump:active::before,.side:active::before{background:#ffffff45}
    :host([data-apple]) header div,:host([data-apple]) :is(.center,.jump,.side)::before{
      background:#16181e57;box-shadow:inset 0 0 0 1px #ffffff38,0 2px 8px #0002;
      -webkit-backdrop-filter:blur(14px) saturate(150%);backdrop-filter:blur(14px) saturate(150%)}
    :host([data-apple]) header div{height:var(--disc)}
    :host([data-apple]) header button{min-width:max(38px,var(--disc));padding:0}
    :host([data-apple]) .full{order:2}
    :host([data-apple]) .more{order:3}
    :host([data-apple]) .timeline input::-webkit-slider-thumb{width:26px;height:18px;margin-top:-6px;border-radius:12px}
    :host([data-apple]) .timeline canvas{left:13px;width:calc(100% - 26px)}
    .timeline canvas{height:calc(5px * var(--unit));background:#ffffff50}
    footer{gap:5px;bottom:2px}
    footer button{padding:0 3px}
    header,footer,time,.timeline{pointer-events:none}
    section:not(.off) button{pointer-events:auto}
    :host(:not([data-expanded])) .rotation{display:none}
    .rotation:disabled{opacity:.45}
    @container(max-width:300px){.rotation{min-width:32px;padding:0}footer{gap:1px}time{font-size:10px}}
    @container(max-width:245px){footer button:last-child{display:none}footer{gap:0}time{font-size:9px}}
    .boost{position:absolute;top:12px;left:50%;transform:translateX(-50%);white-space:pre;
      background:#000000ad;border-radius:20px;padding:7px 14px;font:700 15px system-ui;pointer-events:none}
    :host([data-expanded]) .boost{top:calc(12px + env(safe-area-inset-top))}
    :host([data-expanded]) :is(header,footer){left:max(6px,env(safe-area-inset-left));right:max(6px,env(safe-area-inset-right))}
    .cc svg{transition:transform .16s,opacity .16s}
    .cc[aria-pressed=true] svg{fill:currentColor;stroke-width:1.5;fill-rule:evenodd}
    .cc:active svg{transform:scale(.88)}
    .cc:disabled{opacity:.45}
    @media(prefers-reduced-motion:reduce){.cc svg{transition:none}}
    [hidden]{display:none!important}
  `;
  root.appendChild(style);
  function element(parent,tag,cls="") {
    const el = document.createElement(tag);
    el.className = cls;
    parent.appendChild(el);
    return el;
  }
  const surface = element(root,"section");
  const boost=element(root,"span","boost");
  boost.hidden=true;
  const top = element(surface,"header"), bar = element(surface,"footer");
  const leading=element(top,"div"), trailing=element(top,"div");
  let settingsID=0, opening=false;
  const icons = {
    play:"M6 4L20 12L6 20Z", pause:"M8 5V19M16 5V19", download:"M12 3V15M6 10L12 16L18 10M4 16V21H20V16",
    expand:"M4 9V4H9M15 4H20V9M20 15V20H15M9 20H4V15", sound:"M3 9H7L12 5V19L7 15H3ZM16 8Q20 12 16 16M19 5Q25 12 19 19",
    muted:"M3 9H7L12 5V19L7 15H3ZM16 9L22 15M22 9L16 15"
  };
  function icon(b,name) {
    if (b.dataset.icon === name) return;
    b.dataset.icon = name;
    const svg = document.createElementNS("http://www.w3.org/2000/svg","svg");
    svg.setAttribute("viewBox","0 0 24 24");
    const path = document.createElementNS(svg.namespaceURI,"path");
    path.setAttribute("d",icons[name]);
    svg.appendChild(path);
    b.replaceChildren(svg);
  }
  function button(parent,label,action) {
    const b = element(parent,"button");
    b.type = "button";
    b.setAttribute("aria-label",label);
    listen(b,"click",e => {
      e.stopPropagation();
      if (!e.isTrusted || held || surface.classList.contains("off")) return;
      reveal();
      action();
      changed=true;
    });
    return b;
  }
  function request(name) {
    if (!result.source || video.mediaKeys || video.error || pending) return;
    pending = {name, ticket:ui.ticket, source:result.source};
    if (name !== "save") return;
    pending.time = Math.max(0, Math.floor(video.currentTime * 1000));
    if (!video.videoWidth || !video.videoHeight || video.readyState < 2) return;
    try {
      const canvas = document.createElement("canvas");
      const scale = Math.min(1, 720 / Math.max(video.videoWidth, video.videoHeight));
      canvas.width = Math.round(video.videoWidth * scale);
      canvas.height = Math.round(video.videoHeight * scale);
      canvas.getContext("2d").drawImage(video, 0, 0, canvas.width, canvas.height);
      const jpeg = canvas.toDataURL("image/jpeg", 0.8);
      if (jpeg.length < 256000) pending.cover = jpeg.split(",")[1];
    } catch { /* Cross-origin frames can be recovered from a completed download. */ }
  }
  // A tap on Play must never leave the page, including lazy sources.
  // Hand control back to the site if the WebView cannot play its format.
  let assigned = "";
  function fallback() {
    if (document[key]?.node !== node) return;
    video[failed] = identity;
    remove();
    if (assigned && video.src === assigned) {
      video.removeAttribute("src");
      video.load();
    }
  }
  function toggle() {
    if (!video.paused) return video.pause();
    if (!video.currentSrc && !video.src && !video.querySelector("source[src]")) {
      const lazy = video.getAttribute("data-source") || video.getAttribute("data-src");
      try {
        if (!lazy || new URL(lazy, document.baseURI).href !== result.source) return fallback();
      } catch (_) { return fallback(); }
      assigned = result.source;
      video.src = assigned;
    }
    // A new source interrupts a pending play request. That is not a format the WebView cannot play.
    video.play().catch(error=>{ if (error?.name!=="AbortError") fallback(); });
  }
  // Keep the site's media element in place. Moving it to another document
  // or requesting native video fullscreen would discard custom controls.
  let expanded=false, previousScroll, previousZoom, backdrop;
  const restore=[];
  function temporary(el,prop,value) {
    const old=el.style.getPropertyValue(prop), priority=el.style.getPropertyPriority(prop);
    el.style.setProperty(prop,value,"important");
    restore.push(()=>el.style.setProperty(prop,old,priority));
  }
  function collapse() {
    if (!expanded) return;
    resetTouches();
    expanded=false;
    panX=panY=0;
    direction=null;
    locked=false;
    updateRotation();
    closeSettings();
    backdrop.remove();
    node.removeAttribute("data-expanded");
    while (restore.length) restore.pop()();
    zoom=previousZoom;
    resize(false);
    window.scrollTo(...previousScroll);
    position();
    sync();
    icon(full,"expand");
    full.setAttribute("aria-label",ui.full);
    requestAnimationFrame(()=>{ if (node.isConnected) { resize(); reveal(); } });
  }
  function expand() {
    if (expanded) return collapse();
    previousScroll=[scrollX,scrollY];
    previousZoom=zoom;
    expanded=true;
    for (let el=video.parentElement;el;el=el.parentElement) {
      const css=getComputedStyle(el);
      for (const prop of ["transform","translate","scale","rotate","filter","perspective","contain","clip-path","backdrop-filter"])
        if (css.getPropertyValue(prop) && css.getPropertyValue(prop)!=="none") temporary(el,prop,"none");
      if (css.contentVisibility!=="visible") temporary(el,"content-visibility","visible");
      if (css.containerType!=="normal") temporary(el,"container-type","normal");
      if (css.willChange!=="auto") temporary(el,"will-change","auto");
      if (css.position!=="static") temporary(el,"z-index","2147483644");
    }
    // Save longhands individually. A shorthand can read as empty for partial inline styles.
    for (const el of [document.documentElement, document.body]) {
      temporary(el,"overflow-x","hidden");
      temporary(el,"overflow-y","hidden");
    }
    temporary(document.documentElement,"background-color","black");
    backdrop=document.createElement("div");
    backdrop.style.cssText="position:fixed!important;inset:0!important;background:black!important;z-index:2147483644!important";
    video.before(backdrop);
    temporary(video,"translate","0px 0px");
    for (const [prop,value] of Object.entries({position:"fixed",width:"100%",height:"100%",
      "max-width":"none","max-height":"none",transform:"none"}))
      temporary(video,prop,value);
    for (const side of ["top","right","bottom","left"]) {
      temporary(video,side,"0");
      temporary(video,"margin-"+side,"0");
      temporary(video,"padding-"+side,"0");
    }
    for (const corner of ["top-left","top-right","bottom-left","bottom-right"])
      temporary(video,"border-"+corner+"-radius","0");
    node.setAttribute("data-expanded","");
    icons.shrink="M4 9H9V4M15 4V9H20M20 15H15V20M9 20V15H4";
    icon(full,"shrink");
    full.setAttribute("aria-label",ui.exit);
    resize();
    sync();
  }
  const full=button(ui.apple?trailing:leading,ui.full,expand);
  full.className="full";
  icon(full,"expand");
  listen(document,"keydown",e=>{if (expanded && e.key==="Escape") collapse();});
  const sound=button(ui.apple?leading:trailing,ui.sound,()=>{video.muted=!video.muted;});
  sound.className="sound";
  const download=button(surface,ui.download,()=>request("download"));
  download.className="side";
  icon(download,"download");
  download.hidden=/\.flv(?:[?#]|$)/i.test(result.source);
  const center = button(surface,ui.play,toggle);
  center.className = "center";
  icon(center,"play");
  function jumpButton(seconds,label) {
    const b=button(surface,label,()=>{
      if (!video.seekable.length) return;
      video.currentTime=Math.max(video.seekable.start(0),Math.min(
        video.seekable.end(video.seekable.length-1),video.currentTime+seconds));
    });
    b.className=seconds<0?"jump back":"jump forward";
    icons.jump="M5 6A9 9 0 1 1 3 14M5 2V6H10";
    icon(b,"jump");
    if (seconds>0) b.firstChild.style.transform="scaleX(-1)";
    element(b,"span").textContent="10";
    return b;
  }
  const back=jumpButton(-10,ui.back), forward=jumpButton(10,ui.forward);
  const play = button(bar,ui.play,toggle);
  const elapsed = element(bar,"time");
  const timeline = element(bar,"div","timeline");
  const seek = element(timeline,"input");
  const coverage = element(timeline,"canvas");
  coverage.setAttribute("aria-hidden","true");
  coverage.height=12;
  let generated=[], downloaded=[];
  function drawRanges() {
    const total=video.duration*1000;
    const width=coverage.clientWidth*2;
    if (!width) return;
    if (coverage.width!==width) coverage.width=width;
    const ctx=coverage.getContext("2d");
    ctx.clearRect(0,0,width,12);
    if (!Number.isFinite(total) || total<=0) return;
    function span(start,end) {
      if (end>start) ctx.rect(start/total*width,0,(end-start)/total*width,coverage.height);
    }
    ctx.beginPath();
    const buffered=video.buffered;
    for (let i=0;i<buffered.length;++i) span(buffered.start(i)*1000,buffered.end(i)*1000);
    for (const part of downloaded) span(part.start,part.end);
    ctx.fillStyle="#777";
    ctx.fill();
    const captions=new Path2D();
    for (const {start,end} of generated) {
      if (end>start) captions.rect(start/total*width,0,(end-start)/total*width,coverage.height);
    }
    ctx.fillStyle="#aaa";
    ctx.fill(captions);
    ctx.save();
    ctx.clip();
    ctx.fillStyle="#ddd";
    ctx.fill(captions);
    ctx.restore();
    ctx.fillStyle="#fff";
    ctx.fillRect(0,0,Number(seek.value)*1000/total*width,12);
  }
  listen(video,"progress",drawRanges);
  seek.type="range"; seek.min="0"; seek.step="0.1"; seek.setAttribute("aria-label",ui.position);
  let sliding=false;
  listen(seek,"input",()=>{sliding=true;elapsed.textContent=clock(Number(seek.value));drawRanges();reveal();});
  listen(seek,"change",()=>{
    sliding=false;
    if (Number.isFinite(video.duration)) video.currentTime=Number(seek.value);
  });
  // A swipe near the bottom must not jump to the finger. The rail answers taps
  // and drags of its thumb, and every other drag stays a relative swipe.
  function railPoint(x,y) {
    if (seek.disabled || surface.classList.contains("off")) return null;
    const box=seek.getBoundingClientRect();
    if (!box.width || x<box.left || x>box.right || Math.abs(y-box.top-box.height/2)>14) return null;
    const thumb=ui.apple?26:14, span=Math.max(1,box.width-thumb), total=Number(seek.max);
    const at=Number(seek.value)/total;
    return {time:Math.max(0,Math.min(1,(x-box.left-thumb/2)/span))*total,
      grab:Math.abs(x-box.left-thumb/2-at*span)<=26};
  }
  function slideTo(time) {
    sliding=true;
    seek.value=String(time);
    elapsed.textContent=clock(time);
    drawRanges();
    reveal();
  }
  const duration = element(bar,"time");
  const rate = button(bar,ui.rate,()=>{
    const rates=ui.apple?[0.75,1,1.25,1.5,2,3]:[0.75,1,1.25,1.5,2];
    setSpeed(video,rates[(rates.indexOf(speed(video))+1)%rates.length]);
    sync();
  });
  const tracks = () => Array.from(video.textTracks || []).filter(t=>["subtitles","captions"].includes(t.kind));
  let active=!!ui.active, savedVideo=!!ui.saved;
  const onDemand=()=>!!result.source && Number.isFinite(video.duration) && video.duration>0 && !/\.flv(?:[?#]|$)/i.test(result.source);
  const cc = button(ui.apple?leading:trailing,ui.cc,()=>{
    const list=tracks();
    if (active || !list.length) return request(active?"stop":"generate");
    const next=list.some(t=>t.mode==="showing")?-1:0;
    list.forEach((t,i)=>t.mode=i===next?"showing":"disabled");
    sync();
  });
  cc.className="cc";
  // Use a caption bubble on Apple and an outlined closed-caption tile on Android.
  const bubble="M6 3.5H18Q22 3.5 22 7.5V14Q22 18 18 18H11L6 21.5V18Q2 18 2 14V7.5Q2 3.5 6 3.5Z";
  const tile="M4 4H20Q22 4 22 6V18Q22 20 20 20H4Q2 20 2 18V6Q2 4 4 4Z";
  const letters="M10 10V9H6.5V15H10V14M17.5 10V9H14V15H17.5V14";
  const lines="M6.5 9H11M14 9H17.5M6.5 13H8M11 13H17.5";
  icons.ccOff=ui.apple?bubble+lines:tile+letters;
  icons.ccOn=ui.apple?bubble:tile;
  function syncCaptions() {
    const list=tracks(), enabled=active || list.some(t=>t.mode==="showing");
    cc.disabled=!result.source && !list.length;
    cc.setAttribute("aria-pressed",String(enabled));
    cc.setAttribute("aria-label",(active?ui.stop:!list.length?ui.create:enabled?ui.hide:ui.show) || ui.cc);
    icon(cc,enabled?"ccOn":"ccOff");
    if (enabled && cc.firstChild.childNodes.length===1) {
      const detail=document.createElementNS(cc.firstChild.namespaceURI,"path");
      detail.setAttribute("d",ui.apple?lines:letters);
      detail.setAttribute("style","fill:none;stroke:#191b20;stroke-width:1.8");
      cc.firstChild.appendChild(detail);
    }
  }
  let holdRate=ui.hold, zoom=1, sx=1, sy=1, ratio=0;
  let panX=0, panY=0;
  function placePicture(w,h) {
    const fit=getComputedStyle(video).objectFit;
    const aspect=ratio || (fit==="contain" && video.videoHeight?video.videoWidth/video.videoHeight:0);
    const rw=aspect?Math.min(w,h*aspect):w;
    const rh=aspect?Math.min(h,w/aspect):h;
    const x=Math.max(0,(rw*zoom-w)/2), y=Math.max(0,(rh*zoom-h)/2);
    panX=Math.min(x,Math.max(-x,panX));
    panY=Math.min(y,Math.max(-y,panY));
    video.style.setProperty("translate",panX+"px "+panY+"px","important");
  }
  function resize(updatePosition=true) {
    const w=video.offsetWidth, h=video.offsetHeight;
    if (!w || !h) return;
    if (expanded) placePicture(w,h);
    if (zoom===1 && !ratio && sx===1 && sy===1) {
      if (updatePosition) position();
      return;
    }
    sx=zoom*(ratio?Math.min(1,ratio*h/w):1);
    sy=zoom*(ratio?Math.min(1,w/h/ratio):1);
    override("transform-origin","center");
    override("scale",sx+" "+sy);
    const inset=n=>Math.max(0,50-50/n)+"%";
    override("clip-path",expanded?"inset(0)":"inset("+inset(sy)+" "+inset(sx)+")");
    if (updatePosition) position();
  }
  // Only the native sheet owns the presentation. Keep playback state on the original element.
  const fits=[["contain",0],["cover",0],["fill",0],["fill",16/9],["fill",4/3]];
  function closeSettings() {
    settingsID=0;
    opening=false;
    reveal();
  }
  function takeSettings() {
    if (!opening) return;
    opening=false;
    const list=tracks().slice(0,64);
    const fit=fits.findIndex(([mode,aspect])=>ratio===aspect && getComputedStyle(video).objectFit===mode);
    return {id:settingsID,ticket:ui.ticket,speed:speed(video),hold:holdRate,zoom:Math.round(zoom*100),
      fit:Math.max(0,fit),save:onDemand(),saved:savedVideo,generate:!!result.source,active,
      track:list.findIndex(t=>t.mode==="showing"),
      tracks:list.map((t,i)=>(t.label || t.language || "CC "+(i+1)).slice(0,120))};
  }
  function configure(id,action,value,keyFromApp) {
    if (!controlKey || keyFromApp!==controlKey) return false;
    if (!id || id!==settingsID || document[key]?.node!==node || !video.isConnected ||
        video.mediaKeys || video.error) return false;
    if (action==="close") {closeSettings();return true;}
    pinchUntil=0;
    if (action==="fit" && Number.isInteger(value) && fits[value]) {
      const [mode,aspect]=fits[value];
      ratio=aspect;
      override("object-fit",mode);
      resize();
    } else if (action==="zoom" && Number.isFinite(value) && value>=50 && value<=250) {
      zoom=value/100;
      resize();
    } else if ((action==="speed" || action==="hold") && Number.isFinite(value) && value>=.1 && value<=30) {
      if (action==="hold") holdRate=value;
      else if (!setSpeed(video,value)) return false;
      else if (rateLimited()) { sync(); return "limited"; }
    } else if (action==="track" && !active && Number.isInteger(value) && value>=-1 && value<tracks().length) {
      tracks().forEach((t,i)=>t.mode=i===value?"showing":"disabled");
    } else if (result.source && ((action==="save" && onDemand() && !savedVideo) ||
               (action==="generate" && !active) || (action==="stop" && active))) {
      request(action);
      closeSettings();
    } else return false;
    sync();
    return true;
  }
  let direction=null, locked=false;
  icons.rotate="M3 9a9 9 0 1 1 1 8M3 3v6h6";
  icons.locked="M5 10H19V21H5ZM8 10V7a4 4 0 0 1 8 0v3";
  icons.unlocked="M5 10H19V21H5ZM8 10V7a4 4 0 0 1 8 0";
  const rotate=button(trailing,ui.orientation,()=>{
    if (!expanded || locked || ui.rotationAvailable===false) return;
    direction=innerWidth>innerHeight?"portrait":"landscape";
  });
  const lock=button(trailing,ui.lock,()=>{locked=!locked;updateRotation();});
  rotate.className=lock.className="rotation";
  icon(rotate,"rotate");
  function updateRotation() {
    rotate.hidden=lock.hidden=!ui.orientation || ui.rotationAvailable===false;
    rotate.disabled=locked;
    lock.setAttribute("aria-label",locked?ui.unlock:ui.lock);
    icon(lock,locked?"locked":"unlocked");
  }
  updateRotation();
  const more=button(trailing,ui.more,()=>{
    settingsID=1+Math.floor(Math.random()*2147483646);
    opening=true;
    reveal();
  });
  more.className="more";
  icons.more=ui.apple?"M5 12h.1M12 12h.1M19 12h.1":"M12 5v.1M12 12v.1M12 19v.1";
  icon(more,"more");
  more.firstChild.style.strokeWidth="3.8";
  const clock = t => !Number.isFinite(t) ? "--:--" :
    [Math.floor(t/3600),Math.floor(t/60)%60,Math.floor(t)%60].slice(t<3600?1:0)
      .map(n=>String(n).padStart(2,"0")).join(":");
  function sync() {
    icon(play,video.paused?"play":"pause");
    icon(sound,video.muted?"muted":"sound");
    sound.setAttribute("aria-label",video.muted?ui.unmute:ui.sound);
    const width=node.clientWidth, height=node.clientHeight;
    const scale=expanded?1:Math.min(1,Math.max(.72,Math.min(width/500,height/280)));
    surface.style.setProperty("--scale",String(scale));
    center.hidden=height<148;
    play.hidden=!center.hidden;
    icon(center,video.paused?"play":"pause");
    back.hidden=forward.hidden=center.hidden || width<300 ||
      !Number.isFinite(video.duration) || !video.seekable.length;
    const display=readClock(video);
    if (!sliding && !video.seeking) elapsed.textContent=clock(display.currentTime);
    duration.textContent=clock(display.duration);
    seek.disabled=!Number.isFinite(video.duration);
    download.hidden=!result.source || video.duration===Infinity || /\.flv(?:[?#]|$)/i.test(result.source);
    seek.max=Number.isFinite(display.duration)?String(display.duration):"1";
    if (!sliding && !video.seeking) seek.value=String(display.currentTime);
    drawRanges();
    const label=speed(video)+"×";
    if (rate.textContent!==label) rate.textContent=label;
    if (holding!=null) boost.textContent=boostLabel();
    syncCaptions();
  }
  function rateLimited() { return !!ui.apple && !!document[Symbol.for("kotolia.hls")]?.limited?.(video); }
  function boostLabel() {
    if (rateLimited()) return labels.limit;
    const value=speed(video);
    return value+"×  "+(value>1?labels.fast:labels.play);
  }
  function reveal() {
    clearTimeout(timeout);
    surface.classList.remove("off");
    if (!video.paused && !settingsID && holding==null) timeout=setTimeout(()=>surface.classList.add("off"),2700);
  }
  // Keep the site's playhead untouched until release. MSE blobs cannot be
  // attached to a second decoder; retain a small ring of already displayed frames.
  const scrub=element(root,"div","scrub"), slot=element(scrub,"div","frames");
  const origin=element(slot,"canvas"), still=element(slot,"canvas","target"), stamp=element(scrub,"span");
  scrub.hidden=slot.hidden=true;
  let drag, probe, frameTimer, tapTimer, lastTap, lastSample=-1;
  const frames=[];
  function paint(target,source) {
    if (!source.videoWidth || source.readyState<2) return false;
    const scale=Math.min(224/source.videoWidth,126/source.videoHeight);
    target.width=Math.max(1,Math.round(source.videoWidth*scale));
    target.height=Math.max(1,Math.round(source.videoHeight*scale));
    try {
      target.getContext("2d").drawImage(source,0,0,target.width,target.height);
      return true;
    } catch { return false; }
  }
  listen(video,"timeupdate",()=>{
    if (!video.currentSrc.startsWith("blob:") || !Number.isFinite(video.duration) ||
        video.mediaKeys || Math.abs(lastSample-video.currentTime)<1) return;
    const canvas=frames.length<24?document.createElement("canvas"):frames.shift().canvas;
    if (paint(canvas,video)) {
      lastSample=video.currentTime;
      frames.push({time:lastSample,canvas});
    }
  });
  function previewFrame() {
    if (drag?.target==null || slot.hidden || video.mediaKeys || video.currentSrc!==drag.source) return;
    const target=drag.target;
    if (Math.abs(video.currentTime-target)<0.5 && paint(still,video)) {still.classList.add("ready");return;}
    if (video.currentSrc.startsWith("blob:")) {
      const near=frames.reduce((best,f)=>Math.abs(f.time-target)<Math.abs(best.time-target)?f:best,{time:Infinity});
      const found=Math.abs(near.time-target)<=1.25;
      still.classList.toggle("ready",found);
      if (found) {
        still.width=near.canvas.width;
        still.height=near.canvas.height;
        still.getContext("2d").drawImage(near.canvas,0,0);
      }
      return;
    }
    if (!/^https?:/.test(video.currentSrc) || video.srcObject) return;
    if (!probe) {
      probe=document.createElement("video");
      probe.muted=probe.playsInline=true;
      probe.preload="metadata";
      if (video.crossOrigin) probe.crossOrigin=video.crossOrigin;
      probe.onloadedmetadata=previewFrame;
      probe.onseeked=probe.onloadeddata=()=>{
        if (drag?.target==null || video.mediaKeys || video.currentSrc!==drag.source) return;
        if (Math.abs(probe.currentTime-drag.target)>0.6) {previewFrame();return;}
        if (paint(still,probe)) still.classList.add("ready");
      };
      probe.src=video.currentSrc;
    }
    if (probe.readyState && !probe.seeking && Number.isFinite(probe.duration)) {
      try { probe.currentTime=Math.min(target,Math.max(0,probe.duration-.04)); } catch {}
    }
  }
  function endPreview() {
    clearTimeout(frameTimer);
    frameTimer=null;
    if (probe) {
      probe.onseeked=probe.onloadedmetadata=probe.onloadeddata=null;
      probe.removeAttribute("src");
      probe.load();
      probe=null;
    }
    scrub.hidden=slot.hidden=true;
    still.classList.remove("ready");
    origin.width=still.width=0;
  }
  function updateTouchAction() {
    surface.style.touchAction=ui.swipe===false || window.visualViewport?.scale>1.01
      ? "auto" : "pan-y pinch-zoom";
  }
  updateTouchAction();
  if (window.visualViewport) listen(window.visualViewport,"resize",updateTouchAction);
  function release() {
    clearTimeout(holdTimer);
    if (drag?.target!=null) {
      endPreview();
      reveal();
    }
    if (drag?.slide) {
      sliding=false;
      sync();
    }
    drag=null;
    if (holding!=null) {
      setSpeed(video,holding);
      holding=null;
      boost.hidden=true;
      if (held && !video.paused) surface.classList.add("off");
      else reveal();
    }
  }
  // Keep the browser viewport fixed. Only the picture follows the pinch centroid.
  const touches=new Map();
  let moving=false, nativePinching=false, pinchUntil=0;
  function resetTouches() {
    touches.clear();
    nativePinching=false;
    pinchUntil=0;
    moving=false;
    release();
  }
  function transformStart() {
    release();
    held=moving=true;
    clearTimeout(tapTimer);
    clearTimeout(timeout);
    lastTap=null;
    surface.classList.add("off");
  }
  function touchCenter() {
    const [a,b]=touches.values();
    if (!b) return {...a,distance:0};
    return {x:(a.x+b.x)/2,y:(a.y+b.y)/2,distance:Math.hypot(b.x-a.x,b.y-a.y)};
  }
  function magnify(scale,x,y,dx,dy) {
    const old=zoom;
    zoom=Math.min(2.5,Math.max(Math.min(1,old),old*scale));
    const factor=zoom/old;
    panX=panX*factor+dx+x*(1-factor);
    panY=panY*factor+dy+y*(1-factor);
    resize(false);
  }
  function pinch(id,token,scale,x,y,dx,dy) {
    if (!ui.nativePinch || id!==layerID || !controlKey || token!==controlKey || !expanded || settingsID) return;
    if (scale===undefined) {
      nativePinching=moving=false;
      pinchUntil=performance.now()+150;
      reveal();
      return;
    }
    if (![scale,x,y,dx,dy].every(Number.isFinite) || scale<=0) return;
    if (!nativePinching) {
      touches.clear();
      transformStart();
      nativePinching=true;
    }
    const box=surface.getBoundingClientRect();
    magnify(scale,x*box.width,y*box.height,dx*box.width,dy*box.height);
  }
  function transform(e) {
    if (!expanded || !touches.has(e.pointerId)) return false;
    const before=touchCenter();
    touches.set(e.pointerId,{x:e.clientX,y:e.clientY});
    if (!moving) return false;
    const after=touchCenter(), box=surface.getBoundingClientRect();
    magnify(before.distance>1 && after.distance>1?after.distance/before.distance:1,
      before.x-box.left-box.width/2,before.y-box.top-box.height/2,after.x-before.x,after.y-before.y);
    return true;
  }
  function finishTouch(e) {
    if (!touches.has(e.pointerId)) return false;
    if (touches.size>=2 && moving) pinchUntil=performance.now()+150;
    touches.delete(e.pointerId);
    if (!moving) return false;
    if (!touches.size) {
      moving=false;
      reveal();
    }
    return true;
  }
  listen(surface,"contextmenu",e=>e.preventDefault());
  listen(surface,"pointerdown",e=>{
    if (!e.isTrusted || e.button!==0 || nativePinching) return;
    if (expanded && ui.nativePinch && !e.isPrimary) {
      release();
      held=true;
      return;
    }
    if (expanded && !settingsID && (e.target===surface || center.contains(e.target) ||
        back.contains(e.target) || forward.contains(e.target))) {
      touches.set(e.pointerId,{x:e.clientX,y:e.clientY});
      if (touches.size>1) {
        transformStart();
        surface.setPointerCapture(e.pointerId);
        return;
      }
    }
    if (!e.isPrimary) return release();
    held=false;
    // When the page itself is magnified, a horizontal drag pans the page.
    if (!expanded && window.visualViewport?.scale > 1.01) return;
    if (settingsID || (e.target!==surface && !center.contains(e.target) &&
        !back.contains(e.target) && !forward.contains(e.target))) return;
    const box=surface.getBoundingClientRect();
    const x=e.clientX-box.left;
    if (e.target===surface && railPoint(e.clientX,e.clientY)?.grab) {
      drag={id:e.pointerId,x:e.clientX,y:e.clientY,slide:true,source:video.currentSrc};
      return;
    }
    const canSeek=ui.swipe!==false && x>24 && x<box.width-24 &&
      Number.isFinite(video.duration) && video.duration>0 && video.seekable.length>0;
    drag={id:e.pointerId,x:e.clientX,y:e.clientY,width:box.width,origin:video.currentTime,canSeek,
      source:video.currentSrc,span:Math.min(120,video.duration,Math.max(10,video.duration/(ui.apple?10:ui.android?3:10)))};
    if (video.paused) return;
    holdTimer=setTimeout(()=>{
      holding=speed(video);
      held=setSpeed(video,holdRate);
      if (!held) return release();
      clearTimeout(timeout);
      surface.classList.add("off");
      boost.textContent=boostLabel();
      boost.hidden=false;
    },420);
  });
  listen(surface,"pointermove",e=>{
    if (transform(e)) return;
    if (!drag || e.pointerId!==drag.id || holding!=null) return;
    const dx=e.clientX-drag.x, dy=e.clientY-drag.y;
    if (drag.slide) {
      if (drag.time==null && Math.abs(dx)<4) return;
      if (drag.time==null) {
        held=true;
        clearTimeout(tapTimer);
        lastTap=null;
        surface.setPointerCapture(e.pointerId);
      }
      const box=seek.getBoundingClientRect(), thumb=ui.apple?26:14;
      drag.time=Math.max(0,Math.min(1,(e.clientX-box.left-thumb/2)/Math.max(1,box.width-thumb)))*Number(seek.max);
      slideTo(drag.time);
      return;
    }
    if (drag.target==null) {
      if (Math.hypot(dx,dy)<9) return;
      // Wait for a clear direction instead of dropping a slightly diagonal swipe.
      if (drag.canSeek && !(expanded && zoom>1) && Math.abs(dx)<=Math.abs(dy) &&
          Math.abs(dy)<=Math.abs(dx)*1.3 && Math.hypot(dx,dy)<28) return;
      clearTimeout(holdTimer);
      held=true;
      if (expanded && zoom>1) {
        transformStart();
        surface.setPointerCapture(e.pointerId);
        panX+=dx;
        panY+=dy;
        resize(false);
        return;
      }
      if (!drag.canSeek || Math.abs(dx)<=Math.abs(dy)) return release();
      surface.setPointerCapture(e.pointerId);
      clearTimeout(tapTimer);
      lastTap=null;
      surface.classList.add("off");
      // Reserve the image area before showing the timestamp, even while the probe is loading.
      slot.hidden=!!video.mediaKeys || !!video.srcObject || !/^(https?:|blob:)/.test(drag.source) || !video.videoWidth;
      if (!slot.hidden) paint(origin,video);
      scrub.hidden=false;
      clearTimeout(timeout);
    }
    const ranges=video.seekable;
    if (!ranges.length || video.currentSrc!==drag.source) return release();
    const target=drag.origin+drag.span*Math.max(-1,Math.min(1,dx/drag.width));
    drag.target=Math.max(ranges.start(0),Math.min(target,ranges.end(ranges.length-1)));
    const delta=drag.target-drag.origin;
    stamp.textContent=clock(drag.target)+"   "+(delta<0?"−":"+")+clock(Math.abs(delta));
    if (!frameTimer) frameTimer=setTimeout(()=>{frameTimer=null;previewFrame();},75);
  });
  listen(surface,"pointerup",e=>{
    if (finishTouch(e)) return;
    const end=drag;
    release();
    if (end?.time!=null && e.pointerId===end.id && video.currentSrc===end.source) {
      if (Number.isFinite(video.duration)) video.currentTime=end.time;
      reveal();
      return;
    }
    if (end?.target!=null && e.pointerId===end.id && video.currentSrc===end.source &&
        video.seekable.length && Number.isFinite(video.duration)) video.currentTime=end.target;
  });
  for (const name of ["pointercancel","pointerleave","lostpointercapture"]) listen(surface,name,e=>{
    // Moving the capture from a button to the surface also reports a loss, from the button.
    if (name==="lostpointercapture" && e.target!==surface) return;
    if (!finishTouch(e) && drag?.id===e.pointerId) release();
  });
  listen(window,"blur",resetTouches);
  listen(video,"pause",()=>{
    if (!ui.apple || !document[Symbol.for("kotolia.hls")]?.current(video)?.loading) release();
  });
  listen(document,"visibilitychange",resetTouches);
  listen(surface,"click",e=>{
    e.stopPropagation();
    if (!e.isTrusted || held || e.target!==surface) return;
    if (settingsID) { closeSettings(); return; }
    const point=railPoint(e.clientX,e.clientY);
    if (point) {
      clearTimeout(tapTimer);
      lastTap=null;
      if (Number.isFinite(video.duration)) video.currentTime=point.time;
      seek.value=String(point.time);
      reveal();
      return;
    }
    const x=(e.clientX-surface.getBoundingClientRect().left)/surface.clientWidth;
    if (lastTap!=null && Math.abs(lastTap-x)<.22) {
      clearTimeout(tapTimer);
      lastTap=null;
      if (x>=.35 && x<=.65) toggle();
      else if (video.seekable.length && Number.isFinite(video.duration))
        video.currentTime=Math.max(0,Math.min(video.duration,video.currentTime+(x<.35?-10:10)));
      reveal();
      return;
    }
    clearTimeout(tapTimer);
    lastTap=x;
    tapTimer=setTimeout(()=>{
      lastTap=null;
      if (surface.classList.contains("off")) reveal();
      else surface.classList.add("off");
    },260);
  });
  // The app handles sheets, orientation and zoom feedback. The page owns every control.
  function nativeStatus(id) {
    if (id!==layerID || !node.isConnected || !video.isConnected || video.mediaKeys || video.error) return null;
    const zoomHint=expanded && !settingsID && (nativePinching || touches.size>=2 || performance.now()<pinchUntil)
      ? Math.round(zoom*100) : 0;
    const scan=changed || opening || !!pending;
    changed=false;
    return {scan,zoomHint,levels:expanded && !settingsID && zoom<=1 && holding==null && drag?.target==null && !drag?.slide?1:0};
  }
  function position() {
    if (!video.isConnected || !node.isConnected || video.parentElement!==node.parentElement || video.mediaKeys) return remove();
    if (document.fullscreenElement===video || video.webkitDisplayingFullscreen) {
      video.controls=true;
      return;
    }
    if (expanded) return;
    const rect=video.getBoundingClientRect();
    const width=rect.width/sx, height=rect.height/sy;
    const r={left:rect.left+(rect.width-width)/2,top:rect.top+(rect.height-height)/2,width,height};
    if (r.width<200 || r.height<100 || getComputedStyle(video).visibility==="hidden") return remove();
    if (video.controls) video.controls=false;
    const base=node.offsetParent;
    const b=base?.getBoundingClientRect();
    const rootBase=!base || base===document.body && getComputedStyle(base).position==="static";
    // Siblings share layout coordinates, independent of the visual viewport during a pinch.
    const local=base && video.offsetParent===base && getComputedStyle(video).transform==="none";
    const x=local?video.offsetLeft:rootBase?r.left+scrollX:r.left-b.left+base.scrollLeft-base.clientLeft;
    const y=local?video.offsetTop:rootBase?r.top+scrollY:r.top-b.top+base.scrollTop-base.clientTop;
    for (const [prop,value] of Object.entries({left:x,top:y,width:local?video.offsetWidth:r.width,height:local?video.offsetHeight:r.height}))
      node.style.setProperty(prop,value+"px","important");
  }
  try {
    if (getComputedStyle(video).position==="static") override("position","relative");
    override("z-index","2147483645");
    video.controls=false;
    video.playsInline=true;
    video.after(node);
    const observer=new ResizeObserver(()=>{
      if (expanded || ratio) resize();
      else position();
      sync();
    });
    const sizes=new ResizeObserver(drawRanges);
    sizes.observe(coverage);
    controller.signal.addEventListener("abort",()=>sizes.disconnect());
    observer.observe(video);
    observer.observe(video.parentElement);
    observer.observe(node);
    controller.signal.addEventListener("abort",()=>observer.disconnect());
    listen(window,"resize",()=>expanded?resize():position());
    listen(document,"fullscreenchange",position);
    listen(video,"webkitendfullscreen",position);
    listen(window,"pagehide",remove);
    listen(video,"error",fallback);
    for (const event of ["play","pause","ended","volumechange","timeupdate","ratechange","loadedmetadata"])
      listen(video,event,()=>{sync();if (event==="pause" || event==="play") reveal();});
    document[key]={node, video, identity, layerID, nativeStatus, pinch, get source(){return result.source;},
      get settingsID(){return settingsID;},get opening(){return opening;},takeSettings,configure,
      get rotation(){return {direction:direction??ui.defaultDirection??"video",locked:locked?1:0,ticket:ui.ticket};}, remove, expand, collapse,
      get expanded(){return expanded;},
      get visible(){return !surface.classList.contains("off") && !settingsID;},
      frame(){
        if (!video.isConnected || video.mediaKeys || video.error) return null;
        const r=node.getBoundingClientRect();
        const viewport=window.visualViewport;
        const w=viewport?.width || innerWidth, h=viewport?.height || innerHeight;
        return {needsBuffer:needsBuffer(video),source:result.source,time:Math.round(readClock(video).currentTime*1000),duration:Number.isFinite(readClock(video).duration)?Math.round(readClock(video).duration*1000):0,
          documentRect:[r.left+scrollX,r.top+scrollY,r.width,r.height,w],
          playing:video.paused?0:1,x:(r.left-(viewport?.offsetLeft||0))/w,y:(r.top-(viewport?.offsetTop||0))/h,
          width:r.width/w,height:r.height/h,viewportAspect:h/w,expanded,hide:!settingsID && scrub.hidden?0:1,bar:surface.classList.contains("off")?0:44/h};
      },
      refresh(next,source){
      ui=next;
      if (source!==result.source) {
        result.source=source;
        pending=null;
        closeSettings();
      }
      updateRotation();
      generated=ui.active && Array.isArray(ui.captionRanges)?ui.captionRanges:[];
      downloaded=Array.isArray(ui.downloaded)?ui.downloaded:[];
      savedVideo=!!ui.saved;
      active=!!ui.active;
      if (active) for (const t of tracks()) if (t.mode==="showing") t.mode="disabled";
      position(); sync();
      const intent=pending;
      pending=null;
      return intent;
    }};
    position(); sync(); reveal();
    result.inlineControls = nodeActive();
    result.layerID=layerID;
  } catch (_) { remove(); }
})

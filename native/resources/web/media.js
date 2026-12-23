// Evaluated in the active top-level document. No native object is exposed.
(({ui, apple = false, host, blockAds = false, script, action, rate, holdSpeed = 3, fastLabel = "Fast-forwarding", playLabel = "Playing", limitLabel = "This video supports up to 2×."}, inline) => {
  // Only hide explicitly labelled ad containers. Removing the stylesheet
  // restores the page without reloading it or overwriting inline styles.
  const overlays = ".ad-popup,.ads-popup,.popup-ad,.ad-modal,.ad-overlay,.advertisement-overlay," +
    "[data-ad-overlay],[data-popup-ad],.preroll-ad-overlay";
  if (!action && document.head) {
    const style = document.head.querySelector("style[data-kotolia-ads]");
    if (!blockAds) style?.remove();
    else if (!style) {
      const rules = document.createElement("style");
      rules.setAttribute("data-kotolia-ads", "");
      rules.textContent = overlays.split(",").map(s =>
        s + ":not(:has(video,audio,button,[role=button]))").join(",") + "{display:none!important}";
      document.head.appendChild(rules);
    }
  }
  // Never infer a pre-roll from elapsed time. Use an enabled player action
  // and leave links, forms, countdowns and unlabelled controls alone.
  if (blockAds && !action) {
    const labels = /^(skip ads?|skip advertisement|跳过广告|跳過廣告|広告をスキップ)$/i;
    const selector = "button[data-skip-ad],button.vjs-skip-ad,button.videoAdUiSkipButton," +
      "button.ytp-skip-ad-button,button.ytp-ad-skip-button,button.skip-ad,button.ad-skip";
    const skip = Array.from(document.querySelectorAll("button,[role=button]")).find(el => {
      if (!el.matches(selector) && !labels.test((el.getAttribute("aria-label") || el.textContent || "").trim())) return false;
      const rect = el.getBoundingClientRect(), css = getComputedStyle(el);
      return !el.disabled && el.getAttribute("aria-disabled") !== "true" && !el.closest("a,form,[inert]") &&
        rect.width > 0 && rect.height > 0 && rect.bottom > 0 && rect.top < innerHeight &&
        css.visibility === "visible" && css.opacity !== "0" && css.pointerEvents !== "none";
    });
    if (skip) skip.click();
    else {
      // Finish only standalone creatives. A countdown over the main player
      // is insufficient evidence to seek inside the programme.
      const ads = "video[data-ad-video],video.vjs-tech.vjs-ad-playing,video.video-ads," +
        ".ima-ad-container video,.ima-ad-container-div video,.preroll-ad-overlay video,.ad-video-container video";
      for (const ad of document.querySelectorAll(ads)) {
        if (ad.paused || ad.ended || ad.seeking || ad.mediaKeys || !Number.isFinite(ad.duration) ||
            ad.duration <= 0 || !ad.seekable?.length || ad.seekable.end(ad.seekable.length-1) < ad.duration-0.1) continue;
        try { ad.currentTime = ad.duration; } catch (_) {}
      }
    }
  }
  const media = [...document.querySelectorAll("video,audio")];
  const expanded = document[Symbol.for("kotolia.inline")];
  const viewport = globalThis.visualViewport;
  const left = viewport?.offsetLeft || 0, top = viewport?.offsetTop || 0;
  const width = viewport?.width || globalThis.innerWidth || 0;
  const height = viewport?.height || innerHeight;
  const score = el => {
    if (expanded?.expanded && expanded.video === el && !el.error) return Infinity;
    const rect = el.getBoundingClientRect();
    if (el.tagName === "VIDEO" && (!rect.width || !rect.height || el.error ||
        getComputedStyle(el).visibility === "hidden")) return -1;
    // Feeds often contain dozens of nearly identical players. A sliver of
    // the next card must not steal the current player's subtitle controls.
    const visibleWidth = width ? Math.max(0, Math.min(left + width, rect.left + rect.width) -
      Math.max(left, rect.left)) : rect.width;
    const visibleHeight = Math.max(0, Math.min(top + height, rect.bottom) - Math.max(top, rect.top));
    const area = visibleWidth * visibleHeight;
    const distance = Math.abs(rect.top + rect.height / 2 - top - height / 2);
    const priority = area ? 1e9 + area * (1 - 0.05 * Math.min(1, distance / height)) : 0;
    return (!el.paused ? 1e10 : 0) + priority;
  };
  const scores = new Map(media.map(el => [el,score(el)]));
  const player = media.sort((a,b) => scores.get(b) - scores.get(a))[0];
  const validRate = value => Number.isFinite(value) && value >= 0.1 && value <= 30;
  const fastHLS = (apple || ui?.apple) && document[Symbol.for("kotolia.hls")];
  const original = el => fastHLS?.current?.(el)?.source || el?.currentSrc || el?.src;
  function clock(el) {
    const pending = fastHLS?.current?.(el);
    return pending?.loading ? {currentTime:pending.start, duration:pending.duration} : el;
  }
  function currentRate(el) {
    // While a faster engine gets ready the picture runs at the closest speed it has.
    const next = fastHLS?.current?.(el);
    return el?.__kotoliaStep?.speed ?? (next?.warming && next.rate > 2 ? next.rate : el?.playbackRate) ?? 1;
  }
  function setRate(el, speed) {
    if (!validRate(speed)) return false;
    if (fastHLS && !blocked) {
      try { if (fastHLS.set(el, speed)) return true; } catch (_) {}
    }
    if (fastHLS?.limit?.(el, speed)) return true;
    const old = el.__kotoliaStep;
    if (old) {
      clearInterval(old.timer);
      el.muted = old.muted;
      delete el.__kotoliaStep;
    }
    const before = el.playbackRate;
    try { el.playbackRate = speed; } catch (_) {}
    if (Math.abs(el.playbackRate - speed) < 0.001) return true;
    try { el.playbackRate = before; } catch (_) {}
    if (apple || ui?.apple) return false;
    // Engines with a rate ceiling can still scan a seekable video by time.
    if (!Number.isFinite(el.duration) || !el.seekable?.length) return false;
    const step = { speed, muted: el.muted };
    el.__kotoliaStep = step;
    el.muted = true;
    let last = performance.now();
    step.timer = setInterval(() => {
      const now = performance.now();
      if (!el.isConnected || el.ended || !Number.isFinite(el.duration) || el.playbackRate !== before) {
        setRate(el, el.playbackRate);
        return;
      }
      if (el.paused || document.hidden) { last = now; return; }
      if (el.seeking) return;
      const delta = Math.min(now - last, 500) / 1000;
      last = now;
      try {
        el.currentTime = Math.min(el.duration, Math.max(0, el.currentTime + delta * (speed - before)));
      } catch (_) { setRate(el, before); }
    }, 120);
    return true;
  }
  let rateError = false;
  // Only capture presses directly on the picture. Leave page buttons and scrubbers alone.
  if (typeof window !== "undefined" && !window.__kotoliaPress) {
    let timer, target, original, x, y, badge;
    const reset = () => {
      clearTimeout(timer);
      if (target && original != null) setRate(target, original);
      badge?.remove();
      target = original = badge = null;
    };
    window.__kotoliaPress = true;
    document.addEventListener("pointerdown", e => {
      reset();
      if (!e.isTrusted || !e.isPrimary || !(e.target instanceof HTMLVideoElement) || e.target.paused) return;
      target = e.target;
      x = e.clientX;
      y = e.clientY;
      timer = setTimeout(() => {
        if (!target || target.paused || !target.isConnected) return;
        original = currentRate(target);
        if (!setRate(target, validRate(holdSpeed) ? holdSpeed : 3)) return reset();
        const applied = currentRate(target);
        badge = document.createElement("span");
        badge.textContent = fastHLS?.limited?.(target) ? limitLabel : applied + "×  " + (applied > 1 ? fastLabel : playLabel);
        const rect = target.getBoundingClientRect();
        badge.style.cssText = `position:fixed;top:calc(max(${rect.top}px,env(safe-area-inset-top)) + 12px);left:${rect.left + rect.width / 2}px;transform:translateX(-50%);` + "font:700 15px system-ui;white-space:pre;border-radius:20px;padding:7px 14px;background:#000000ad;color:white;pointer-events:none;z-index:2147483647";
        document.body.appendChild(badge);
      }, 420);
    }, true);
    document.addEventListener("pointermove", e => {
      if (target && original == null && Math.hypot(e.clientX-x,e.clientY-y)>20) reset();
    }, true);
    for (const e of ["pointerup", "pointercancel", "blur", "pagehide"]) window.addEventListener(e, reset, true);
    document.addEventListener("visibilitychange", reset);
    document.addEventListener("pause", e => { if (target === e.target && !fastHLS?.current?.(target)?.loading) reset(); }, true);
  }
  const blocked = media.some(el => !!el.mediaKeys);
  const tracks = player ? Array.from(player.textTracks || []).filter(t =>
    t.kind === "subtitles" || t.kind === "captions") : [];
  if (action && player) {
    switch (action) {
      case "pause": player.pause(); break;
      case "play": player.paused ? player.play().catch(() => {}) : player.pause(); break;
      case "forward": case "back":
        if (Number.isFinite(player.duration))
          player.currentTime = Math.max(0, Math.min(player.duration, player.currentTime + (action === "forward" ? 10 : -10)));
        break;
      case "speed": {
        const rates = apple ? [0.75, 1, 1.25, 1.5, 2, 3] : [0.75, 1, 1.25, 1.5, 2];
        const next = rate === undefined ? rates[(rates.indexOf(currentRate(player)) + 1) % rates.length] : rate;
        rateError = !setRate(player, next);
        break;
      }
      case "cc": {
        const shown = tracks.some(t => t.mode === "showing");
        tracks.forEach((t,i) => t.mode = !shown && !i ? "showing" : "disabled");
        break;
      }
      case "fit": {
        const modes = ["contain", "cover", "fill"];
        player.style.objectFit = modes[(modes.indexOf(getComputedStyle(player).objectFit) + 1) % modes.length];
        break;
      }
      case "fullscreen":
        if (document[Symbol.for("kotolia.inline")]?.video===player) document[Symbol.for("kotolia.inline")].expand();
        else if (document.fullscreenElement) document.exitFullscreen().catch(() => {});
        else if (player.webkitEnterFullscreen) player.webkitEnterFullscreen();
        else if (player.requestFullscreen) player.requestFullscreen().catch(() => {});
        break;
    }
  }
  // Count only contiguous playable time at the playhead, adjusted for speed.
  function needsBuffer(el) {
    if (!el || el.paused || el.ended || el.error || !el.buffered || !Number.isFinite(el.duration)) return false;
    if (el.seeking || el.readyState < 3) return true;
    const time = el.currentTime;
    for (let i = 0; i < el.buffered.length; ++i) {
      const end = el.buffered.end(i);
      if (el.buffered.start(i) <= time && time <= end)
        return end < el.duration - 0.15 && end - time < 4 * currentRate(el);
    }
    return true;
  }
  const result = {
    needsBuffer: needsBuffer(player),
    blocked, player: !!player, playing: !!player && !player.paused,
    time: Math.floor((clock(player)?.currentTime || 0) * 1000),
    duration: Number.isFinite(clock(player)?.duration) ? Math.floor(clock(player).duration * 1000) : 0,
    tracks: tracks.length, captions: tracks.some(t => t.mode === "showing"),
    rate: currentRate(player), rateError, rateLimited: !!fastHLS?.limited?.(player), fit: player?.style.objectFit || "contain",
    links: [], source: "", error: false
  };
  if (action) return result;
  const slot = Symbol.for("kotolia.media.adapter");
  const enabled = !blocked && script && location.protocol === "https:" && host === location.hostname;
  const previous = document[slot];
  if (previous && (!enabled || !previous.matches(script))) previous.dispose();
  const webKey = Symbol.for("kotolia.webPlayer");
  const src = original(player);
  const webPlayer = !blocked && player?.tagName === "VIDEO" && !player.error &&
    /^https?:$/.test(location.protocol) && /^(blob:|https?:)/.test(src);
  const old = document[webKey];
  const pageID = webPlayer ? location.origin + location.pathname + location.search : "";
  if (old && (!webPlayer || old.video !== player || old.src !== src || old.pageID !== pageID)) {
    old.dispose?.();
    delete document[webKey];
  }
  if (webPlayer) {
    const state = document[webKey] ??= {
      video:player, src, pageID, key:Math.random().toString(36).slice(2),
      valid() {
        return document[webKey] === this && player.isConnected && !player.mediaKeys && !player.error &&
          original(player) === src && location.origin + location.pathname + location.search === pageID;
      },
      // Only the resource sheet requests a frame. Never fetch a poster or bypass canvas restrictions.
      thumbnail() {
        if (!this.valid() || player.readyState < 2 || !player.videoWidth || !player.videoHeight) return "";
        try {
          const canvas = document.createElement("canvas");
          const scale = Math.min(1, 320 / Math.max(player.videoWidth, player.videoHeight));
          canvas.width = Math.round(player.videoWidth * scale);
          canvas.height = Math.round(player.videoHeight * scale);
          canvas.getContext("2d").drawImage(player, 0, 0, canvas.width, canvas.height);
          const jpeg = canvas.toDataURL("image/jpeg", 0.76);
          return jpeg.length < 128000 ? jpeg.split(",")[1] || "" : "";
        } catch { return ""; }
      },
      frame() {
        if (!this.valid()) return null;
        const r=player.getBoundingClientRect(), v=window.visualViewport;
        const w=v?.width || innerWidth, h=v?.height || innerHeight;
        return {source:this.key, time:Math.round(clock(player).currentTime*1000),
          duration:Number.isFinite(clock(player).duration)?Math.round(clock(player).duration*1000):0,
          playing:player.paused?0:1,needsBuffer:needsBuffer(player),
          documentRect:[r.left+window.scrollX,r.top+window.scrollY,r.width,r.height,w],
          x:(r.left-(v?.offsetLeft||0))/w,y:(r.top-(v?.offsetTop||0))/h,width:r.width/w,height:r.height/h,viewportAspect:h/w,
          hide:r.width<1 || r.height<1?1:0,bar:42/h};
      }
    };
    result.webSource=state.key;
    result.previewReady = player.readyState >= 2 && player.videoWidth > 0;
  }
  if (blocked) {
    try { inline?.(player, result, null); } catch (_) {}
    return result;
  }
  const resources = performance.getEntriesByType("resource").slice(-512).reverse().map(r => r.name);
  function url(raw) {
    if (typeof raw !== "string" || !raw.trim() || raw.length > 8192) return "";
    try {
      const u = new URL(raw, document.baseURI);
      if (!/^https?:$/.test(u.protocol) || u.username || u.password ||
          !/\.(mp4|m4v|mov|webm|m3u8|flv|mkv)$/i.test(u.pathname)) return "";
      u.hash = "";
      return u.href;
    } catch (_) { return ""; }
  }
  // Some HTML5 players expose a blob for playback and a public manifest
  // in their container configuration. Only accept the declared video URL.
  function configuredSource(el) {
    const config = el.closest?.("[data-config]")?.getAttribute("data-config");
    if (!config || config.length > 65536) return "";
    try { return url(JSON.parse(config)?.video?.url); } catch (_) { return ""; }
  }
  const qualities = new Map();
  const sources = el => [original(el), el.src, configuredSource(el),
    el.getAttribute("data-hls"), el.getAttribute("data-manifest"), el.getAttribute("data-source"), el.getAttribute("data-src"),
    ...Array.from(el.querySelectorAll("source"), s => {
      const link = s.src || s.getAttribute("data-src");
      const label = s.getAttribute?.("data-quality") || s.getAttribute?.("label") || s.getAttribute?.("size") || s.getAttribute?.("res");
      if (label) qualities.set(url(link), /^\d{2,4}$/.test(label) ? label + "p" : label.slice(0, 32));
      return link;
    })].map(url).filter(Boolean);
  const declared = media.map(sources);
  const direct = declared.flat();
  const defaults = [...direct, ...resources.filter(x => /\.m3u8([?#]|$)/i.test(x)), ...resources];
  const builtin = defaults.map(url).filter(Boolean);
  function subtitleURL(raw) {
    if (typeof raw !== "string" || !raw.trim() || raw.length > 8192) return "";
    try {
      const u = new URL(raw, document.baseURI);
      if (!/^https?:$/.test(u.protocol) || u.username || u.password ||
          !/\.(vtt|srt|ass|ssa|ttml|dfxp)$/i.test(u.pathname)) return "";
      u.hash = "";
      return u.href;
    } catch (_) { return ""; }
  }
  const tracksFound = Array.from(player?.querySelectorAll("track") || [])
    .filter(t => ["subtitles","captions"].includes(t.kind))
    .map(t => ({url:t.src, language:t.srclang, title:t.label, associated:true, default:t.default ? 1 : 0}));
  const subtitleDefaults = [...tracksFound, ...resources.filter(subtitleURL)];
  const api = {player, media, resources, defaults:builtin.slice(), url, subtitleURL,
    subtitles:subtitleDefaults.map(t => typeof t === "string" ? {url:t} : {...t})};
  let found = builtin, subtitles = subtitleDefaults;
  if (enabled) {
    try {
      let state = document[slot];
      if (!state) {
        // Legacy bodies return an array immediately. Object plugins retain
        // their own state until page exit, replacement or deactivation.
        const objectScript = /(?:^|\n)\s*(?:const|let|var)\s+plugin\s*=/.test(script);
        const factory = new Function("api", '"use strict";\n' + script + (objectScript ? '\nreturn plugin;' : ''));
        const instance = factory(api);
        if (Array.isArray(instance)) found = instance;
        else {
          if (!instance || (typeof instance.detectVideos !== "function" &&
              typeof instance.detectSubtitles !== "function")) throw new TypeError("Missing detector");
          state = {matches:value => value === script, instance, dispose() {
            if (document[slot] !== this) return;
            delete document[slot];
            globalThis.removeEventListener?.("pagehide", unload);
            try { instance.onUnload?.(this.api); } catch (_) {}
          }};
          const unload = () => state.dispose();
          document[slot] = state;
          globalThis.addEventListener?.("pagehide", unload, {once:true});
          state.api = api;
          instance.onLoad?.(api);
        }
      }
      if (state) {
        state.api = api;
        const source = original(player) || "";
        if (player && (state.player !== player || state.source !== source))
          state.instance.onPlayerReady?.(api);
        state.player = player;
        state.source = source;
        const p = state.instance;
        if (p.detectVideos) found = p.detectVideos(api);
        if (p.detectSubtitles) subtitles = p.detectSubtitles(api);
      }
      if (!Array.isArray(found) || !Array.isArray(subtitles)) throw new TypeError("Expected arrays");
    } catch (_) {
      document[slot]?.dispose();
      result.error = true;
      found = builtin;
      subtitles = subtitleDefaults;
    }
  }
  function candidates(entries, parse, limit) {
    const seen = new Set(), items = [];
    for (const entry of entries.slice(0,128)) {
      const raw = typeof entry === "string" ? {url:entry} : entry;
      const link = parse(raw?.url);
      if (!link || seen.has(link)) continue;
      seen.add(link);
      const text = key => typeof raw[key] === "string" ? raw[key].trim().slice(0,120) : "";
      items.push({url:link, title:text("title"), quality:text("quality"), language:text("language"),
        format:new URL(link).pathname.split(".").pop().toLowerCase(), current:raw.current === true,
        associated:raw.associated === true ? 1 : 0, default:raw.default === 1 ? 1 : 0});
      if (items.length === limit) break;
    }
    return items;
  }
  result.videos = candidates(found, url, 32);
  result.links = result.videos.map(v => v.url);
  result.subtitles = candidates(subtitles, subtitleURL, 32);
  const chosen = result.videos.filter(v => v.current);
  const current = declared[0]?.[0] || "";
  if (result.links.includes(current)) {
    result.source = current;
  }
  else if (chosen.length === 1) result.source = chosen[0].url;
  else if (player && result.links.length === 1 && !declared.slice(1).some(group => group.includes(result.links[0])))
    result.source = result.links[0];
  // A page can preload unrelated MP4 thumbnails while its only MSE player
  // consumes HLS. Never pick an ad, a second player's manifest or an audio track.
  if (!enabled && !current && player && /^blob:/.test(src) &&
      media.filter(el => /^blob:/.test(original(el) || "")).length===1) {
    const manifests = result.videos.filter(v => v.format==="m3u8" &&
      !declared.slice(1).some(group => group.includes(v.url)));
    const state = document[webKey];
    if (manifests.length===1 && !/(?:^|[/_.-])(?:audio|subtitle|ads?)(?:[/_.-]|$)/i.test(new URL(manifests[0].url).pathname)) {
      result.source=manifests[0].url;
      if (state) state.playlist=result.source;
    } else if (!manifests.length && state?.playlist && state.valid()) {
      // Resource Timing evicts old entries during long videos. Keep the
      // associated playlist only for this document and the same blob.
      result.source=state.playlist;
      result.videos.unshift({url:result.source,format:"m3u8",quality:"",title:"",language:""});
      result.links.unshift(result.source);
    } else if (state) delete state.playlist;
  }
  if (result.source && player) {
    const container = player.closest?.("[data-video-id],[data-video_id],[data-media-id]");
    const key = container?.getAttribute("data-video-id") || container?.getAttribute("data-video_id") ||
      container?.getAttribute("data-media-id");
    if (typeof key === "string" && /^[a-zA-Z0-9_-]{1,128}$/.test(key)) result.videoKey = key;
    // A single VOD on a detail permalink can rotate its CDN path every visit.
    // The native key also includes the document URL and its episode parameters.
    // Do not bind feeds, hash routers, live streams or multiple players by page.
    else if (!location.hash && /\/(?:videos?|watch|movies?|episodes?|play)\/[^/]+\/?$/i.test(location.pathname || "") &&
             media.filter(el => el.tagName === "VIDEO").length === 1 && player.tagName === "VIDEO" &&
             Number.isFinite(player.duration) && player.duration >= 30)
      result.videoKey = "vod:" + Math.round(player.duration);
  }
  // Keep the complete, signed links intact. Only group alternatives declared by the
  // same player. A resource timing entry alone cannot identify a rendition or audio track.
  const byLink = new Map(result.videos.map(v => [v.url, v]));
  for (const [index, links] of declared.entries()) {
    if (media[index].tagName === "AUDIO") continue;
    for (const link of links) {
      const item = byLink.get(link);
      if (!item || item.group) continue;
      item.group = index + 1;
      const resolution = new URL(link).pathname.match(/(?:^|[._/-])(\d{3,4}p)(?=[._/-]|$)/i);
      item.quality ||= qualities.get(link) || resolution?.[1] || "";
      item.title ||= (media[index].getAttribute("title") || "").slice(0, 120);
    }
  }
  if (result.source) byLink.get(result.source).group ||= declared.length + 1;
  const groups = new Map();
  for (const item of result.videos) {
    if (!item.group) continue;
    if (!groups.has(item.group)) groups.set(item.group, []);
    const group = groups.get(item.group);
    if (item.url === result.source) group.unshift(item);
    else group.push(item);
  }
  for (const group of groups.values()) {
    group[0].primary = true;
    const seen = new Set([group[0].quality.toLowerCase()]);
    for (const item of group.slice(1)) {
      const label = item.quality.toLowerCase();
      if (label && !seen.has(label)) item.alternative = true;
      seen.add(label);
    }
  }
  try { inline?.(player, result, ui, currentRate, setRate, needsBuffer, clock,
    {fast:fastLabel, play:playLabel, limit:limitLabel}); } catch (_) {}
  return result;
})

// iOS only. The loader is bundled, and all media requests stay in the page's
// network context. Never expose a local preview endpoint or native bridge.
(load => {
  const sessions = new Map();
  // Whether the bundled engine can play a source, learned before its picture is touched.
  const verdicts = new Map();
  // Protected streams stay with the system player.
  const unsupported = /SAMPLE-AES|com\.apple\.streamingkeydelivery/i;
  const covers = new WeakMap();
  // Videos held at 2x because only the system player can show them.
  const limited = new WeakSet();
  let Hls;
  function current(video) {
    const state = video && sessions.get(video);
    if (state && (state.warming ? native(video) !== state.source : video.src !== state.blob)) {
      // The page replaced its own source. Do not overwrite the replacement.
      stop(video, false);
      return;
    }
    return state;
  }

  /** Hold the last picture over the video until its next source shows one, so a change is not seen. */
  function cover(video) {
    if (covers.has(video) || video.readyState < 2 || !video.videoWidth || !video.clientWidth || !video.parentNode) return;
    const still = document.createElement("canvas"), css = getComputedStyle(video);
    const scale = Math.min(1, video.clientWidth * (window.devicePixelRatio || 1) / video.videoWidth);
    still.width = Math.round(video.videoWidth * scale);
    still.height = Math.round(video.videoHeight * scale);
    try { still.getContext("2d").drawImage(video, 0, 0, still.width, still.height); } catch (_) { return; }
    const fixed = css.position === "fixed";
    const place = fixed ? [css.left, css.top, css.width, css.height] :
      [video.offsetLeft, video.offsetTop, video.offsetWidth, video.offsetHeight].map(n => n + "px");
    still.setAttribute("aria-hidden", "true");
    still.style.cssText = `position:${fixed ? "fixed" : "absolute"}!important;left:${place[0]}!important;top:${place[1]}!important;` +
      `width:${place[2]}!important;height:${place[3]}!important;margin:0!important;max-width:none!important;max-height:none!important;` +
      `object-fit:${css.objectFit};object-position:${css.objectPosition};transform:${css.transform};transform-origin:${css.transformOrigin};` +
      `z-index:${css.zIndex};pointer-events:none!important;transition:opacity .12s linear`;
    video.after(still);
    // Without a source an automatic height falls back to 2:1 and moves the page.
    const ratio = ["aspect-ratio", video.style.getPropertyValue("aspect-ratio"), video.style.getPropertyPriority("aspect-ratio")];
    if (css.aspectRatio === "auto") video.style.setProperty("aspect-ratio", `${video.videoWidth} / ${video.videoHeight}`);
    else ratio.length = 0;
    const events = new AbortController(), signal = events.signal;
    let limit;
    const lift = () => {
      if (signal.aborted) return;
      events.abort();
      clearTimeout(limit);
      covers.delete(video);
      if (ratio.length) video.style.setProperty(...ratio);
      still.style.opacity = "0";
      setTimeout(() => still.remove(), 140);
    };
    const shown = () => {
      if (video.seeking) return;
      if (video.requestVideoFrameCallback && !video.paused) video.requestVideoFrameCallback(lift);
      else setTimeout(lift, 60);
    };
    for (const name of ["loadeddata", "seeked"]) video.addEventListener(name, shown, {signal});
    limit = setTimeout(lift, 5000);
    covers.set(video, lift);
  }

  function stop(video, restore = true) {
    const state = sessions.get(video);
    if (!state) return;
    sessions.delete(video);
    clearTimeout(state.timer);
    state.events.abort();
    // The system player never stopped while the engine was still getting ready.
    if (state.warming) { state.engine.destroy(); return; }
    const time = state.loading ? state.start : video.currentTime;
    const resume = state.loading ? state.resume : !video.paused;
    if (restore && video.isConnected) cover(video);
    else covers.get(video)?.();
    video.disableRemotePlayback = state.remote;
    state.engine.destroy();
    if (!restore || !video.isConnected) return;
    if (state.children.length) video.replaceChildren(...video.querySelectorAll(":scope > :not(source)"), ...state.children);
    if (state.attr == null) video.removeAttribute("src");
    else video.setAttribute("src", state.attr);
    video.load();
    video.currentTime = time;
    video.playbackRate = state.rate;
    if (resume) video.play().catch(() => {});
  }

  function native(video) {
    const source = video.currentSrc || video.src;
    return window.ManagedMediaSource && !video.mediaKeys && !video.webkitCurrentPlaybackTargetIsWireless &&
      /^https?:\/\/.+\.m3u8(?:[?#]|$)/i.test(source) ? source : "";
  }

  // Read the playlist and open one segment exactly as the engine would, so CORS cannot fail later.
  async function vet(source) {
    const abort = new AbortController(), timer = setTimeout(() => abort.abort(), 5000);
    const read = async url => {
      const reply = await fetch(url, {credentials:"same-origin", signal:abort.signal});
      if (!reply.ok) throw new Error("Unavailable");
      return {base:reply.url || url, text:await reply.text()};
    };
    try {
      let list = await read(source);
      if (unsupported.test(list.text)) return false;
      const audio = /#EXT-X-MEDIA:(?=[^\n]*TYPE=AUDIO)[^\n]*URI="([^"]+)"/.exec(list.text);
      if (audio) await read(new URL(audio[1], list.base).href);
      const variant = /#EXT-X-STREAM-INF[^\n]*\n\s*([^#\s][^\n]*)/.exec(list.text);
      if (variant) list = await read(new URL(variant[1].trim(), list.base).href);
      if (unsupported.test(list.text) || !list.text.includes("#EXT-X-ENDLIST")) return false;
      const part = /#EXTINF[^\n]*\n(?:#[^\n]*\n)*\s*([^#\s][^\n]*)/.exec(list.text);
      if (!part) return false;
      return (await fetch(new URL(part[1].trim(), list.base).href,
        {credentials:"same-origin", signal:abort.signal})).ok;
    } catch (_) {
      return false;
    } finally {
      clearTimeout(timer);
      abort.abort();
    }
  }

  /** The system player accepts higher rates for a stream but stalls. Use the fastest one it can keep. */
  function limit(video, rate) {
    limited.delete(video);
    if (rate <= 2 || !/^https?:\/\/.+\.m3u8(?:[?#]|$)/i.test(video.currentSrc || video.src)) return false;
    video.playbackRate = 2;
    limited.add(video);
    return true;
  }

  function played(video) {
    let total = 0;
    for (let i = 0; i < (video.played?.length || 0); i++) total += video.played.end(i) - video.played.start(i);
    return total;
  }

  // Move to the engine that can hold any speed as playback starts, never in the middle of it.
  function adopt(video, starting = false) {
    if (video?.tagName !== "VIDEO" || current(video)) return;
    const source = native(video);
    if (!source || (video.paused && !video.autoplay && !video.readyState)) return;
    let verdict = verdicts.get(source);
    if (!verdict) {
      if (verdicts.size >= 32) verdicts.delete(verdicts.keys().next().value);
      verdicts.set(source, verdict = {});
      vet(source).then(fit => {
        verdict.fit ??= fit;
        if (native(video) === source) adopt(video);
      });
      return;
    }
    if (!verdict.fit || video.paused || !Number.isFinite(video.duration) || (!starting && played(video) > 5)) return;
    for (const other of [...sessions.keys()]) {
      if (!other.isConnected) stop(other, false);
      else if (sessions.size > 2 && other.paused && !sessions.get(other).loading) stop(other);
    }
    begin(video, source, video.playbackRate);
  }

  /** The page's controls are leaving. Keep the engine for as long as the video itself stays. */
  function release(video) {
    if (!video.isConnected) stop(video, false);
  }

  function set(video, rate) {
    limited.delete(video);
    const existing = current(video);
    if (existing) {
      video.playbackRate = rate;
      existing.rate = rate;
      // The system player stays smooth up to 2x until the engine takes over.
      if (existing.warming && rate > 2) video.playbackRate = 2;
      return true;
    }
    const source = native(video);
    if (rate <= 2 || !source || verdicts.get(source)?.fit === false || !Number.isFinite(video.duration)) return false;
    return begin(video, source, rate);
  }

  function begin(video, source, rate) {
    Hls ??= load();
    if (!Hls.isSupported()) return false;
    const engine = new Hls({enableWorker:false, preferManagedMediaSource:true, startPosition:video.currentTime, startFragPrefetch:true,
      maxBufferLength:30, maxMaxBufferLength:60, backBufferLength:20, maxBufferSize:48*1024*1024,
      abrEwmaDefaultEstimate:5000000, testBandwidth:false});
    const state = {engine, source, rate, warming:true, loading:false, attr:video.getAttribute("src"), remote:video.disableRemotePlayback,
      children:[...video.querySelectorAll("source")], events:new AbortController()};
    sessions.set(video, state);
    function fail() {
      verdicts.set(source, {fit:false});
      if (sessions.get(video) !== state) return;
      if (state.warming) { stop(video); limit(video, state.rate); }
      else {
        stop(video, video.src === state.blob);
        limit(video, state.rate);
      }
    }
    // Continue in the quality already on screen.
    engine.on(Hls.Events.MANIFEST_PARSED, (_, data) => {
      const level = data?.levels?.findIndex(item => item.height && item.height === video.videoHeight);
      if (level >= 0) engine.startLevel = level;
    });
    engine.on(Hls.Events.ERROR, (_, error) => { if (error.fatal) fail(); });
    // Keep the running picture until the part it is showing has been downloaded.
    engine.on(Hls.Events.FRAG_LOADED, (_, data) => {
      const type = data?.frag?.type;
      if (state.warming && (!type || type === "main") && data?.frag?.sn !== "initSegment" && current(video) === state) take(video, state, fail);
    });
    state.timer = setTimeout(fail, 10000);
    if (rate > 2) video.playbackRate = 2;
    try {
      engine.loadSource(source);
      return true;
    } catch (_) {
      fail();
      return false;
    }
  }

  function take(video, state, fail) {
    clearTimeout(state.timer);
    if (state.rate <= 2) state.rate = video.playbackRate;
    state.start = video.currentTime;
    state.duration = video.duration;
    state.resume = !video.paused;
    state.warming = false;
    state.loading = true;
    state.timer = setTimeout(fail, 10000);
    video.addEventListener("loadeddata", () => {
      clearTimeout(state.timer);
      state.loading = false;
      // The system player moved on while the engine was getting ready.
      if (Math.abs(video.currentTime - state.start) > 0.05) video.currentTime = state.start;
      video.playbackRate = state.rate;
    }, {signal:state.events.signal, once:true});
    cover(video);
    try {
      video.disableRemotePlayback = true;
      state.engine.attachMedia(video);
      state.blob = video.src;
      // Offer AirPlay the original address. A receiver cannot open the engine's local source.
      if (!video.src && !state.remote && video.querySelector("source")) {
        const remote = document.createElement("source");
        remote.type = "application/x-mpegURL";
        remote.src = state.source;
        video.appendChild(remote);
        video.disableRemotePlayback = false;
      }
      video.playbackRate = state.rate;
      if (state.resume) video.play().catch(() => {});
    } catch (_) {
      fail();
    }
  }

  document[Symbol.for("kotolia.hls")] = {set, current, stop, release, limit, limited:video => limited.has(video)};
  // Media events do not bubble, but the document still sees them while they are captured.
  for (const name of ["loadstart", "loadedmetadata", "play"])
    document.addEventListener(name, event => { try { adopt(event.target, name === "play"); } catch (_) {} }, true);
  window.addEventListener("pagehide", event => {
    if (!event.persisted) for (const video of [...sessions.keys()]) stop(video, false);
  });
})

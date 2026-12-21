// iOS only. The loader is bundled, and all media requests stay in the page's
// network context. Never expose a local preview endpoint or native bridge.
(load => {
  const sessions = new WeakMap();
  let Hls;
  function current(video) {
    const state = video && sessions.get(video);
    if (state && video.src !== state.blob) {
      // The page replaced its own source. Do not overwrite the replacement.
      stop(video, false);
      return;
    }
    return state;
  }

  function stop(video, restore = true) {
    const state = sessions.get(video);
    if (!state) return;
    sessions.delete(video);
    clearTimeout(state.timer);
    state.events.abort();
    const time = state.loading ? state.start : video.currentTime;
    const resume = state.loading ? state.resume : !video.paused;
    video.disableRemotePlayback = state.remote;
    state.engine.destroy();
    if (!restore || !video.isConnected) return;
    if (state.attr == null) video.removeAttribute("src");
    else video.setAttribute("src", state.attr);
    video.load();
    video.currentTime = time;
    video.playbackRate = state.rate;
    if (resume) video.play().catch(() => {});
  }

  function set(video, rate) {
    const existing = current(video);
    if (existing) {
      video.playbackRate = rate;
      existing.rate = rate;
      return true;
    }
    const source = video.currentSrc || video.src;
    if (rate <= 2 || !window.ManagedMediaSource || video.mediaKeys || video.webkitCurrentPlaybackTargetIsWireless ||
        !/^https?:\/\/.+\.m3u8(?:[?#]|$)/i.test(source) || !Number.isFinite(video.duration)) return false;
    Hls ??= load();
    if (!Hls.isSupported()) return false;
    const start = video.currentTime;
    const engine = new Hls({enableWorker:false, preferManagedMediaSource:true, startPosition:start,
      maxBufferLength:15, maxMaxBufferLength:30, backBufferLength:10, maxBufferSize:24*1024*1024});
    const state = {engine, source, rate, start, duration:video.duration, attr:video.getAttribute("src"), remote:video.disableRemotePlayback,
      loading:true, resume:!video.paused, events:new AbortController()};
    sessions.set(video, state);
    function fail() {
      if (sessions.get(video) === state) stop(video, video.src === state.blob);
    }
    engine.on(Hls.Events.ERROR, (_, error) => { if (error.fatal) fail(); });
    state.timer = setTimeout(fail, 10000);
    video.addEventListener("loadeddata", () => {
      clearTimeout(state.timer);
      state.loading = false;
      video.playbackRate = state.rate;
    }, {signal:state.events.signal, once:true});
    try {
      video.disableRemotePlayback = true;
      engine.attachMedia(video);
      state.blob = video.src;
      engine.loadSource(source);
      video.playbackRate = rate;
      if (state.resume) video.play().catch(() => {});
      return true;
    } catch (_) {
      stop(video);
      return false;
    }
  }

  document[Symbol.for("kotolia.hls")] = {set, current, stop};
  window.addEventListener("pagehide", event => {
    if (!event.persisted) for (const video of document.querySelectorAll("video")) stop(video, false);
  });
})

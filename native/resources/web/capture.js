// Invoked only by native controls. Keep media in a bounded queue, never in scan results.
((key, kind, token) => {
  const state=document[Symbol.for("kotolia.webPlayer")];
  if (!state?.valid() || state.key!==key) return false;
  const video=state.video;
  const sessions=state.sessions ??= new Map();
  state.dispose=()=>{for (const session of sessions.values()) session.cancel();};
  const abort=new AbortController(), signal=abort.signal;
  const chunks=[];
  let buffered=0, done=false, error=false, converting=false, recorder, cleanup=()=>{};
  let stopped=false;
  const stop=()=>{
    if (stopped) return;
    stopped=true;
    if (recorder && recorder.state!=="inactive") recorder.stop();
    cleanup();
  };
  const cancel=()=>{
    abort.abort();
    stop();
    sessions.delete(token);
  };
  const fail=()=>{error=true;stop();};
  const put=blob=>{
    if (signal.aborted || error || !blob.size) return;
    if ((buffered+=blob.size)>12*1024*1024) return fail();
    for (let i=0;i<blob.size;i+=192*1024) chunks.push(blob.slice(i,i+192*1024));
  };
  let ready="",format="";
  const session={cancel,stop,read(){
    if (error || !state.valid()) return {error:true};
    if (ready) {
      const data=ready;
      ready="";
      return {data,format};
    }
    if (!converting && chunks.length) {
      const blob=chunks.shift(), reader=new FileReader();
      converting=true;
      reader.onload=()=>{
        ready=reader.result.split(",")[1];
        buffered-=blob.size;
        converting=false;
      };
      reader.onerror=fail;
      reader.readAsDataURL(blob);
    }
    return {done:done && !converting && !chunks.length,format};
  }};
  sessions.set(token,session);
  video.addEventListener("encrypted",fail,{signal});
  window.addEventListener("pagehide",cancel,{signal});
  const youtube=()=>{
    if (!/(^|\.)youtube\.com$/.test(location.hostname)) return;
    const response=video.closest("#movie_player")?.getPlayerResponse?.() || window.ytInitialPlayerResponse;
    const id=new URL(location.href).searchParams.get("v") || location.pathname.split("/")[2];
    if (id && response?.videoDetails?.videoId===id && !video.closest(".ad-showing")) return response;
  };
  const time=n=>new Date(Math.round(n*1000)).toISOString().slice(11,23);
  function transcript() {
    // The site's transcript panel may already have a complete, user-selected track.
    const rows=[];
    for (const row of document.querySelectorAll("ytd-transcript-segment-renderer,ytm-transcript-segment-renderer")) {
      const stamp=row.querySelector(".segment-timestamp")?.textContent.trim();
      const text=row.querySelector(".segment-text")?.textContent.trim();
      if (!text || !/^([0-9]+:)?[0-9]{1,2}:[0-9]{2}$/.test(stamp)) continue;
      const start=stamp.split(":").reduce((total,n)=>total*60+Number(n),0);
      if (!Number.isFinite(start) || start>=86400 || start<rows.at(-1)?.start) return;
      rows.push({start,text});
    }
    if (!rows.length) return;
    return new Blob([rows.map(({start,text},i)=>{
      const end=Math.min(start+8,rows[i+1]?.start ?? video.duration);
      return time(start)+" --> "+time(end)+"\n"+text;
    }).join("\n\n")]);
  }
  async function subtitles() {
    const tracks=Array.from(video.textTracks).filter(t=>["subtitles","captions"].includes(t.kind));
    const track=tracks.find(t=>t.mode==="showing") || tracks[0];
    if (track) {
      const mode=track.mode;
      try {
        if (mode==="disabled") track.mode="hidden";
        for (let i=0;i<30 && !track.cues?.length && !signal.aborted;i++) await new Promise(r=>setTimeout(r,100));
        if (track.cues?.length) {
          const cues=Array.from(track.cues,c=>time(c.startTime)+" --> "+time(c.endTime)+"\n"+c.text);
          return new Blob([cues.join("\n\n")]);
        }
      } finally { if (mode==="disabled" && track.mode==="hidden") track.mode=mode; }
    }
    const response=youtube();
    if (response && Number.isFinite(video.duration)) {
      const visible=transcript();
      if (visible) return visible;
    }
    const yt=response?.captions?.playerCaptionsTracklistRenderer?.captionTracks?.[0];
    const src=video.querySelector('track[kind="subtitles"],track[kind="captions"]')?.src;
    if (!src && !yt) throw Error();
    let u=new URL(src || yt.baseUrl,document.baseURI);
    if (!src) {
      if (!/(^|\.)youtube\.com$/.test(u.hostname) || u.protocol!=="https:") throw Error();
      // Prefer the active track already requested by the page when it belongs to this video.
      const id=response.videoDetails.videoId;
      const current=performance.getEntriesByType("resource").slice(-512).reverse().find(entry=>{
        if (!entry.name.includes("/api/timedtext?")) return false;
        const link=new URL(entry.name);
        return link.origin===location.origin && link.pathname==="/api/timedtext" && link.searchParams.get("v")===id;
      });
      if (current) u=new URL(current.name);
      u.searchParams.set("fmt","vtt");
    }
    const r=await fetch(u,{signal});
    if (!r.ok || !r.body) throw Error();
    const parts=[], reader=r.body.getReader();
    for (let size=0;;) {
      const {done,value}=await reader.read();
      if (done) break;
      if ((size+=value.length)>8*1024*1024) {await reader.cancel();throw Error();}
      parts.push(value);
    }
    return new Blob(parts);
  }
  function record(audio) {
    if (signal.aborted || !state.valid()) return fail();
    let stream;
    if (video.captureStream) {
      stream=video.captureStream();
      if (audio) stream.getVideoTracks().forEach(t=>{stream.removeTrack(t);t.stop();});
      cleanup=()=>stream.getTracks().forEach(t=>t.stop());
    } else {
      if (!state.src.startsWith("blob:") && new URL(state.src).origin!==location.origin) throw Error();
      const audioKey=Symbol.for("kotolia.audioSource");
      if (!video[audioKey]) {
        const context=new AudioContext();
        const source=context.createMediaElementSource(video);
        source.connect(context.destination);
        video[audioKey]={context,source};
      }
      const {context,source}=video[audioKey];
      context.resume().catch(fail);
      const sink=context.createMediaStreamDestination();
      source.connect(sink);
      stream=sink.stream;
      let timer;
      cleanup=()=>{clearInterval(timer);source.disconnect(sink);stream.getTracks().forEach(t=>t.stop());cleanup=()=>{};};
      if (!audio) {
        const canvas=document.createElement("canvas");
        const scale=Math.min(1,1280/Math.max(video.videoWidth,video.videoHeight));
        canvas.width=Math.floor(video.videoWidth*scale/2)*2;
        canvas.height=Math.floor(video.videoHeight*scale/2)*2;
        const ctx=canvas.getContext("2d");
        const paint=()=>ctx.drawImage(video,0,0,canvas.width,canvas.height);
        paint();
        stream.addTrack(canvas.captureStream(24).getVideoTracks()[0]);
        timer=setInterval(()=>{if(!video.paused)paint();},1000/24);
      }
    }
    if (!stream.getAudioTracks().length || (!audio && !stream.getVideoTracks().length)) throw Error();
    if (stream.getTracks().some(t=>t.readyState!=="live")) throw Error();
    const mp4="video/mp4;codecs=avc1.42E01E,mp4a.40.2", webm="video/webm;codecs=vp8,opus";
    // Android WebView can advertise MP4 encoding yet omit AAC from the result.
    const types=audio?["audio/webm;codecs=opus","audio/mp4"]:
      /Android/.test(navigator.userAgent)?[webm,mp4,"video/mp4"]:[mp4,"video/mp4",webm];
    const mimeType=types.find(t=>MediaRecorder.isTypeSupported(t));
    if (!mimeType) throw Error();
    format=mimeType.includes("webm")?"webm":"mp4";
    recorder=new MediaRecorder(stream,{mimeType});
    recorder.ondataavailable=e=>put(e.data);
    recorder.onstop=()=>{done=true;cleanup();};
    recorder.onerror=fail;
    recorder.start(600);
    video.addEventListener("ended",stop,{signal});
    video.addEventListener("pause",()=>{if(recorder.state==="recording")recorder.pause();},{signal});
    video.addEventListener("playing",()=>{if(recorder.state==="paused")recorder.resume();},{signal});
    if (video.paused) recorder.pause();
  }
  async function start() {
    if (kind==="text") {
      const text=await subtitles();
      if (!text.size) throw Error();
      put(text);
      done=true;
    } else if (kind==="download") {
      const formatURL=youtube()?.streamingData?.formats?.find(f=>f.url && f.mimeType?.startsWith("video/mp4") && f.audioQuality)?.url;
      const u=new URL(formatURL || state.src);
      if (formatURL && (!u.hostname.endsWith(".googlevideo.com") || u.protocol!=="https:")) throw Error();
      if (!formatURL && u.protocol==="blob:" && video.srcObject) throw Error();
      const r=await fetch(u,{signal});
      if (r.status!==200 || !r.body) throw Error();
      const type=r.headers.get("content-type")?.split(";")[0];
      if (!["video/mp4","video/webm"].includes(type)) throw Error();
      format=type.split("/")[1];
      const reader=r.body.getReader();
      const expected=Number(r.headers.get("content-length"));
      let received=0;
      while (!signal.aborted) {
        if (buffered>1024*1024) {await new Promise(r=>setTimeout(r,100));continue;}
        const part=await reader.read();
        if (part.done) break;
        received+=part.value.byteLength;
        put(new Blob([part.value]));
      }
      if (!received || (expected && received!==expected)) throw Error();
      done=true;
    } else record(kind==="audio");
  }
  start().catch(fail);
  return true;
})

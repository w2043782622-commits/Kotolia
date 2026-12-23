# Playback and background work

Start at `LibraryStore.select` for a new media selection and `LibraryStore.close` for teardown.
The Android and iOS clients use the same names for the components below.
Keep platform code in the corresponding playback, subtitles or downloads directory.

## Player and captions

1. `PlayerSurface` renders the picture, gestures and overlays. `PlayerControlEffects` scopes
   player observations and control timers to the surface. The iOS modifier also synchronizes
   the AVPlayer subtitle track and playback rate.
2. `PlaybackClock` keeps position samples outside observable UI state. The store checks the
   media identity, samples the clock and applies the subtitle offset once. `PlaybackSync`
   receives that timeline position. A seek outside the current window interrupts just that
   attempt. Priority updates carry the translation session and its revision.
3. `PlaybackCaptions` decides whether to start automatically. `OnlineCaptions` admits work
   through the foreground task coordinator. `CaptionJob` captures recognition identity,
   prior windows and translation choices. It assembles a request once the source has a plan.
   Android resolves language and style at launch. iOS resolves their defaults after audio
   preparation and checks cloud consent again before creating the cloud session.
4. `CaptionWorker` owns the reader and producer. `CaptionScheduler` delegates window choice
   and completion to [the shared scheduler](native/src/subtitles/schedule.cpp).
   `SubtitleSession` owns the displayed snapshot and invalidates stale reads.

## Saving a playing video

`VideoTransfers` checks for an existing transfer, a saved item and a resumable checkpoint
before promoting a preview. A paused download keeps its checkpoint identity.

| State in PlaybackDownload | Meaning |
| --- | --- |
| Phase | Queued work waits for admission. Transferring and finalizing consume a queue slot. A completed item can still serve the current player. |
| Purpose | A preview is disposable. Promotion moves the same object into the save queue and clears the preview slot. A regular save starts directly in the queue. |
| Transport | Seekable playback can switch to plain file transfer if byte ranges are unavailable. A live stream uses the live playlist path. |

`DownloadManager.discardPreview` cancels only the disposable worker. A promoted transfer
keeps its token, endpoint and original on-demand wait mode. The producer registers the
save before acknowledging promotion to the core. `DownloadRuntime` checks the pending
token and queue membership again after an asynchronous library reload before opening a player.

`DirectDownload` probes HTTP range support. `RangeDownload` schedules independent chunks
for HTTP and remote files. HLS uses its own playlist and segment transfer path.

## Native preview lifetime

[The registry](native/src/network/preview.cpp) owns one cache and one loopback server per
token. The registry lock serializes producer acknowledgements. A waiting producer releases
that lock and rechecks the session identity after waking. [PreviewCache](native/src/network/preview_cache.hpp)
protects shared data with its own lock. It serves player demand before subtitle requests
and prefetch. [PreviewServer](native/src/network/preview_server.hpp) owns the listener
and joins its workers before the cache is destroyed.

Use the client download queue and caption job tests for state transitions, and
`native/tests/preview.py` for concurrent readers, promotion, range serving and session isolation.

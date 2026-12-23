"""Exercise editing, per-cue retry and explicit original-only selection through the C API."""
import argparse
import json
from pathlib import Path
import subprocess
import tempfile
import sqlite3

CLI = Path(__file__).resolve().parents[1] / "build/host/core/kotolia_cli"


def exercise(root, models=None):
    if models:
        (root / "models").symlink_to(models.resolve(strict=True), target_is_directory=True)

    def call(op, error=None, **kwargs):
        data = subprocess.check_output([CLI, root], input=json.dumps(dict(op=op, **kwargs)).encode())
        result = json.loads(data)
        if error:
            assert result.get("errorCode") == error, result
        else:
            assert "error" not in result, (op, result)
        return result

    # Only opaque NAS media references can be stored as remote playback sources.
    source_id = "nas://8c62f941-683f-45f3-b6d3-e93974d35803/ZmlsbQ~.mp4"
    nas = call("add", url=source_id, title="Remote")
    assert call("add", url=source_id, title="Remote") == nas
    for unsafe in ["nas://example.org/video.mp4", source_id + "?password=example", source_id + "/extra"]:
        call("add", url=unsafe, title="Invalid", error="core_failure")
    media = call("add", url="https://example.invalid/action", title="Fixture")
    source = [
        dict(start=0, end=900, speaker="A", text="Wait.", translation="等一下。", overlap=1),
        dict(start=0, end=900, speaker="B", text="Hello!", translation="你好！", overlap=1),
        dict(start=2000, end=2900, text="大丈夫", lang="ja", translation="没事。"),
        dict(start=3000, end=3900, text="无需翻译。", lang="zh"),
    ]
    view = call("save", rows=source, **media)
    selected = dict(**media, run=view["run"], translation=view["translation"])
    assert view["required"] == view["translated"] == 3
    assert all(r["edited"] == 1 for r in view["rows"][:3])
    cue = view["rows"][1]["id"]
    call("clearCueTranslation", **selected, cue=cue + 500, error="invalid_cue")
    partial = call("clearCueTranslation", **selected, cue=cue)
    assert partial["translated"] == 2 and partial["required"] == 3
    assert partial["rows"][0]["translation"] == "等一下。"
    assert partial["rows"][1]["canUndo"] and not partial["rows"][1]["translation"]
    assert call("studio", **media)["playbackAction"] == "none"
    other = view["rows"][2]["id"]
    call("clearCueTranslation", **selected, cue=other)
    assert call("undoCueTranslation", **selected, cue=other)["translationPaused"]
    restored = call("undoCueTranslation", **selected, cue=cue)
    assert restored["rows"] == view["rows"] and not restored["translationPaused"]
    opts = dict(**selected, model="hy-mt3-1.8b-q4_k_m", target="zh-CN", foreignOnly=True)
    call("translate", **opts, mode="line", cue=cue+500, error="invalid_cue")
    if models:
        retried = call("translate", **opts, mode="line", cue=cue)
        assert retried["rows"][1]["translation"]
        assert retried["rows"][0] == view["rows"][0]
        if not retried["unchanged"]:
            assert call("undoCueTranslation", **selected, cue=cue)["rows"] == view["rows"]
        full = call("translate", **opts, mode="all", preserveEdits=False)
        assert all(not r["edited"] for r in full["rows"]) and full["translated"] == 3
        assert full["translation"] != view["translation"]
    # Preserving the three hand edits requires no inference or installed weights.
    first = call("translate", **opts, mode="all")
    fresh = call("translate", **opts, mode="all")
    assert first["translation"] != fresh["translation"] != view["translation"]
    assert fresh["rows"][1]["translation"] == "你好！"
    assert call("translate", **opts)["translation"] == fresh["translation"]
    cleared = call("clearTranslation", **{**selected, "translation": fresh["translation"]})
    assert cleared["versions"] and not cleared["translation"] and cleared["translationPaused"]
    assert all(not row["translation"] for row in cleared["rows"])
    assert call("studio", **media)["playbackAction"] == "none"
    assert "等一下" not in call("export", **media, mode="bilingual")["content"]
    again = call("studio", **selected)
    assert not again["translationPaused"] and again["rows"] == view["rows"]
    assert "等一下" in call("export", **selected, mode="bilingual")["content"]
    other = call("save", **media, rows=source)
    call("clearTranslation", **media, run=other["run"], translation=first["translation"], error="invalid_version")
    # Each CLI invocation starts a fresh process. Seed a completed window and
    # one interrupted window as if the decoder had exited before translation.
    page = dict(page="https://site.invalid/episode/1", videoKey="episode-1", playOnly=True, title="Test")
    link = "https://cdn.invalid/one.m3u8?token=old"
    stream = call("add", url=link, **page)
    request = dict(**stream, session="test", model="sensevoice-small-int8", llm=opts["model"],
                   vodKey="fixture", windowCount=3, windowEnds=[5000, 10000, 7081015], anchor=5000,
                   windowEnd=10000, format="ts", translationBackend="hexagon", preview=False)
    if models is None:
        call("listen", **request, error="model_required")
        current = call("studio", **stream)
        run, version = current["run"], current["translation"]
        with sqlite3.connect(root / "kotolia.sqlite") as db:
            db.execute("insert into native_vod_windows values(?,?)", (run, 5000))
            for index, start in enumerate([5500, 10500]):
                uid = db.execute("insert into transcript_utterances(run_id,seq_index,start_ms,end_ms,raw_text) "
                                 "values(?,?,?,?,?)", (run, index, start, start + 800, "Hello")).lastrowid
                db.execute("insert into native_vod_cues values(?,?)", (uid, start - 500))
                if index == 0:
                    db.execute("insert into translated_utterances(translation_run_id,utterance_id,translated_text) "
                               "values(?,?,?)", (version, uid, "你好"))
        timing = dict(**stream, run=run, windowEnds=request["windowEnds"])
        assert call("resumePlan", **timing, preview=False)["fingerprint"] == "fixture"
        assert call("resumePlan", **timing, preview=True)["fingerprint"] == "fixture"
        assert not call("resumePlan", **dict(timing, windowEnds=[5000, 10200, 7081015]))
        for hardware in ["cpu", "opencl", "vulkan", "metal", "hexagon"]:
            request["translationBackend"] = hardware
            assert call("listen", **request)["cached"]
            state = call("studio", **stream)
            assert state["recognizedMs"] == 5000 and state["plannedMs"] == 7081015
            assert state["recognizedWindows"] == [{"anchor": 5000, "end": 10000}]
            assert state["run"] == run and state["translation"] == version
            assert state["translated"] == 1 and state["rows"][0]["translation"] == "你好"
            assert len(state["versions"]) == 1 and len(state["rows"]) == 2
            assert state["watchSplit"] is False
        # Clients resume with the choice an unfinished run began with, whatever the setting says by then.
        with sqlite3.connect(root / "kotolia.sqlite") as db:
            config = db.execute("select engine_config_json from transcription_runs where id=?", (run,)).fetchone()[0]
            db.execute("update transcription_runs set engine_config_json=? where id=?",
                       (json.dumps(dict(json.loads(config), overlapOnly=True)), run))
        assert call("studio", **stream)["watchSplit"] is True
        with sqlite3.connect(root / "kotolia.sqlite") as db:
            db.execute("update transcription_runs set engine_config_json=? where id=?", (config, run))
        # Keep a paid reply in flight across a cached ASR window and offline conversion.
        batch = call("cloudPlan", **stream, run=run, model="fixture", revision="a" * 64,
                     selectionGeneration=state["selectionGeneration"])
        binding = {key: batch[key] for key in ("id", "run", "translation", "session")}
        assert call("listen", **dict(request, llm="", position=5500))["cached"]
        assert call("add", url=link.replace("old", "new"), **page) == stream
        (root / "media").mkdir(exist_ok=True)
        (root / "media/merged.mp4").write_bytes(b"fixture")
        assert call("add", url="https://cdn.invalid/rotated.m3u8", **page) == stream
        assert call("add", url=link, path="media/merged.mp4", title="Test", preview=True,
                    streamId=stream["id"]) == stream
        assert call("cloudWrite", **binding, cue=batch["items"][-1]["cue"], text="Fixture reply")["accepted"]
        assert call("cloudFinish", **binding)["accepted"]
        saved = call("studio", **stream)
        assert saved["run"] == run and saved["selectionGeneration"] == state["selectionGeneration"]
        assert [r["id"] for r in saved["rows"]] == [r["id"] for r in state["rows"]]
        assert saved["rows"][-1]["translation"] == "Fixture reply"
        assert call("add", url="https://cdn.invalid/other.m3u8?token=next", **page) == stream
        assert call("add", url="https://cdn.invalid/different.m3u8", **dict(page, videoKey="episode-2")) != stream
        plan = call("resumePlan", **stream, run=run, duration=7082474)
        assert plan["fromStream"] and plan["windows"][-1]["end"] == 7082474
        assert not call("resumePlan", **stream, run=run, duration=7086015)
        assert call("watch", **dict(request, fromStream=True, translationBackend="cpu"))["cached"]
        assert call("studio", **stream)["translation"] == version
        print("Cross-process hardware changes, interrupted windows and online-to-download resume passed")
    print("Per-cue undo, edit preservation, full retry, explicit clear and version isolation passed")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--models", type=Path)
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as directory:
        exercise(Path(directory), args.models)

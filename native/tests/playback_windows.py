"""Exercise VOD version choice, partial cache hits and transaction boundaries without models."""
import json
from pathlib import Path
import sqlite3
import subprocess
import tempfile

CLI = Path(__file__).resolve().parents[1] / "build/host/core/kotolia_cli"


def check(root):
    def call(op, error=None, **args):
        result = json.loads(subprocess.check_output(
            [CLI, root], input=json.dumps(dict(op=op, **args)).encode(), timeout=20))
        assert result.get("errorCode") == error, (op, result.get("errorCode"), error)
        return result

    media = call("add", title="Fixture", url="https://example.invalid/media.m3u8")
    request = dict(**media, session="fixture", model="sensevoice-small-int8",
                   llm="hy-mt3-1.8b-q4_k_m", vodKey="vod", windowCount=2,
                   windowEnds=[30000, 60000], anchor=0, windowEnd=30000, format="ts")

    def window(error=None, **changes):
        return call("listen", error=error, **dict(request, **changes))

    window(error="core_failure", windowCount=0)
    assert not call("studio", **media)["run"]
    # The version and plan must survive an error opening the translator.
    window(error="model_required")
    first = call("studio", **media)
    run, version = first["run"], first["translation"]
    assert run and version
    assert call("resumePlan", **media, run=run, windowEnds=request["windowEnds"])["fingerprint"] == "vod"

    with sqlite3.connect(root / "kotolia.sqlite") as db:
        def status(table, key):
            return db.execute(f"SELECT status FROM {table} WHERE id=?", (key,)).fetchone()[0]

        # Both windows have audio. The second still needs one translation.
        for index, anchor in enumerate((0, 30000)):
            db.execute("INSERT INTO native_vod_windows VALUES(?,?)", (run, anchor))
            cue = db.execute("INSERT INTO transcript_utterances(run_id,seq_index,start_ms,end_ms,raw_text) "
                             "VALUES(?,?,?,?,?)", (run, index, anchor, anchor + 1000, "Fixture")).lastrowid
            db.execute("INSERT INTO native_vod_cues VALUES(?,?)", (cue, anchor))
            if not index:
                db.execute("INSERT INTO translated_utterances(translation_run_id,utterance_id,translated_text) "
                           "VALUES(?,?,?)", (version, cue, "First"))
        db.commit()
        assert window() == {"cached": True, "completed": [{"anchor": 0}]}
        assert status("translation_runs", version) == "partial"
        window(error="model_required", anchor=30000, windowEnd=60000)
        assert call("studio", **media)["translation"] == version
        audio = window(llm="")
        assert audio["cached"] and sorted(w["anchor"] for w in audio["completed"]) == [0, 30000]
        assert status("transcription_runs", run) == "done"
        assert status("translation_runs", version) == "partial"
        db.execute("INSERT INTO translated_utterances(translation_run_id,utterance_id,translated_text) "
                   "VALUES(?,?,?)", (version, cue, "Second"))
        db.commit()
        hit = window(anchor=30000, windowEnd=60000)
        assert hit["cached"] and sorted(w["anchor"] for w in hit["completed"]) == [0, 30000]
        assert status("translation_runs", version) == "done"
        selected = call("studio", **media)
        assert selected["translation"] == version and len(selected["rows"]) == 2

        # A change in translation settings reuses audio, but not another version's completed set.
        window(error="model_required", style="alternate")
        changed = call("studio", **media)
        assert changed["run"] == run and changed["translation"] != version
        assert window()["cached"]
        assert call("studio", **media)["rows"] == selected["rows"]

        # Abort between source creation and selection. Neither the new run nor its plan may leak.
        db.execute("CREATE TRIGGER fail_translation BEFORE INSERT ON translation_runs "
                   "BEGIN SELECT RAISE(ABORT, 'Fixture rollback'); END")
        db.commit()
        window(error="database_failure", edition="rollback")
        assert db.execute("SELECT count(*) FROM transcription_runs").fetchone()[0] == 1
        assert db.execute("SELECT count(*) FROM native_vod_plans").fetchone()[0] == 1
        assert call("studio", **media)["translation"] == version
    print("Playback cache, partial translations, version reuse and rollback passed")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as folder:
        check(Path(folder))

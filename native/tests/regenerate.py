"""Regenerate a single cue of the local Station-EN-JA fixture without touching neighbors."""
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

CLI = Path(__file__).resolve().parents[1] / "build/host/core/kotolia_cli"


def check(root, models, sample):
    (root / "models").symlink_to(models.resolve(strict=True), target_is_directory=True)
    (root / "media").mkdir()
    shutil.copyfile(sample, root / "media/sample.mp4")

    def call(op, error=None, **args):
        cmd = [CLI, root] + ([root / "fragment.mp4"] if op == "listen" else [])
        result = json.loads(subprocess.check_output(
            cmd, input=json.dumps(dict(op=op, **args)).encode(), timeout=180))
        if error:
            assert result.get("errorCode") == error, result.get("error")
        else:
            assert "error" not in result, result.get("error")
        return result

    key = call("add", path="media/sample.mp4", title="Fixture")["id"]
    earlier = dict(start=1000, end=1300, text="Earlier", translation="前文")
    later = dict(start=22000, end=23000, text="Later", translation="后文")
    wrong = dict(start=15582, end=18376, text="Incorrect", translation="旧译文")
    original = call("save", id=key, offset=1000, rows=[earlier, wrong, later])

    def request(view, index=1):
        return dict(id=key, session="fixture", vodKey="fixture", model="sensevoice-small-int8",
                    language="auto", target="zh-CN", regenerate=dict(
                        run=view["run"], translation=view["translation"],
                        cue=view["rows"][index]["id"], selectionGeneration=view["selectionGeneration"]))

    def verify(view):
        assert view["offset"] == 1000
        assert view["run"] != original["run"]
        for n in [0, -1]:
            for field in ("start", "end", "text", "translation", "edited"):
                assert view["rows"][n][field] == original["rows"][n][field]
        # Single-speaker portions before or after the pair are separate cues.
        # The distinct intervals must cover exactly the selected line.
        pieces = view["rows"][1:-1]
        spans = list(dict.fromkeys((r["start"], r["end"]) for r in pieces))
        assert spans[0][0] == wrong["start"] and spans[-1][1] == wrong["end"]
        assert all(left[1] == right[0] for left, right in zip(spans, spans[1:]))
        for row in pieces:
            assert wrong["start"] <= row["start"] < row["end"] <= wrong["end"]
            assert row["text"] and row["text"] != wrong["text"] and not row["speaker"]

    call("watch", overlapOnly=False, **request(original))
    mixed = call("studio", id=key)
    verify(mixed)
    assert len(mixed["rows"]) == 3 and not mixed["rows"][1]["translation"]
    call("watch", error="invalid_version", overlapOnly=True, **request(original))
    result = call("watch", overlapOnly=True, llm="hy-mt3-1.8b-q4_k_m", **request(mixed))
    pair = call("studio", id=key)
    verify(pair)
    pieces = pair["rows"][1:-1]
    assert [r["id"] for r in result["regenerated"]] == [r["id"] for r in pieces]
    assert all(r["translation"] for r in pieces)
    indices = [i for i, row in enumerate(pair["rows"]) if row["overlap"]]
    assert len(indices) == 2 and indices[1] == indices[0] + 1
    voices = [pair["rows"][i] for i in indices]
    assert {r["lang"] for r in voices} == {"<|ja|>", "<|en|>"}
    assert len({(r["start"], r["end"]) for r in voices}) == 1
    for index in indices:
        source = call("studio", id=key, run=pair["run"], translation=pair["translation"])
        changed = call("watch", overlapOnly=True, **request(source, index))
        repeated = call("studio", id=key)
        verify(repeated)
        assert repeated["run"] != pair["run"] and len(repeated["rows"]) == len(pair["rows"])
        assert changed["regenerated"] == [{"id": repeated["rows"][index]["id"]}]
        for i, (before, after) in enumerate(zip(pair["rows"], repeated["rows"])):
            for field in ("start", "end", "lang", "overlap", "speaker"):
                assert before.get(field) == after.get(field), (i, field)
            if i == index:
                assert not after["translation"]
            else:
                for field in ("text", "translation", "edited"):
                    assert before[field] == after[field], (i, field)
    old = call("studio", id=key, run=original["run"], translation=original["translation"])
    assert old["rows"] == original["rows"]
    print("Single cue, offset, split, translated pair, sibling, old version and stale request passed", flush=True)

    # Both byte-range VOD and timestamped segments use the exact same source interval.
    fragment = root / "fragment.mp4"
    subprocess.run(["ffmpeg", "-loglevel", "error", "-i", sample, "-map", "0:a:0", "-c:a", "copy",
                    "-movflags", "+faststart", fragment], check=True)
    key = call("add", title="Streaming fixture", url="https://example.invalid/line.mp4")["id"]
    for shift in (0, 30000):
        window = [dict(r, start=r["start"] + shift, end=r["end"] + shift) for r in (earlier, wrong, later)]
        base = call("save", id=key, offset=1000, rows=window)
        result = call("listen", **request(base), overlapOnly=False, format="mp4", anchor=shift,
                      windowEnd=shift + 30000, rangeLength=0 if shift else fragment.stat().st_size)
        after = call("studio", id=key)
        assert after["run"] == result["run"] and len(after["rows"]) == 3
        assert after["rows"][1]["text"] == mixed["rows"][1]["text"]
        assert after["rows"][1]["start"] == wrong["start"] + shift
    print("Byte-range and nonzero-anchor VOD passed")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as folder:
        check(Path(folder), Path(sys.argv[1]), Path(sys.argv[2]))

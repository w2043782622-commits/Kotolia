"""Exercise the shipping JSON bridge with an isolated cache and no network."""
import json
from pathlib import Path
import re
import subprocess
import tempfile

CLI = Path(__file__).resolve().parents[1] / "build/host/core/kotolia_cli"
RETENTION_BYTES = 5 * 1024 * 1024
FILE_LIMIT = RETENTION_BYTES // 2


def exercise(root):
    with subprocess.Popen([CLI, root], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                          text=True, encoding="utf-8") as process:
        def call(op, **kwargs):
            process.stdin.write(json.dumps(dict(op=op, **kwargs)) + "\n")
            process.stdin.flush()
            return json.loads(process.stdout.readline())

        def report():
            return call("diagnosticExport")["text"]

        assert call("diagnosticStart", platform="host", os=1, build=2) == {}
        secret = "private-canary"
        url = f"https://example.invalid/{secret}?token={secret}"
        item = call("add", url=url, title=secret)
        assert call("diagnosticEvent", event="player.failed", code=42) == {}
        assert call("diagnosticEvent", event=secret)["errorCode"] == "invalid_event"
        assert call(secret)["errorCode"] == "unknown_action"
        assert call("studio")["errorCode"] == "media_missing"
        assert call(secret, **item)["errorCode"] == "unknown_action"
        call("status")
        error = call("import", content=secret, **item)
        assert error == {"error": "No valid SRT subtitles found", "errorCode": "invalid_srt"}
        invalid = call("install", id="sensevoice-small-int8")
        assert invalid["errorCode"] == "model_verification_failed", invalid
        call("translate", model=secret, translationBackend=secret, translationPrompt=secret, **item)
        call("save", rows=[dict(text=secret, start=0, end=20)], **item)
        text = report()
        assert all(value not in text for value in
                   (secret, url, str(root), item["id"], "core.status", "token="))
        assert text.isascii() and "player.failed code=42" in text
        assert "reason=invalid_srt" in text and "reason=model_verification_failed" in text
        assert re.search(r"core\.save success request=\d+ duration_ms=\d+ rows=1", text)
        assert all(re.match(r"^\d{4}-\d\d-\d\dT[\d:.]+Z (INFO|WARN|ERROR) ", line)
                   for line in text.splitlines())

        # Fill the current generation twice. The third one must replace the oldest.
        path = root / "kotolia-diagnostics.log"
        for code in (101, 102):
            with path.open("ab") as file:
                file.write(b" " * (FILE_LIMIT - file.tell()))
            if code == 102:
                full = report()
                assert len(full.encode()) == RETENTION_BYTES
                assert full.index("code=42") < full.index("code=101")
            call("diagnosticEvent", event="player.failed", code=code)
        rotated = report()
        assert FILE_LIMIT < len(rotated.encode()) <= RETENTION_BYTES
        assert path.with_suffix(".log.1").stat().st_size == FILE_LIMIT
        assert "code=42" not in rotated and rotated.index("code=101") < rotated.index("code=102")
        process.stdin.close()
        assert process.wait(timeout=5) == 0


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as sandbox:
        exercise(Path(sandbox))
    print("English diagnostics, stable errors, privacy filtering and two-generation rotation passed")

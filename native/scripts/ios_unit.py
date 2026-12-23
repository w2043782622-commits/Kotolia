"""Run the isolated unit test host on one simulator and remove it on exit."""
import json
import os
import re
import subprocess
import sys

HOST = "com.siulyn.kotolia.unittests"


def destination(devices):
    override = os.environ.get("SIMULATOR_UDID")
    options = []
    for runtime, rows in devices.items():
        if ".iOS-" not in runtime:
            continue
        version = tuple(int(n) for n in re.findall(r"\d+", runtime.split(".iOS-")[-1]))
        for row in rows:
            if override:
                if row["udid"] == override:
                    return override
            elif row["name"] == "iPhone 17":
                options.append((row["state"] == "Booted", version, row["udid"]))
    if not options:
        raise SystemExit("Select an available iOS simulator via SIMULATOR_UDID")
    return max(options)[-1]


def main():
    inventory = subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "-j"])
    device = destination(json.loads(inventory)["devices"])
    try:
        return subprocess.call([
            "xcodebuild", "test", "-project", "ios/Kotolia.xcodeproj", "-scheme", "KotoliaUnitTests",
            "-configuration", "Debug", "-destination", f"platform=iOS Simulator,id={device}",
            "-derivedDataPath", "native/build/ios-unit", "-parallel-testing-enabled", "NO",
            "-only-testing:KotoliaTests", "KOTOLIA_APP_IDENTIFIER=" + HOST,
        ])
    finally:
        # The test host is disposable. Never uninstall the developer's app.
        if subprocess.call(["xcrun", "simctl", "uninstall", device, HOST]):
            print("Could not remove the isolated iOS unit test host.", file=sys.stderr)


if __name__ == "__main__":
    sys.exit(main())

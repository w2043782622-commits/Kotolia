"""Check the shipped UI resources without an SDK or a running device."""
import json
import re
import xml.etree.ElementTree as ET
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
RES = ROOT / "android/app/src/main/res"
IOS = ROOT / "ios/Kotolia"
LANGUAGES = {"en", "zh-Hans", "ja"}


def placeholders(text):
    assert text.strip(), "Empty translation"
    return Counter(re.findall(r'%(?:\d+\$)?[+\d.]*[@dsf%]', text))


def android_resources(suffix):
    keys = {}
    for table in ("strings", "core"):
        path = RES / ("values" + suffix) / (table + ".xml")
        for entry in ET.parse(path).getroot():
            name = entry.attrib["name"]
            assert name not in keys, (path, name)
            if entry.tag == "plurals":
                others = entry.find("item[@quantity='other']")
                assert others is not None, (path, name)
                tokens = placeholders(others.text)
                assert all(placeholders(x.text) == tokens for x in entry), (path, name)
            else:
                tokens = placeholders(entry.text)
            keys[name] = (entry.tag, tokens)
    return keys


def check_android():
    locale_config = ET.parse(RES / "xml/locales_config.xml")
    attribute = "{http://schemas.android.com/apk/res/android}name"
    assert {node.attrib[attribute] for node in locale_config.getroot()} == LANGUAGES
    base = android_resources("")
    for suffix in ("-zh", "-ja"):
        actual = android_resources(suffix)
        assert base.keys() == actual.keys(), (suffix, base.keys() ^ actual.keys())
        for name, signature in base.items():
            assert actual[name] == signature, (suffix, name)
    print(f"Android: {len(base)} localized resources")


def check_ios():
    count = 0
    for name in ("Localizable", "CoreMessages", "InfoPlist"):
        entries = json.loads((IOS / (name + ".xcstrings")).read_text())["strings"]
        for key, entry in entries.items():
            locales = entry["localizations"]
            assert locales.keys() >= LANGUAGES, (key, LANGUAGES - locales.keys())
            expected = placeholders(locales["en"]["stringUnit"]["value"])
            for lang in LANGUAGES:
                unit = locales[lang]["stringUnit"]
                assert unit["state"] == "translated", (key, lang)
                assert placeholders(unit["value"]) == expected, (key, lang)
        if name == "Localizable":
            for lang, suffix in (("en", ""), ("zh-Hans", "-zh"), ("ja", "-ja")):
                strings = ET.parse(RES / ("values" + suffix) / "strings.xml")
                for key in ("caption_preview", "caption_preview_source"):
                    sample = strings.find(f"string[@name='{key}']").text
                    assert entries[key]["localizations"][lang]["stringUnit"]["value"] == sample, (key, lang)
            for path in IOS.rglob("*.swift"):
                source = path.read_text()
                for key in re.findall(r'(?:String\(localized: |AppLanguage\.text\()"([^"]+)"', source):
                    assert key in entries, (path, key)
        count += len(entries)
    print(f"iOS: {count} localized resources")


if __name__ == "__main__":
    check_android()
    check_ios()

"""Renames the user-visible "Tether" to "Duo" (Persian: دوو) in the Android and iPhone apps.

Only words people read change: Android string values, iOS .strings files and the string literals of the iPhone
app's own Swift code (ios/Tether, not the TetherCore protocol library). Code identifiers, the wire protocol, URL
schemes and intent actions keep their names, so Duo still talks the same documented protocol.

    python -X utf8 branding/rebrand.py [--dry]
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
DRY = "--dry" in sys.argv

WORD = re.compile(r"\bTether\b")          # capital T only: "tethering" (the networking word) stays
TR_SUFFIX = {                             # Turkish case endings follow the new name's vowels
    "Tether'ı": "Duo'yu", "Tether'i": "Duo'yu", "Tether'a": "Duo'ya", "Tether'e": "Duo'ya",
    "Tether'da": "Duo'da", "Tether'de": "Duo'da", "Tether'ın": "Duo'nun", "Tether'in": "Duo'nun",
    "Tether'dan": "Duo'dan", "Tether'den": "Duo'dan", "Tether'la": "Duo'yla", "Tether'le": "Duo'yla",
}
FA = re.compile(r"تتر")

changes = []


def edit(path: pathlib.Path, fn):
    old = path.read_text(encoding="utf-8")
    new = fn(old)
    if new != old:
        n = sum(1 for a, b in zip(old.splitlines(), new.splitlines()) if a != b)
        changes.append((path.relative_to(ROOT), n))
        if not DRY:
            path.write_text(new, encoding="utf-8")


def text_rules(s: str) -> str:
    for k, v in TR_SUFFIX.items():
        s = s.replace(k, v)
    s = WORD.sub("Duo", s)
    return FA.sub("دوو", s)


# Android: string values only (<string name="...">value</string>); names are lowercase ids and never match.
for f in ROOT.glob("android/*/src/main/res/values*/strings.xml"):
    edit(f, lambda s: re.sub(r"(>)([^<]*)(<)", lambda m: m.group(1) + text_rules(m.group(2)) + m.group(3), s))

# iOS .strings: keys and values both, the keys are the English source strings the Swift code looks up.
for f in ROOT.glob("ios/Tether/Resources/*.lproj/*.strings"):
    edit(f, text_rules)

# iOS Info.plist: the permission texts (<string> values; keys and $(VARIABLES) stay).
edit(ROOT / "ios/Tether/Resources/Info.plist",
     lambda s: re.sub(r"(<string>)([^<]*)(</string>)", lambda m: m.group(1) + text_rules(m.group(2)) + m.group(3), s))

# iOS app Swift: inside string literals only.
LIT = re.compile(r'"(?:[^"\\\n]|\\.)*"')
for f in (ROOT / "ios/Tether").rglob("*.swift"):
    edit(f, lambda s: LIT.sub(lambda m: text_rules(m.group(0)), s))

for p, n in sorted(changes):
    print(f"{n:4d}  {p}")
print(("would change" if DRY else "changed"), len(changes), "files")

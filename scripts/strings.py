#!/usr/bin/env python3
"""The app's sentences.

  strings.py            collect every L("...") from the app into Resources/en.lproj/Localizable.strings
  strings.py --check    compare every language with the English one: missing or unknown sentences, wrong placeholders

Run the first after changing a sentence, then add the new sentences to the other languages."""
import pathlib, re, sys
root = pathlib.Path(__file__).resolve().parent.parent
LINE = re.compile(r'^"((?:[^"\\]|\\.)*)" = "((?:[^"\\]|\\.)*)";$')

def collect():
    out, seen = ["/* The key is the English sentence. Translate only the right side; keep %@, %lld, %1$@ and %% as they are. */"], set()
    for f in sorted((root / "Sources/BannerlordApp").glob("*.swift")):
        keys = [k for k in re.findall(r'\bL\("((?:[^"\\]|\\.)*)"', f.read_text()) if not (k in seen or seen.add(k))]
        if keys: out += ["", f"/* {f.stem} */"] + [f'"{k}" = "{k}";' for k in keys]
    target = root / "Resources/en.lproj/Localizable.strings"
    target.parent.mkdir(parents=True, exist_ok=True); target.write_text("\n".join(out) + "\n"); print(f"{len(seen)} sentences")

def read(path):
    table = {}
    for n, line in enumerate(path.read_text().splitlines(), 1):
        if not line or line.startswith("/*"): continue
        m = LINE.match(line)
        if not m: print(f"{path.parent.name}:{n}: not a valid line: {line[:80]}"); table[f"line {n}"] = ""; continue
        if m[1] in table: print(f"{path.parent.name}:{n}: twice: {m[1]}")
        table[m[1]] = m[2]
    return table

def placeholders(text):  # %2$@ keeps its number, plain ones count by order
    return sorted(m if "$" in m else f"{i}{m}" for i, m in enumerate(re.findall(r"%(?:\d+\$)?(?:@|lld|%)", text)) if not m.endswith("%"))

def check():
    english, bad = read(root / "Resources/en.lproj/Localizable.strings"), 0
    for path in sorted((root / "Resources").glob("*.lproj/Localizable.strings")):
        table, lang = read(path), path.parent.stem
        problems = [f"missing: {k}" for k in english if k not in table] + [f"unknown: {k}" for k in table if k not in english]
        problems += [f"placeholders: {k}  ->  {v}" for k, v in table.items() if k in english and
                     ([p.lstrip("0123456789") if "$" not in p else p for p in placeholders(k)] != [p.lstrip("0123456789") if "$" not in p else p for p in placeholders(v)] or len(re.findall("%%", k)) != len(re.findall("%%", v)))]
        problems += [f"empty: {k}" for k, v in table.items() if not v.strip()]
        print(f"{lang}: {len(table)} sentences, {len(problems)} problems"); bad += len(problems)
        for p in problems: print("  " + p)
    return 1 if bad else 0

if __name__ == "__main__": sys.exit(check() if "--check" in sys.argv else collect())

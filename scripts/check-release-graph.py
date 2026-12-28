"""Reject drift in the Developer tool's resolved UIM dependencies."""
import json
import sys

EXPECTED = {
    "uim-foundation": ("0.3.0", "core collections reflection types errors oop json xml yaml ini i18n emf numerics strings testing plist"),
    "uim-framework": ("26.12.4", "core oop errors emf jsons service xml ui5 web yaml i18n"),
}


def check_graph(graph):
    for family, (version, subpackages) in EXPECTED.items():
        required = {family} | {family + ":" + name for name in subpackages.split()}
        matches = [p for p in graph["packages"] if p["name"].split(":")[0] == family]
        names = {p["name"] for p in matches}
        if names != required or len(names) != len(matches):
            raise ValueError(f"{family}: missing, unexpected or duplicate packages")
        if any(p.get("version") != version for p in matches):
            raise ValueError(f"{family}: expected exact stable version {version}")


if __name__ == "__main__":
    check_graph(json.load(sys.stdin))
    print("Verified Foundation 0.3.0 and Framework 26.12.4")

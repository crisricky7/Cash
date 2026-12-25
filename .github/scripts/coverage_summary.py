#!/usr/bin/env python3
"""Prints a Markdown table with the lines that the tests ran, from a Cobertura (.xml) or an lcov (.info) file."""
import collections
import re
import sys
import xml.etree.ElementTree as ET

title, path = sys.argv[1:]
lines = collections.defaultdict(dict)  # file -> line -> whether a test ran it
if path.endswith(".xml"):
    for cls in ET.parse(path).iter("class"):
        for line in cls.iter("line"):
            number = line.get("number")
            seen = lines[cls.get("filename")]
            seen[number] = seen.get(number, False) or line.get("hits") != "0"
else:
    for entry in open(path, encoding="utf-8"):
        if entry.startswith("SF:"):
            current = lines[entry[3:].strip()]
        elif match := re.match(r"DA:(\d+),(\d+)", entry):
            current[match[1]] = match[2] != "0"
if not lines:
    sys.exit(f"{path} has no coverage data")


def row(name, files):
    ran = sum(sum(lines[f].values()) for f in files)
    total = sum(len(lines[f]) for f in files)
    return f"| {name} | {ran / max(total, 1):.0%} | {ran} of {total} |"


print(f"## {title}\n\n| Part | Coverage | Lines |\n|---|---|---|")
print(row("**Total**", lines))
if path.endswith(".xml"):
    projects = collections.defaultdict(list)
    for file in lines:
        projects[file.split("/")[0]].append(file)
    for project in sorted(projects):
        print(row(project, projects[project]))
else:
    for file in sorted(lines):
        print(row(file, [file]))

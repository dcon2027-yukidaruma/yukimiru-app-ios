#!/usr/bin/env python3
"""Summarize and enforce line coverage for one CI suite."""

import argparse
import json
import os
from pathlib import Path
import re
import sys


ROOT = Path(__file__).resolve().parent.parent
THRESHOLD = 80
SCOPES = {
    "unit": (
        "Sources/YukimiruCore/Calibration.swift",
        "Sources/YukimiruCore/DemoData.swift",
        "Sources/YukimiruCore/SensorMetrics.swift",
        "Sources/YukimiruCore/WeatherOutlook.swift",
    ),
    "integration": (
        "Sources/YukimiruCore/API.swift",
        "Sources/YukimiruCore/History.swift",
        "Sources/YukimiruCore/Models.swift",
    ),
    "e2e": (
        "Sources/YukimiruApp/AppDelegate.swift",
        "Sources/YukimiruApp/SourcePickerView.swift",
        "Sources/YukimiruApp/TutorialViewController.swift",
    ),
}
PRODUCTION_ROOTS = ("Sources/YukimiruApp/", "Sources/YukimiruCore/")
TEST_FIXTURE_SOURCE = "Sources/YukimiruApp/UITestEnvironment.swift"


def read_json(path):
    with path.open(encoding="utf-8") as handle:
        return json.load(handle)


def coverage_rows(suite, report):
    if suite == "e2e":
        for target in report["targets"]:
            if target["name"] not in ("Yukimiru", "Yukimiru.app", "Yukimiru.debug.dylib"):
                continue
            for entry in target["files"]:
                yield entry["path"], entry["coveredLines"], entry["executableLines"]
    else:
        for bundle in report["data"]:
            for entry in bundle["files"]:
                lines = entry["summary"]["lines"]
                yield entry["filename"], lines["covered"], lines["count"]


def collect_coverage(suite, report):
    files = {}
    for raw_path, covered, total in coverage_rows(suite, report):
        path = (ROOT / raw_path).resolve()
        if not path.is_relative_to(ROOT):
            continue
        relative_path = path.relative_to(ROOT).as_posix()
        if relative_path == TEST_FIXTURE_SOURCE or not relative_path.startswith(PRODUCTION_ROOTS):
            continue
        if (
            type(covered) is not int
            or type(total) is not int
            or not 0 <= covered <= total
        ):
            raise ValueError(f"Invalid coverage counts for {relative_path}")

        counts = (covered, total)
        if relative_path in files and files[relative_path] != counts:
            raise ValueError(f"Conflicting coverage counts for {relative_path}")
        files[relative_path] = counts
    return files


def require_tests(suite, run_directory):
    if suite == "e2e":
        ran_tests = read_json(run_directory / "test-results.json")["passedTests"] > 0
    else:
        test_log = (run_directory / "tests.log").read_text(encoding="utf-8")
        ran_tests = re.search(
            r"Executed [1-9][0-9]* tests?,|Test run with [1-9][0-9]* tests?\b",
            test_log,
        )
    if not ran_tests:
        raise ValueError(f"No executed tests found for {suite}")


def line_counts(files, paths):
    covered = sum(files[path][0] for path in paths)
    executable = sum(files[path][1] for path in paths)
    return covered, executable


def report_summary(suite, run_directory):
    require_tests(suite, run_directory)
    files = collect_coverage(suite, read_json(run_directory / "coverage.json"))
    scope = SCOPES[suite]
    missing = [path for path in scope if path not in files or files[path][1] == 0]
    if missing:
        raise ValueError(f"Coverage data is missing executable lines for {', '.join(missing)}")

    covered, total = line_counts(files, scope)
    passed = covered * 100 >= THRESHOLD * total
    status = "PASS" if passed else "FAIL"
    summary = [
        f"## {suite.upper()} line coverage",
        "",
        f"**{status}** {covered}/{total} lines ({covered / total:.2%}). Minimum {THRESHOLD}%.",
        "",
        "| Production source | Covered | Executable | Coverage |",
        "|---|---:|---:|---:|",
    ]
    for path in scope:
        hits, lines = files[path]
        summary.append(f"| `{path}` | {hits} | {lines} | {hits / lines:.2%} |")

    if suite == "e2e":
        hits, lines = line_counts(files, files)
        summary += [
            "",
            f"All instrumented production sources {hits}/{lines} lines ({hits / lines:.2%}).",
        ]

    markdown = "\n".join(summary) + "\n"
    print(markdown, end="")
    (run_directory / "coverage.md").write_text(markdown, encoding="utf-8")
    summary_path = os.getenv("GITHUB_STEP_SUMMARY")
    if summary_path:
        with open(summary_path, "a", encoding="utf-8") as handle:
            handle.write(markdown)
    return passed


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("suite", choices=SCOPES)
    parser.add_argument("run_directory", type=Path)
    args = parser.parse_args()
    try:
        return 0 if report_summary(args.suite, args.run_directory) else 1
    except (OSError, KeyError, TypeError, ValueError) as error:
        print(f"Coverage check failed: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())

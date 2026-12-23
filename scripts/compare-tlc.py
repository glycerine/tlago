#!/usr/bin/env python3
"""Compare existing TLC regression models with the repository's pinned Java jar."""

import argparse
import difflib
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import zipfile


ROOT = Path(__file__).resolve().parents[1]
JAR = ROOT / "test_vectors/java-sany/tla2tools.jar"
MODELS = ROOT / "tlc/test_vectors/models"
REVISION = "8f4bc8b73ad1202774a6bf70143436f8ba50aab0"
COMMON = ["-workers", "1", "-seed", "1", "-fp", "0", "-checkpoint", "0"]
COVERAGE = {
    "LegacySuiteTest4": "test4",
    "LegacySuiteTest46": "test46",
    "LegacySuiteTest216": "test216",
    "PossibleCountsTest": "PossibleCountsTest",
}


def run(command, directory, args, expected):
    proc = subprocess.run(
        [*command, *COMMON, "-deadlock", *args], cwd=directory, timeout=9,
        env=dict(os.environ, CLASSPATH=str(JAR.with_name("CommunityModules.jar"))),
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
    )
    if proc.returncode != expected:
        raise RuntimeError(f"{command[0]} exited {proc.returncode}, expected {expected}\n{proc.stdout[-1200:]}")
    return proc.stdout


def coverage(command, directory, module):
    output = run(command, directory, ["-coverage", "1", "-noTE", module + ".tla"], 0)
    stats = re.findall(r"^(\d+) states generated, (\d+) distinct states found, (\d+) states left on queue\.", output, re.M)
    sections = re.findall(r"^The coverage statistics at [^\n]*\n(.*?)^End of statistics\.", output, re.M | re.S)
    if not stats or not sections or not sections[-1].strip() or "No error has been found" not in output:
        raise RuntimeError("incomplete model check\n" + output[-1200:])
    # Preserve the coverage rows and counts, ignoring generated millisecond IDs.
    rows = re.sub(r"(_Possible\w*?)_\d{13}\b", r"\1_ID", sections[-1])
    return ["generated, distinct, queued = " + ", ".join(stats[-1]), *rows.splitlines()]


def traces(command, directory):
    # Github858Test requests both dumps alongside automatic trace exploration.
    (directory / "states").mkdir()
    prefix = "states/Github858Test"
    args = ["-generateSpecTE", "-dumpTrace", "json", prefix + ".json",
            "-config", "Github858.cfg", "-simulate", "-dumptrace", "tlcaction",
            prefix + ".tla", "EWD998.tla"]
    output = run(command, directory, args, 12)
    if "Invariant Lvl is violated" not in output or "Evaluating postcondition" in output:
        raise RuntimeError("unexpected simulation output\n" + output[-1200:])
    result = {}
    for ext in (".json", ".tla"):
        data = (directory / (prefix + ext)).read_bytes()
        if not data:
            raise RuntimeError("empty " + ext + " trace")
        result[ext] = data
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    modes = parser.add_mutually_exclusive_group()
    modes.add_argument("--verdicts", action="store_true", help="compare single-worker BFS verdicts")
    modes.add_argument("--multi-worker", action="store_true", help="compare multi-worker BFS verdicts")
    parser.add_argument("--repeat", type=int, help="rounds per multi-worker case (default 3)")
    parser.add_argument("--case", action="append", default=[], help="limit verdicts to a manifest case (repeatable)")
    parser.add_argument("--report", type=Path, help="write per-case JSON lines for either verdict corpus")
    args = parser.parse_args()
    if (args.case or args.report) and not (args.verdicts or args.multi_worker):
        parser.error("--case and --report require --verdicts or --multi-worker")
    if args.repeat is not None and (not args.multi_worker or args.repeat < 1):
        parser.error("--repeat requires --multi-worker and a positive integer")
    with zipfile.ZipFile(JAR) as jar:
        manifest = jar.read("META-INF/MANIFEST.MF").decode().splitlines()
        if f"X-Git-Revision: {REVISION}" not in manifest:
            sys.exit(f"Expected Java TLC revision {REVISION}")
    failed = False
    with tempfile.TemporaryDirectory() as temp:
        binary = Path(temp) / "tlago"
        subprocess.run(["go", "build", "-p", "8", "-o", binary, "./cmd/tlago"], cwd=ROOT, check=True)
        commands = {"Java": ["java", "-cp", JAR, "tlc2.TLC"], "Go": [binary]}
        if args.multi_worker:
            from tlc_multiworker import check_multiworker
            return check_multiworker(commands, MODELS, JAR.with_name("CommunityModules.jar"),
                                     args.case, args.report or ROOT / ".cache/tlc-multiworker.jsonl",
                                     args.repeat or 3)
        if args.verdicts:
            from tlc_verdicts import check_verdicts
            return check_verdicts(commands, COMMON, MODELS, JAR.with_name("CommunityModules.jar"),
                                  args.case, args.report or ROOT / ".cache/tlc-verdicts.jsonl")
        for fixture in [*COVERAGE, "EWD998"]:
            try:
                results = {}
                for label, command in commands.items():
                    directory = Path(temp) / fixture / label
                    shutil.copytree(MODELS / fixture, directory)
                    if fixture in COVERAGE:
                        results[label] = coverage(command, directory, COVERAGE[fixture])
                    else:
                        results[label] = traces(command, directory)
                java, go = results["Java"], results["Go"]
                if java == go:
                    print(f"MATCH  {fixture}")
                    continue
                failed = True
                print(f"DIFF   {fixture}")
                if fixture in COVERAGE:
                    print(f"Java {java[0]} | Go {go[0]}")
                    print("\n".join(difflib.unified_diff(java, go, "Java", "Go", n=0, lineterm="")))
                else:
                    print("Differing trace files", [ext for ext in java if java[ext] != go[ext]])
            except (OSError, RuntimeError, subprocess.TimeoutExpired) as exc:
                failed = True
                print(f"ERROR  {fixture} {exc}", file=sys.stderr)
    return int(failed)


if __name__ == "__main__":
    sys.exit(main())

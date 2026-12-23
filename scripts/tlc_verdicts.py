"""Differential checks for existing, short TLC models."""

from collections import Counter
from concurrent.futures import ThreadPoolExecutor
import csv
import json
import os
from pathlib import Path
import re
import shlex
import shutil
import subprocess
import tempfile


# TLC exit status alone conflates initial, action and temporal properties.
# It can also hide a failed postcondition after a counterexample.
EVENTS = {
    2193: "success", 2104: "assumption", 2107: "initial invariant",
    2108: "initial property", 2110: "invariant", 2112: "action property",
    2114: "deadlock", 2116: "temporal property", 2132: "assertion",
    2404: "postcondition", 2780: "unwitnessed predicate",
}
EVALUATION_ERRORS = {2105, 2113, 2405}
SEPARATE = {"zero states", "early stop", "non-verdict"}
MESSAGE = re.compile(r"^@!@!@STARTMSG (\d+):(\d+) @!@!@\n(.*?)^@!@!@ENDMSG \1 @!@!@$", re.M | re.S)
STATS = re.compile(r"^([\d,]+) states generated, ([\d,]+) distinct states found, "
                   r"([\d,]+) states left on queue\.$", re.M)
SUCCESS = "Model checking completed. No error has been found."


def bfs_messages(output):
    messages = [(int(k), int(level), body.strip()) for k, level, body in MESSAGE.findall(output)]
    if [k for k, _, _ in messages if k in (2187, 2186)] != [2187, 2186]:
        raise ValueError("missing BFS start or finish")
    return messages


def outcome(output, status, args):
    """Require a completed BFS and retain every verdict in emission order."""
    events = []
    if "-tool" in args:
        messages = bfs_messages(output)
        if (status != 0) != any(level == 1 for _, level, _ in messages):
            raise ValueError("exit status conflicts with error messages")
        for code, _, body in messages:
            if code in EVENTS or code in EVALUATION_ERRORS:
                # The first line identifies the property, before any state dump.
                # An assertion's second argument identifies the failing assertion.
                text = body if code == 2132 else body.partition("\n")[0]
                if not text or (code == 2193 and text != SUCCESS):
                    raise ValueError(f"incomplete verdict message {code}")
                if "-inv" in args or "-invlevel" in args:
                    text = re.sub(r"\b__DebuggerExpr__\d{13}\b", "__DebuggerExpr__ID", text)
                events.append((code, text))
        stats = [body for k, _, body in messages if k == 2199]
    else:
        # These AssertError models inspect the exact text of caught errors.
        # -tool inserts message delimiters into that text and changes the model.
        if (status or not re.search(r"^Running breadth-first search Model-Checking ", output, re.M)
                or not re.search(r"^Finished in ", output, re.M)
                or output.splitlines().count(SUCCESS) != 1 or re.search(r"^Error:", output, re.M)):
            raise ValueError("missing clean plain-text success")
        events.append((2193, SUCCESS))
        stats = [m.group() for m in STATS.finditer(output)]
    if status == 0 and (events != [(2193, SUCCESS)] or not stats):
        raise ValueError("incomplete success")
    counts = state_counts(stats)
    return dict(exit=status, events=events, counts=counts)


def state_counts(stats):
    counts = None
    if stats:
        match = STATS.fullmatch(stats[0])
        if len(stats) != 1 or not match:
            raise ValueError("ambiguous state counts")
        counts = [int(n.replace(",", "")) for n in match.groups()]
    return counts


def execute(label, command, directory, fixture, args, modules, parse=outcome):
    props = {}
    if fixture.startswith("CyclicRedefine"):
        props["tlc2.tool.impl.SpecProcessor.allowCyclicRedefinitions"] = "true"
    if fixture == "cdot":
        props["tlc2.tool.impl.Tool.cdot"] = "true"
    if fixture == "LoopTestForcedPartial":
        props["tlc2.tool.liveness.ILiveCheck.testing"] = "true"
    if fixture == "StringDeserialize":
        props["StringDeserializeTLCTest.vosFileName"] = str(directory / "StringDeserialize.vos")
    env = dict(os.environ, CLASSPATH=str(modules))
    if label == "Java":
        command = [command[0], "-Xmx768m", "-XX:+UseParallelGC",
                   *(f"-D{k}={v}" for k, v in props.items()), *command[1:]]
    else:
        env.update(props)
    proc = subprocess.run([*command, *args], cwd=directory, env=env, timeout=9,
                          stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    try:
        return parse(proc.stdout, proc.returncode, args)
    except ValueError as exc:
        raise ValueError(f"{label} exit {proc.returncode}: {exc}\n{proc.stdout[-800:]}") from exc


def category(result):
    events = result["events"]
    if not events or events[0][0] in EVALUATION_ERRORS:
        return "non-verdict"
    code = events[0][0]
    if code == 2193:
        _, distinct, queued = result["counts"]
        if queued:
            return "early stop"
        if not distinct:
            return "zero states"
    return EVENTS[code]


def compare(row, commands, common, models, modules):
    result = dict(case=row["case"], fixture=row["fixture"], scope=row["scope"])
    expected = [int(n) for n in row["events"].split(",") if n != "-"]
    args = [*common, "-noTE", *shlex.split(row["args"])]
    result["args"] = args
    try:
        with tempfile.TemporaryDirectory() as temp:
            for label, command in commands.items():
                directory = Path(temp) / label
                shutil.copytree(models / row["fixture"], directory)
                result[label] = execute(label, command, directory, row["fixture"], args, modules)
        java, go = result["Java"], result["Go"]
        kind = category(java)
        scope = kind if kind in SEPARATE else "verdict"
        if (java["exit"] != int(row["exit"]) or [k for k, _ in java["events"]] != expected
                or scope != row["scope"]):
            raise ValueError(f"Java changed from baseline {row['scope']} exit {row['exit']} "
                             f"events {row['events']}: {java}")
        if (java["exit"], java["events"], kind) != (go["exit"], go["events"], category(go)):
            raise ValueError(f"Java {java} vs Go {go}")
        result["category"] = kind
    except (OSError, ValueError, subprocess.TimeoutExpired) as exc:
        result["error"] = str(exc)
    return result


def check_verdicts(commands, common, models, modules, selected, report):
    path = models.parent / "verdicts.tsv"
    with path.open() as source:
        rows = list(csv.DictReader(source, delimiter="\t"))
    names = {row["case"] for row in rows}
    inputs = {(row["fixture"], tuple(shlex.split(row["args"]))) for row in rows}
    if not rows or len(names) != len(rows) or len(inputs) != len(rows):
        raise SystemExit("Empty manifest, duplicate case name or duplicate model invocation")
    if set(selected) - names:
        raise SystemExit(f"Unknown cases: {sorted(set(selected) - names)}")
    if selected:
        rows = [r for r in rows if r["case"] in selected]
    report.parent.mkdir(parents=True, exist_ok=True)
    totals = Counter()
    failures = differences = comparable = 0

    def check(row):
        return compare(row, commands, common, models, modules)

    # Give larger examples the entire CPU set within their individual limits.
    small = [row for row in rows if "-lncheck final" not in row["args"]]
    examples = [row for row in rows if "-lncheck final" in row["args"]]
    with report.open("w") as log:
        for group, jobs in ((small, 3), (examples, 1)):
            with ThreadPoolExecutor(max_workers=jobs) as pool:
                for result in pool.map(check, group):
                    print(json.dumps(result), file=log, flush=True)
                    if "error" in result:
                        failures += 1
                        print(f"FAIL {result['case']} {result['error']}", flush=True)
                        continue
                    totals[result["category"]] += 1
                    java, go = result["Java"]["counts"], result["Go"]["counts"]
                    if java is not None and go is not None:
                        comparable += 1
                    if java != go:
                        differences += 1
                        print(f"COUNTS {result['case']} Java {java} Go {go}", flush=True)
                    if sum(totals.values()) % 50 == 0:
                        print(f"Compared {sum(totals.values())} cases", flush=True)
    matched = sum(n for kind, n in totals.items() if kind not in SEPARATE)
    expected = sum(row["scope"] == "verdict" for row in rows)
    print(f"Model-checking verdicts matched: {matched}/{expected}")
    print("Matched outcomes:", dict(sorted(totals.items())))
    print(f"{len(rows)} cases, {failures} failures, {comparable} paired state counts, "
          f"{differences} count differences. Report: {report}")
    return int(failures != 0)

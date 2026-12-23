"""Compare the short multi-worker Java TLC regressions across independent schedules."""

from collections import Counter
import csv
import json
from pathlib import Path
import re
import shlex
import shutil
import subprocess
import tempfile
import zipfile

from tlc_verdicts import EVENTS, SUCCESS, bfs_messages, execute, state_counts


def outcome(output, status, args):
    messages = bfs_messages(output)
    start = next(body for code, _, body in messages if code == 2187)
    match = re.search(r"with (\d+) workers?\b", start)
    requested = args[args.index("-workers") + 1]
    workers = int(match[1]) if match else 0
    correct = workers >= 2 if requested == "auto" else workers == int(requested)
    if not correct:
        raise ValueError(f"expected {requested} workers, got {start}")
    counts = state_counts([body for code, _, body in messages if code == 2199])
    if not counts or not counts[1]:
        raise ValueError("missing or empty final state statistics")
    if "-recover" in args and [k for k, _, _ in messages if k in (2197, 2198)] != [2197, 2198]:
        raise ValueError("missing checkpoint recovery")
    events = []
    for code, level, body in messages:
        # Exclude trace headings and source stack frames. Keep unexpected errors
        # even after a violation, including postconditions evaluated by workers.
        if code in (2103, 2121, 2264) or (level != 1 and code not in EVENTS):
            continue
        if not body or (code == 2193 and body.splitlines()[0] != SUCCESS):
            raise ValueError(f"incomplete event {code}")
        if code == 1000:
            # Github317 wraps the missing primed variable diagnostic in GENERAL.
            _, _, detail = body.partition("@!@!@STARTMSG 2148:0 @!@!@\n")
            if not detail.strip():
                raise ValueError(f"unexpected exception: {body}")
            body = detail
        events.append((code, body.splitlines()[0]))
    return dict(workers=workers, exit=status, events=sorted(events), counts=counts)


def arguments(row, directory):
    fixture, workers, replay = row["fixture"], row["workers"], row["replay"]
    if workers != "auto" and int(workers) < 2:
        raise ValueError(f"expected multiple workers, got {workers}")
    options = shlex.split(row["args"])
    module = options.pop()
    dump = replay in ("json", "tlc")
    common = ["-tool", "-checkpoint", "0", "-fp", "4" if dump else "0"]
    seed = "15041980" if fixture == "RandomElement" else "1"
    args = [*common, "-workers", workers, "-seed", seed, *options]
    if replay == "-":
        return [*args, "-noTE", module], None, None
    if dump:
        trace = directory / ("trace." + replay)
        args.extend(["-noTE", "-dumpTrace", replay, str(trace), module])
        if fixture == "DieHardAlias":
            options, module = ["-config", "DieHard.cfg"], "DieHard.tla"
        load = [*common, "-workers", "1", "-seed", "1", "-noTE", *options,
                "-loadTrace", replay, str(trace), module]
    else:
        trace = directory / (replay + ".tla")
        args.extend(["-generateSpecTE", "-teSpecOutDir", str(trace), module])
        load = [*common, "-workers", workers, "-seed", "1", "-noTE", "-deadlock",
                "-config", trace.name, trace.name]
    return args, trace, load


def category(row):
    if row["replay"] not in ("-", "tlc", "json"):
        return "generated trace"
    if row["exit"] in ("76", "255"):
        return "non-verdict"
    if "-continue" in row["args"]:
        return "continued violations"
    return EVENTS[int(row["events"].split(",")[0])]


def check_baseline(row, label, run, competing):
    codes = [k for k, _ in run["events"]]
    if run["exit"] != int(row["exit"]) or codes != list(map(int, row["events"].split(","))):
        raise ValueError(f"{label} expected exit {row['exit']} events {row['events']}, got {run}")
    if competing and run["events"][0][1] not in {
            "Temporal property prop_14235897021223000 was violated.",
            "Temporal property neg_prop_14235897021223000 was violated."}:
        raise ValueError(f"{label} unexpected MC property: {run}")
    if "-continue" in row["args"] and run["events"][:2] != [
            (2110, "Invariant Inv1 is violated."), (2110, "Invariant Inv2 is violated.")]:
        raise ValueError(f"{label} missing continued violations: {run}")
    if row["counts"] == "dynamic":
        # Github866 stops as soon as every worker has updated its register.
        if run["counts"][2]:
            raise ValueError(f"{label} unfinished search: {run}")
    elif row["counts"] != "-" and run["counts"] != list(map(int, row["counts"].split(","))):
        raise ValueError(f"{label} expected counts {row['counts']}, got {run}")


def run_side(row, side, label, directory, commands, models, modules, competing):
    fixture = row["fixture"]
    shutil.copytree(models / fixture, directory)
    args, trace, load = arguments(row, directory)
    if "-recover" in args:
        with zipfile.ZipFile(directory / "checkpoint.zip") as archive:
            archive.extractall(directory)
    side["args"] = args
    run = side["run"] = execute(label, commands[label], directory, fixture, args, modules, outcome)
    check_baseline(row, label, run, competing)
    if load is None:
        return
    if not trace.stat().st_size:
        raise ValueError(f"{label} empty trace")
    side["replay_args"] = load
    replay = side["replay"] = execute(label, commands[label], directory, fixture, load, modules, outcome)
    if category(row) == "generated trace":
        if replay["exit"] != 12 or replay["events"] != [(2110, "Invariant _inv is violated.")]:
            raise ValueError(f"{label} unexpected generated trace result: {replay}")
    elif (run["exit"], run["events"]) != (replay["exit"], replay["events"]):
        raise ValueError(f"{label} replay changed verdict: {run} vs {replay}")
    if competing:
        other = "Go" if label == "Java" else "Java"
        cross = side["cross"] = execute(other, commands[other], directory, fixture, load, modules, outcome)
        if cross != replay:
            raise ValueError(f"{other} disagrees on {label} trace: {cross} vs {replay}")


def compare(row, commands, models, modules, iteration):
    result = dict(case=row["case"], iteration=iteration, category=category(row))
    fixture = row["fixture"]
    # MC.cfg asks for both Xshrinks and its negation. Either liveness worker
    # can win. Require both engines to identify the violation on EACH trace.
    competing = (fixture == "CodePlexBug08" and row["replay"] in ("json", "tlc")
                 and shlex.split(row["args"])[-1] == "MC.tla")
    with tempfile.TemporaryDirectory() as temp:
        try:
            for label in commands:
                result[label] = {}
                run_side(row, result[label], label, Path(temp) / label, commands, models, modules, competing)
            java, go = result["Java"]["run"], result["Go"]["run"]
            if java["workers"] != go["workers"]:
                raise ValueError(f"different worker counts: {java} vs {go}")
            if java["events"] != go["events"] and not competing:
                raise ValueError(f"verdict mismatch: {java} vs {go}")
        except (OSError, ValueError, subprocess.TimeoutExpired, zipfile.BadZipFile) as exc:
            result["error"] = str(exc)
    return result


def check_multiworker(commands, models, modules, selected, report, repeat):
    with (models.parent / "multiworker.tsv").open() as source:
        rows = list(csv.DictReader(source, delimiter="\t"))
    names = {row["case"] for row in rows}
    inputs = {(r["fixture"], r["workers"], r["replay"], tuple(shlex.split(r["args"]))) for r in rows}
    if not rows or len(names) != len(rows) or len(inputs) != len(rows):
        raise SystemExit("Empty manifest, duplicate case name or duplicate model invocation")
    if set(selected) - names:
        raise SystemExit(f"Unknown cases: {sorted(set(selected) - names)}")
    if selected:
        rows = [row for row in rows if row["case"] in selected]
    report.parent.mkdir(parents=True, exist_ok=True)
    failed = set()
    with report.open("w") as log:
        for iteration in range(1, repeat + 1):
            for row in rows:
                result = compare(row, commands, models, modules, iteration)
                print(json.dumps(result), file=log, flush=True)
                if "error" in result:
                    failed.add(row["case"])
                    print(f"FAIL round {iteration} {row['case']} {result['error']}", flush=True)
            print(f"Completed round {iteration}/{repeat}", flush=True)
    totals = Counter(category(row) for row in rows if row["case"] not in failed)
    expected = sum(category(row) != "non-verdict" for row in rows)
    matched = sum(totals.values()) - totals["non-verdict"]
    print(f"Multi-worker verdicts matched in every round: {matched}/{expected}")
    print("Matched outcomes:", dict(sorted(totals.items())))
    print(f"{len(rows)} cases, {len(failed)} failed cases. Report: {report}")
    return int(bool(failed))

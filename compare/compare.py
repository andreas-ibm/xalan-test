#!/usr/bin/env python3
"""Compare per-test results between stages produced by run-matrix.sh.

Usage: compare.py

Stages:  t0b = HEAD tests + baseline xalan-java     t1b = your tests + baseline
         t0f = HEAD tests + fixed xalan-java        t1f = your tests + fixed

Comparisons:
  1    baseline,       HEAD tests vs your tests ...... t0b -> t1b   (baseline xalan-java)
  2/3  your tests,     baseline vs fixed ............ t1b -> t1f
  4    HEAD tests,     baseline vs fixed ............ t0b -> t0f    (regression check on old tests)

Per-test outcomes are Pass / Fail / Errr / Ambg / Incp, taken from <checkresult>
elements in results.xml, or from "TestCaseClose(X) N name" lines for the jira runs.

Exit status: 0 if the fixed build shows no regressions (comparisons 2/3 and 4),
1 if it does, 2 if the stage results needed for that check are missing.
"""
import os, re, sys, glob
import xml.etree.ElementTree as ET

HERE = os.path.dirname(os.path.abspath(__file__))
RUNS = os.path.join(HERE, "runs")


def load_xml(path):
    res = {}
    try:
        root = ET.parse(path).getroot()
    except Exception:
        return None
    n = {}
    # a test can run more than once under different cases; disambiguate duplicates
    for el in root.iter("checkresult"):
        # Errr descs carry "threw: <exception text>"; keep only the test name as key
        d = (el.get("desc") or "?").split(" threw:")[0]
        n[d] = n.get(d, 0) + 1
        key = d if n[d] == 1 else "%s #%d" % (d, n[d])
        res[key] = el.get("result")
    return res


CASE = re.compile(r"TestCaseClose\((\w+)\)\s+\d+\s+(.*\S)\s*$")


def load_console(path):
    res = {}
    try:
        for line in open(path, errors="replace"):
            m = CASE.search(line)
            if m:
                res[m.group(2)] = m.group(1)
    except OSError:
        return None
    return res


def load_target(stage, tid):
    d = os.path.join(RUNS, stage, tid)
    if not os.path.isdir(d):
        return None
    x = os.path.join(d, "results.xml")
    if os.path.exists(x):
        return load_xml(x)
    return load_console(os.path.join(d, "console.log"))


def targets():
    seen = []
    for s in sorted(glob.glob(os.path.join(RUNS, "*"))):
        for t in sorted(glob.glob(os.path.join(s, "*"))):
            if os.path.isdir(t):
                tid = os.path.basename(t)
                if tid not in seen:
                    seen.append(tid)
    return seen


def tally(r):
    c = {}
    for v in r.values():
        c[v] = c.get(v, 0) + 1
    return c


def fmt(c):
    return " ".join("%s=%d" % (k, c[k]) for k in sorted(c)) or "-"


def compare(a, b, label):
    """Print the a -> b comparison; return (improved, regressed, other, missing)."""
    print("\n" + "=" * 78)
    print(label)
    print("=" * 78)
    tot_better = tot_worse = tot_other = tot_missing = 0
    for tid in targets():
        ra, rb = load_target(a, tid), load_target(b, tid)
        if ra is None or rb is None:
            print("%-16s MISSING (%s:%s %s:%s)" % (tid, a, "ok" if ra is not None else "none",
                                                   b, "ok" if rb is not None else "none"))
            tot_missing += 1
            continue
        better, worse, other, only_a, only_b = [], [], [], [], []
        for k in sorted(set(ra) | set(rb)):
            va, vb = ra.get(k), rb.get(k)
            if va == vb:
                continue
            if va is None:
                only_b.append((k, vb))
            elif vb is None:
                only_a.append((k, va))
            elif va != "Pass" and vb == "Pass":
                better.append((k, va, vb))
            elif va == "Pass" and vb != "Pass":
                worse.append((k, va, vb))
            else:
                other.append((k, va, vb))
        tot_better += len(better); tot_worse += len(worse); tot_other += len(other)
        changed = better or worse or other or only_a or only_b
        print("%-16s %s: %-34s %s: %-34s %s" % (
            tid, a, fmt(tally(ra)), b, fmt(tally(rb)), "" if changed else "(identical)"))
        for k, va, vb in better:
            print("      FIXED     %s  %s -> %s" % (k, va, vb))
        for k, va, vb in worse:
            print("      REGRESSED %s  %s -> %s" % (k, va, vb))
        for k, va, vb in other:
            print("      CHANGED   %s  %s -> %s" % (k, va, vb))
        for k, v in only_a:
            print("      ONLY-IN-%s %s (%s)" % (a, k, v))
        for k, v in only_b:
            print("      ONLY-IN-%s %s (%s)" % (b, k, v))
    print("-" * 78)
    print("TOTAL  improved=%d  regressed=%d  other-change=%d" % (tot_better, tot_worse, tot_other))
    return tot_better, tot_worse, tot_other, tot_missing


def main():
    present = set(os.listdir(RUNS)) if os.path.isdir(RUNS) else set()
    comps = [
        ("t0b", "t1b", "1) BASELINE xalan-java: HEAD tests vs your tests (what your new tests do on unfixed xalan)"),
        ("t1b", "t1f", "2/3) YOUR TESTS: baseline xalan-java vs fixed xalan-java (what the fix changes)"),
        ("t0b", "t0f", "4) HEAD TESTS: baseline xalan-java vs fixed xalan-java (regression check on pre-existing tests)"),
    ]
    results = {}
    for a, b, label in comps:
        if a in present and b in present:
            results[(a, b)] = compare(a, b, label)
        else:
            print("\n(skipping %s -> %s: stage output missing)" % (a, b))

    # ---- verdict -------------------------------------------------------
    print("\n" + "#" * 78)
    print("SUMMARY")
    print("#" * 78)
    # For the existing tests any outcome change is a problem (nothing should
    # differ); for your tests only a Pass -> not-Pass regression is.
    fix_checks = [(("t1b", "t1f"), "your tests", False), (("t0b", "t0f"), "existing tests", True)]
    status = 0
    for key, name, strict in fix_checks:
        if key not in results:
            print("  %-15s not checked (run the missing stages)" % name)
            status = 2
            continue
        better, worse, other, missing = results[key]
        if worse or (strict and other):
            print("  %-15s PROBLEM: %d regressed, %d changed outcome" % (name, worse, other))
            if status == 0:
                status = 1
        else:
            print("  %-15s OK: no regressions (%d test(s) fixed)" % (name, better))
            if other:
                print("                  note: %d test(s) changed outcome without a pass/fail flip - check the CHANGED lines" % other)
        if missing:
            print("                  warning: %d target(s) had no results to compare" % missing)
    print()
    if status == 0:
        print("RESULT: OK - the fixed xalan-java does not break anything that passed before.")
    elif status == 1:
        print("RESULT: REGRESSIONS FOUND - see the REGRESSED / CHANGED lines above.")
    else:
        print("RESULT: INCOMPLETE - run `compare/xalan-compare run all` first.")
    return status


if __name__ == "__main__":
    sys.exit(main())

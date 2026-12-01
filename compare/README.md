# xalan-compare: did my xalan-java change break anything?

Run the xalan-test suites against **two** builds of xalan-java and see, test by
test, what your change fixed and what it broke.

- **baseline** = xalan-java *without* your change
- **fixed** = xalan-java *with* your change

## The 30-second version

After you change xalan-java:

```bash
cd ~/Development/xalan-test
compare/xalan-compare test
```

That rebuilds your xalan-java, runs the tests (about 4 minutes), and ends with a
one-line verdict:

```
RESULT: OK - the fixed xalan-java does not break anything that passed before.
```

or `RESULT: REGRESSIONS FOUND`, with the offending tests listed above it.

Not sure everything is set up? Run `compare/xalan-compare check`. It tells you
what is missing and how to fix it.

## One-time set-up

You need `JAVA_HOME` pointing at a Java 8 JDK (that is what runs the tests), Maven, git, rsync and python3, plus:

1. **Your xalan-java** at `../xalan-java` (next to this `xalan-test` directory),
   with your change checked out.
2. **A clean baseline.** Run once:
   ```bash
   compare/xalan-compare setup-baseline
   ```
   This makes a second checkout, `../xalan-java-baseline`, at the commit where
   your branch left upstream master, and builds it. Pass a commit if you want a
   different one: `compare/xalan-compare setup-baseline <commit>`.
3. **The first run** has to do all four stages (about 8 minutes):
   ```bash
   compare/xalan-compare run all
   compare/xalan-compare report
   ```

Different locations? Don't edit the scripts. Create `compare/config.local.sh`
(it is git-ignored):

```bash
XALAN_JAVA=$HOME/src/xalan-java
XALAN_JAVA_BASELINE=$HOME/src/xalan-java-baseline
JAVA_HOME=/usr/lib/jvm/java-8-openjdk
```

## Commands

| Command | What it does |
|---|---|
| `test` | Rebuild your xalan-java, run the tests, show the verdict. Use `test --skip-build` if it is already built. |
| `report` | Show the verdict again from the last saved results. Also saved in `compare/runs/report.txt`. |
| `check` | Check the set-up and say what to fix. Also warns if your jar is older than your source. |
| `build` | Rebuild your xalan-java only. |
| `setup-baseline [commit]` | One-off: create and build the baseline checkout. |
| `run [auto\|fixed\|baseline\|all\|stages]` | Run tests only (see below). |
| `clean [all]` | Delete scratch copies (`all`: and saved results too). |

### When to run what

| You just... | Run |
|---|---|
| changed xalan-java | `test` |
| added or edited a test in `tests/jira/` (or changed `build.xml`) | `run all`, then `report` (or `run baseline` and `run fixed`) |
| moved the baseline to a different commit | `setup-baseline`, then `run all` |
| want to see the last result again | `report` |

`test` and plain `run` re-run the "fixed" stages every time and re-run a
"baseline" stage only if it has no saved results. The baseline results don't
change when you change xalan-java, so this saves about half the time.

## Reading the report

The report has three comparisons and a summary at the end.

```
conf.xsltc   t0b: Fail=4 Pass=1686    t0f: Fail=8 Pass=1682
      REGRESSED StylesheetTestlet{trax} copy56.xsl  Pass -> Fail
```

| Word | Meaning |
|---|---|
| `FIXED` | failed before, passes now |
| `REGRESSED` | passed before, doesn't now. **This is the one that matters.** |
| `CHANGED` | outcome changed, but not between Pass and not-Pass (for example `Fail -> Errr`) |
| `ONLY-IN-<stage>` | the test was only run in one of the two stages, e.g. your new tests |

Outcomes are `Pass`, `Fail`, `Errr`, `Ambg` or `Incp`.

The stage names are *tests* × *xalan-java*:

| Stage | Tests | xalan-java |
|---|---|---|
| `t0b` | committed (`HEAD`) | baseline |
| `t1b` | your working tree (including new, uncommitted tests) | baseline |
| `t0f` | committed (`HEAD`) | fixed |
| `t1f` | your working tree | fixed |

The comparisons:

1. **`t0b` → `t1b`**: what your new tests do on unfixed xalan. Only new tests
   should appear, as `ONLY-IN-t1b`; their outcome here doesn't matter.
2. **`t1b` → `t1f`** (your tests, before vs after the fix): you want `FIXED` for
   the test you wrote the fix for, and no `REGRESSED`.
3. **`t0b` → `t0f`** (existing tests, before vs after the fix): you want
   `TOTAL improved=0 regressed=0 other-change=0`. Anything else means your
   change altered the behaviour of an existing test.

The summary's `RESULT:` line combines 2 and 3. The command's exit code is 0 for
OK, 1 for regressions, 2 for incomplete results, so it can be used in scripts.

**Many tests fail on both builds** (most of `conferr`, and a lot of the xsltc
`exslt`, `extensions` and `bugzilla` runs). They are not your problem. Only
differences between baseline and fixed matter.

### Why did a test regress?

Look at that test's console output. Example for `copy56` in the `conf.xsltc`
suite on the fixed build:

```bash
grep -B2 -A12 "FAIL!.*copy56" compare/runs/t0f/conf.xsltc/console.log
```

The gold file and stylesheet are in `compare/work/<stage>/`.

## What is run

Each stage first compiles (`all`), then runs these targets. Results are saved in
`compare/runs/<stage>/<id>/`.

| id | What |
|---|---|
| `conf`, `accept`, `conferr`, `exslt`, `extensions`, `bugzilla`, `apitest`, `contrib`, `threads` | Interpretive Xalan |
| `jira` | Interpretive; `jira.xsltc` runs xsltc via `-Djira.xsltc=true` |
| `conf.xsltc`, `conferr.xsltc` | Native xsltc targets |
| `accept.xsltc`, `exslt.xsltc`, `extensions.xsltc`, `bugzilla.xsltc`, `apitest.xsltc`, `contrib.xsltc`, `threads.xsltc` | The same suites with `-Dsysprop.transfact=org.apache.xalan.xsltc.trax.TransformerFactoryImpl` |

Not used: `harness` and `minitest` (they call an `api` target that doesn't
exist), `alltest` and `smoketest`, and `perf`. `alltest.accept.xsltc` calls
`accept.xsltc` (commented out in `build.xml`) and `exslt.xsltc.dom` calls
`exslt.xsltc` (doesn't exist), which is why the xsltc variants are separate entries.

## How it works / things worth knowing

- **Nothing is written into your repo.** Each stage runs in a fresh scratch copy
  under `compare/work/<stage>/`. Results go to `compare/runs/`. Both are git-ignored.
- **"Committed tests" (`t0*`)** are `git archive HEAD` of this repo, with your
  working-tree `build.xml` copied over (HEAD's `build.xml` lacks the `jira.xsltc`
  target and other changes the runs need). **"Your tests" (`t1*`)** are a copy of
  the working tree, including uncommitted and untracked files. That's why new
  tests need the baseline stages re-run as well as the fixed ones.
- **Ant is run directly, not through `build.sh`.** `build.sh` always puts
  `../xalan-java/build` on the boot path, which would leak the fixed jars into
  the baseline runs. `run-matrix.sh` points at the build under test instead.
- **Java 8 only.** `-Djava.endorsed.dirs` is not supported on Java 9+.
- **Exit codes from Ant don't matter.** Ant exits 0 even when tests fail, and
  `apitest.xsltc` exits non-zero because the build file wants every API test to
  pass. `compare.py` reads the result files.
- **Matching by name.** Tests are matched by name. Two tests in the same suite
  with the same name are paired by order (`#2` suffix).
- **`mvn clean` removes the `lib/ant.jar` and `lib/ant-launcher.jar` symlinks** in
  xalan-java, which `build.sh` needs. `build` and `setup-baseline` restore them.
- **Not covered.** There are no xsltc runs for `perf`, and a fix with no matching
  test under `tests/jira/` isn't checked for correctness. Add a jira test first.

## Files

| File | Purpose |
|---|---|
| `xalan-compare` | The command to run. |
| `run-matrix.sh` | Runs the suites for the stages (used by `run`). |
| `compare.py` | Compares saved results and prints the verdict (used by `report`). |
| `config.sh` | Default locations; override in `config.local.sh`. |

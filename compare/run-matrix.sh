#!/bin/bash
#
# Run the xalan-test suites for one or more "stages" and save isolated results.
# (Normally you run this through `xalan-compare run`, not directly.)
#
# A stage is (test tree) x (xalan-java build):
#   t0b  committed (HEAD) tests   + baseline xalan-java
#   t1b  your working-tree tests  + baseline xalan-java
#   t0f  committed (HEAD) tests   + fixed xalan-java
#   t1f  your working-tree tests  + fixed xalan-java
#
# The "committed tests" tree is `git archive HEAD` of this repo with your
# working-tree build.xml copied over it (HEAD's build.xml lacks the targets
# needed to run the jira tests on xsltc).
#
# Usage: run-matrix.sh [stage ...]      (default: all four stages)
#
# Output: compare/runs/<stage>/<target-id>/{console.log,results.xml,rc}
#
# Each stage runs in a fresh scratch copy under compare/work/<stage>, so nothing
# is written into your repo. Ant is invoked directly (not via build.sh) so that
# -Djava.endorsed.dirs points at the xalan-java build UNDER TEST. build.sh
# hardcodes ../xalan-java/build, which would leak the fixed jars into baseline runs.

set -u
# shellcheck disable=SC1091
. "$(dirname "${BASH_SOURCE[0]}")/config.sh"

XSLTC_TF=org.apache.xalan.xsltc.trax.TransformerFactoryImpl

# id | ant targets | extra ant args | results.xml dir (relative to work dir, "" = parse console)
TARGETS=(
  "conf|conf||results-conf"
  "conf.xsltc|conf.xsltc||results-conf_xsltc"
  "accept|accept||results-accept"
  "conferr|conferr||results-conferr"
  "conferr.xsltc|conferr.xsltc||results-conferr-xsltc"
  "exslt|exslt||results-exslt"
  "extensions|extensions||results-extensions"
  "bugzilla|bugzilla||results-bugzilla"
  "apitest|apitest||results-api"
  "contrib|contrib||results-contrib"
  "threads|threads||results-threads"
  "jira|jira||"
  "jira.xsltc|jira|-Djira.xsltc=true|"
  # xsltc variants of the suites that have no native xsltc target: these just set
  # the javax.xml.transform.TransformerFactory system property via sysprop.transfact
  "accept.xsltc|accept|-Dsysprop.transfact=$XSLTC_TF|results-accept"
  "exslt.xsltc|exslt|-Dsysprop.transfact=$XSLTC_TF|results-exslt"
  "extensions.xsltc|extensions|-Dsysprop.transfact=$XSLTC_TF|results-extensions"
  "bugzilla.xsltc|bugzilla|-Dsysprop.transfact=$XSLTC_TF|results-bugzilla"
  "apitest.xsltc|apitest|-Dsysprop.transfact=$XSLTC_TF|results-api"
  "contrib.xsltc|contrib|-Dsysprop.transfact=$XSLTC_TF|results-contrib"
  "threads.xsltc|threads|-Dsysprop.transfact=$XSLTC_TF|results-threads"
)

die() { echo "ERROR: $*" >&2; exit 1; }

stage_cfg() {   # sets TESTS_FROM (head|working) and XJ
  case "$1" in
    t0b) TESTS_FROM=head;    XJ=$XALAN_JAVA_BASELINE ;;
    t1b) TESTS_FROM=working; XJ=$XALAN_JAVA_BASELINE ;;
    t0f) TESTS_FROM=head;    XJ=$XALAN_JAVA ;;
    t1f) TESTS_FROM=working; XJ=$XALAN_JAVA ;;
    *) echo "unknown stage '$1' (expected t0b, t1b, t0f or t1f)" >&2; return 1 ;;
  esac
}

ant_jar()      { ls "$1"/lib/ant-[0-9]*.jar 2>/dev/null | head -1; }
launcher_jar() { ls "$1"/lib/ant-launcher-[0-9]*.jar 2>/dev/null | head -1; }

run_ant() {   # run_ant <xj> <args...>
  local xj=$1; shift
  "$JAVA_HOME/bin/java" -mx1024m \
    -Djava.endorsed.dirs="$xj/build:$xj/lib/endorsed" \
    -cp "$(ant_jar "$xj"):$(launcher_jar "$xj"):$JAVA_HOME/lib/tools.jar" \
    org.apache.tools.ant.Main -Dxalan.relpath="$xj" "$@"
}

preflight() {   # preflight <xj>
  local xj=$1
  [ -n "$JAVA_HOME" ] && [ -x "$JAVA_HOME/bin/java" ] || die "no java found: JAVA_HOME is '${JAVA_HOME:-unset}'. Point JAVA_HOME at a Java 8 JDK"
  [ -f "$JAVA_HOME/lib/tools.jar" ] || die "$JAVA_HOME is not a Java 8 JDK (no lib/tools.jar). Point JAVA_HOME at a Java 8 JDK"
  [ -f "$xj/build/xalan.jar" ] || die "$xj/build/xalan.jar is missing - build xalan-java first (xalan-compare build / setup-baseline)"
  [ -n "$(ant_jar "$xj")" ] && [ -n "$(launcher_jar "$xj")" ] || die "ant jars not found in $xj/lib"
}

populate_work() {   # populate_work <head|working> <dir>
  local from=$1 work=$2
  if [ "$from" = head ]; then
    git -C "$TEST_REPO" archive HEAD | tar -x -C "$work" || return 1
    cp "$TEST_REPO/build.xml" "$work/build.xml"
    rm -rf "$work/compare"
  else
    # fresh copy: no git dir, no old results, no previously compiled classes
    rsync -a --exclude=.git --exclude=/compare --exclude='results-*' --exclude=outputs \
          --exclude='smoketest*' --exclude='Errr-*.xml' --exclude='Fail-*.xml' \
          --exclude='Pass-*.xml' --exclude='Ambg-*.xml' --exclude='Incp-*.xml' \
          --exclude=java/build --exclude='tests/*/build' --exclude='tests/extensions/java/build' \
          "$TEST_REPO/" "$work/"
  fi
}

run_stage() {
  local stage=$1
  stage_cfg "$stage" || return 1
  preflight "$XJ"
  local work="$COMPARE_DIR/work/$stage" out="$COMPARE_DIR/runs/$stage"
  echo
  echo "=== stage $stage: tests=$TESTS_FROM xalan-java=$XJ"
  rm -rf "$work" "$out"; mkdir -p "$work" "$out"
  populate_work "$TESTS_FROM" "$work" || { echo "could not prepare test tree"; return 1; }
  cd "$work" || return 1

  echo "--- compile (all)"
  run_ant "$XJ" all > "$out/compile.log" 2>&1 || { echo "compile FAILED, see $out/compile.log"; return 1; }

  local t id targets extra rdir n=0 total=${#TARGETS[@]}
  for t in "${TARGETS[@]}"; do
    IFS='|' read -r id targets extra rdir <<< "$t"
    n=$((n+1))
    mkdir -p "$out/$id"
    # start each target from clean output locations so nothing is carried over
    rm -rf results-* outputs Errr-*.xml Fail-*.xml Pass-*.xml Ambg-*.xml Incp-*.xml ResultsSummary.xml
    # shellcheck disable=SC2086
    run_ant "$XJ" $targets $extra > "$out/$id/console.log" 2>&1
    echo $? > "$out/$id/rc"
    [ -n "$rdir" ] && [ -f "$work/$rdir/results.xml" ] && cp "$work/$rdir/results.xml" "$out/$id/results.xml"
    [ -d outputs ] && cp -r outputs "$out/$id/outputs"
    printf '    [%2d/%d] %-16s (ant rc=%s)\n' "$n" "$total" "$id" "$(cat "$out/$id/rc")"
  done
}

STAGES=("$@")
[ ${#STAGES[@]} -eq 0 ] && STAGES=(t0b t1b t0f t1f)
rc=0
for s in "${STAGES[@]}"; do
  run_stage "$s" || rc=1
done
echo
[ $rc -eq 0 ] && echo "done" || echo "finished with errors"
exit $rc

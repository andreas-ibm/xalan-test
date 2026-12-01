# Shared settings for the xalan-compare tools. Sourced by xalan-compare and
# run-matrix.sh; not meant to be run directly.
#
# Every value can be overridden by an environment variable, or by creating
# compare/config.local.sh (git-ignored) containing lines such as:
#     XALAN_JAVA=$HOME/src/xalan-java
#     JAVA_HOME=/usr/lib/jvm/java-8-openjdk

COMPARE_DIR="$(CDPATH= cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEST_REPO="$(dirname "$COMPARE_DIR")"     # the xalan-test checkout this lives in
DEV_DIR="$(dirname "$TEST_REPO")"         # its parent; siblings are looked up here

# Optional per-user overrides
# shellcheck disable=SC1091
[ -f "$COMPARE_DIR/config.local.sh" ] && . "$COMPARE_DIR/config.local.sh"

# JDK used to run the tests: whatever JAVA_HOME points to. It must be a Java 8 JDK
# (java.endorsed.dirs, which the test build relies on, needs Java 8 or older).
: "${JAVA_HOME:=}"

# xalan-java checkout containing the change you want to test ("fixed")
: "${XALAN_JAVA:=$DEV_DIR/xalan-java}"

# A clean, already-built xalan-java checkout to compare against ("baseline").
# Create it with:  compare/xalan-compare setup-baseline
: "${XALAN_JAVA_BASELINE:=$DEV_DIR/xalan-java-baseline}"

# JDK used to run maven when building xalan-java. Use a Java 11/17 JDK, not the
# Java 8 from some vendors (e.g. IBM): it can bundle its own Xalan, which breaks
# the compile of xalan-java's unit tests. Default: $JAVA17_HOME if you have it set, else
# whatever `mvn` would use anyway.
: "${MVN_JAVA_HOME:=${JAVA17_HOME:-}}"

# 1 = run maven offline (-o). Set to 0 if maven needs to download things.
: "${XALAN_MVN_OFFLINE:=1}"

export JAVA_HOME MVN_JAVA_HOME XALAN_JAVA XALAN_JAVA_BASELINE XALAN_MVN_OFFLINE

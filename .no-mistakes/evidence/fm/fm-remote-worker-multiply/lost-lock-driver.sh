#!/usr/bin/env bash
# usage: lost-lock-driver.sh <code-dir-with-bin> <scratch>
# Starts a real fixture worker, then rewrites worker.lock/pid to name another live process
# (as when a second supervisor stole the lock) and checks whether the old serving loop keeps running.
set -u
CODE=$1; T=$2; rm -rf "$T"; mkdir -p "$T/root/bin" "$T/acct"
cp "$CODE"/bin/* "$T/root/bin/"; echo fixture > "$T/root/AGENTS.md"
WORKER="$T/root/bin/fm-remote-job-worker.sh"
export FM_REMOTE_JOB_STATE_ROOT="$T/state" FM_REMOTE_JOB_PLATFORM_OVERRIDE=Linux
. "$T/root/bin/fm-remote-job-lib.sh"
LOCK="$T/state/worker.lock"
trap 'ps -eo pid=,command= | grep -F "$WORKER" | grep -v grep | awk "{print \$1}" | xargs kill -KILL 2>/dev/null' EXIT
fm_remote_job_ensure_worker "$T/root" "$T/acct" || { echo "ensure failed: $FM_REMOTE_JOB_ERROR"; exit 2; }
old=$(cat "$LOCK/pid"); echo "serving loop $old owns the lock"
echo $$ > "$LOCK/pid"; echo "lock now names another owner ($$)"
for i in $(seq 1 100); do kill -0 $old 2>/dev/null || break; sleep 0.1; done
if kill -0 $old 2>/dev/null; then echo "RESULT: old serving loop STILL RUNNING after 10s beside the new owner"; else echo "RESULT: old serving loop stopped"; fi
echo "lock pid after: $(cat $LOCK/pid)"
grep -h "ownership moved" "$T"/state/logs/*.log | sed "s|$T|<T>|g" | tail -2

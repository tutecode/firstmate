#!/usr/bin/env bash
# usage: drift-driver.sh <code-dir-with-bin> <scratch>
# Drives the real fm_remote_job_ensure_worker against a real fixture worker.
# The worker records a legacy (bare lstart) start, as a pre-update Linux worker did;
# the caller then sees a /proc host (fake stat for the live owner) whose lstart drifted.
set -u
CODE=$1; T=$2; rm -rf "$T"; mkdir -p "$T/root/bin" "$T/acct" "$T/proc"
cp "$CODE"/bin/* "$T/root/bin/"; echo fixture > "$T/root/AGENTS.md"
WORKER="$T/root/bin/fm-remote-job-worker.sh"
export FM_REMOTE_JOB_STATE_ROOT="$T/state" FM_REMOTE_JOB_PLATFORM_OVERRIDE=Linux
# Every process (caller and nohup worker) sees one shared fake /proc: a Linux /proc host.
export FM_PROC_ROOT_OVERRIDE="${FAKE_PROC:?}"
. "$T/root/bin/fm-remote-job-lib.sh"
LOCK="$T/state/worker.lock"
sup() { ps -eo pid=,command= | awk -v w="$WORKER" '{c=$0; sub(/^[ \t]*[0-9]+[ \t]+/,"",c)} c ~ w"$"' | wc -l | tr -d ' '; }
loops() { ps -eo pid=,command= | grep -F "$WORKER --serve" | grep -v grep | wc -l | tr -d ' '; }
cleanup() { ps -eo pid=,command= | grep -F "$WORKER" | grep -v grep | awk '{print $1}' | xargs kill -KILL 2>/dev/null; }
trap cleanup EXIT
timeout_ensure() { ( fm_remote_job_ensure_worker "$T/root" "$T/acct" >/dev/null 2>&1 ) & local p=$!; for _ in $(seq 1 600); do kill -0 $p 2>/dev/null || { wait $p; return; }; sleep 0.1; done; kill $p; echo "ensure timed out after 60s"; return 1; }
fm_remote_job_ensure_worker "$T/root" "$T/acct" || { echo "initial ensure failed: $FM_REMOTE_JOB_ERROR"; exit 2; }
old=$(cat "$LOCK/pid"); echo "clean start: owner=$old recorded_start='$(cat $LOCK/start)' supervisors=$(sup) serving_loops=$(loops)"
# Pre-update owner recorded bare ps lstart, which has since drifted (WSL2).
echo 'Mon Jan  1 00:00:00 2001' > "$LOCK/start"
echo "after drift: recorded_start='$(cat $LOCK/start)' process_start='$(fm_remote_job_process_start $old)'"
for i in $(seq 1 13); do
  timeout_ensure || echo "ensure $i failed: ${FM_REMOTE_JOB_ERROR:-}"
done
sleep 3
echo "after 13 ensure calls: supervisors=$(sup) serving_loops=$(loops) lock_owner=$(cat $LOCK/pid 2>/dev/null) original_owner_alive=$(kill -0 $old 2>/dev/null && echo yes || echo no)"
ps -eo pid=,ppid=,command= | grep -F "$WORKER" | grep -v grep | sed "s|$T|<T>|" | sed "s/^/  proc: /"
echo "ownership errors in log: $(grep -c 'cannot acquire or safely reclaim worker ownership' $T/state/logs/*.log 2>/dev/null | awk -F: '{s+=$NF} END{print s+0}')"
# Upgrade path: stale code identity must replace the drifted owner exactly once.
echo stale > "$T/state/worker.identity"
timeout_ensure || echo "upgrade ensure failed: ${FM_REMOTE_JOB_ERROR:-}"
for i in 1 2 3; do timeout_ensure; done; sleep 2
echo "after stale-identity upgrade + 3 ensures: supervisors=$(sup) serving_loops=$(loops) lock_owner=$(cat $LOCK/pid 2>/dev/null) original_owner_alive=$(kill -0 $old 2>/dev/null && echo yes || echo no)"

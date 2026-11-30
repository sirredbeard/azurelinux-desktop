#!/usr/bin/env bash
# File a brief issue for a failed canary test run and hand it to Copilot.
#
# Called from the canary-test job in containers.yml when the test step
# fails. The job is continue-on-error, so a red canary never blocks a
# release; this script is what makes the failure visible instead.
#
# The hand-off is one command: gh issue create --assignee @copilot
# (gh 2.76+) files the issue already assigned to the Copilot coding
# agent, which opens a proposed fix PR. That only triggers the agent
# when GH_TOKEN is a user token (the COPILOT_ASSIGN_PAT secret);
# GitHub does not let the built-in GITHUB_TOKEN start the agent. If
# the assigned create fails, the script retries unassigned so the
# failure is still filed, and warns instead of failing.
#
# If an open issue with the same title already exists, the script
# comments on it with the new run instead of opening a duplicate.
#
# Usage: file-canary-failure.sh <log-dir>
# Env: GH_TOKEN (set by the workflow), CANARY_FAILURE_DRY_RUN=1 prints
# the issue and the gh commands instead of running them.
set -uo pipefail

LOG_DIR="${1:?usage: file-canary-failure.sh <log-dir>}"
TITLE="Canary test failed"
RUN_URL="${GITHUB_SERVER_URL:-https://github.com}/${GITHUB_REPOSITORY:-sirredbeard/azurelinux-desktop}/actions/runs/${GITHUB_RUN_ID:-0}"
DRY_RUN="${CANARY_FAILURE_DRY_RUN:-0}"

excerpt() {
    local newest
    newest="$(ls -t "$LOG_DIR"/*.log "$LOG_DIR"/*.txt 2>/dev/null | head -1 || true)"
    if [[ -z "$newest" ]]; then
        echo "No canary log was produced. See the canary-test step output in the run."
        return
    fi
    {
        grep -hE 'Skipping packages|Problem|FAIL|Error|error:' "$newest" | head -20
        echo "..."
        tail -20 "$newest"
    } | head -40
}

BODY_FILE="$(mktemp)"
{
    echo "The canary test failed."
    echo
    echo "Run: $RUN_URL"
    echo
    echo '```'
    excerpt
    echo '```'
    echo
    echo "@copilot Open a proposed PR that fixes this failure."
} > "$BODY_FILE"

if [[ "$DRY_RUN" == "1" ]]; then
    echo "[dry-run] title: $TITLE"
    echo "[dry-run] body:"
    cat "$BODY_FILE"
    echo "[dry-run] gh issue create --title \"$TITLE\" --body-file $BODY_FILE --assignee @copilot"
    exit 0
fi

existing="$(gh issue list --state open --search "\"$TITLE\" in:title" \
    --json number --jq '.[0].number // empty' 2>/dev/null || true)"

if [[ -n "$existing" ]]; then
    echo "Open failure issue already exists: #$existing; commenting instead."
    gh issue comment "$existing" --body-file "$BODY_FILE" || \
        echo "warning: could not comment on #$existing" >&2
    exit 0
fi

if ! url="$(gh issue create --title "$TITLE" --body-file "$BODY_FILE" --assignee "@copilot")"; then
    echo "warning: assigned create failed; filing unassigned. The" >&2
    echo "COPILOT_ASSIGN_PAT secret is required for the assignment to" >&2
    echo "trigger the Copilot coding agent." >&2
    url="$(gh issue create --title "$TITLE" --body-file "$BODY_FILE")" || {
        echo "warning: could not create the failure issue" >&2
        exit 0
    }
fi
echo "Filed: $url"
exit 0

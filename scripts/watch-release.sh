#!/usr/bin/env bash
#
# Watch one release tag's CI run, and say so when the same tag gets built twice.
#
# `gh run watch <id>` only follows the run you hand it. On 2026-12-03 the
# Actions service was down while the tag was pushed, the event was delivered
# late, a manual dispatch had already started a build, and the two runs raced:
# the second overwrote the release asset and then failed on the final
# "Publish the AltStore source" push because the first had already moved main.
# Watching by run id never noticed the sibling run. This polls by tag instead
# and treats "more than one run for this tag" as a finding.
#
# Usage:
#   scripts/watch-release.sh                  # newest tag in this checkout
#   scripts/watch-release.sh v2.0.13
#   scripts/watch-release.sh v2.0.13 --once   # one snapshot, no waiting
#   scripts/watch-release.sh v2.0.13 --interval 30
#
# Exit status:
#   0  exactly one run for the tag, and it succeeded
#   1  a run failed, was cancelled or timed out
#   2  more than one run exists for the tag, even if all succeeded
#   3  usage or environment problem

set -uo pipefail

TAG=""
INTERVAL=20
ONCE=0
WORKFLOW="release-unsigned.yml"

usage() {
    sed -n '3p;13,23p' "$0" | sed 's/^# \{0,1\}//'
}

while [ $# -gt 0 ]; do
    case "$1" in
        --once) ONCE=1; shift ;;
        --interval)
            [ $# -ge 2 ] || { echo "--interval needs a value" >&2; exit 3; }
            INTERVAL="$2"; shift 2 ;;
        --workflow)
            [ $# -ge 2 ] || { echo "--workflow needs a value" >&2; exit 3; }
            WORKFLOW="$2"; shift 2 ;;
        -h|--help) usage; exit 0 ;;
        -*) echo "unknown option: $1 (try --help)" >&2; exit 3 ;;
        *)
            [ -z "$TAG" ] || { echo "only one tag at a time" >&2; exit 3; }
            TAG="$1"; shift ;;
    esac
done

case "$INTERVAL" in
    ''|*[!0-9]*) echo "--interval must be a whole number of seconds" >&2; exit 3 ;;
esac

command -v gh >/dev/null 2>&1 || { echo "gh is not installed" >&2; exit 3; }
gh auth status >/dev/null 2>&1 || { echo "gh is not logged in (run: gh auth login)" >&2; exit 3; }

if [ -z "$TAG" ]; then
    TAG=$(git describe --tags --abbrev=0 2>/dev/null) || {
        echo "no tag here; pass one explicitly, e.g. $0 v2.0.13" >&2
        exit 3
    }
fi

case "$TAG" in
    v*) ;;
    *) TAG="v$TAG" ;;
esac

# One TSV row per run, oldest first: id, event, status, conclusion, created.
fetch_runs() {
    gh run list \
        --branch "$TAG" \
        --workflow "$WORKFLOW" \
        --limit 30 \
        --json databaseId,event,status,conclusion,createdAt \
        --jq 'sort_by(.createdAt) | .[] | [(.databaseId|tostring), .event, .status, (.conclusion // "-"), .createdAt] | @tsv'
}

stamp() {
    date -u +%H:%M:%SZ
}

print_run() {
    printf '  %-12s %-18s %-10s %-10s %s\n' "$1" "$2" "$3" "$4" "$5"
}

printf 'Watching %s (workflow %s) every %ss\n' "$TAG" "$WORKFLOW" "$INTERVAL"

seen=""
api_failures=0
announced_empty=0
new_during_watch=0
first_poll=1
dup_signature=""

while :; do
    if ! tsv=$(fetch_runs 2>/dev/null); then
        api_failures=$((api_failures + 1))
        printf '[%s] GitHub API did not answer (%d in a row); retrying\n' "$(stamp)" "$api_failures"
        if [ "$ONCE" -eq 1 ]; then
            exit 3
        fi
        sleep "$INTERVAL"
        continue
    fi
    api_failures=0

    total=0
    pending=0
    failed=0
    while IFS=$'\t' read -r id event status conclusion created; do
        [ -n "$id" ] || continue
        total=$((total + 1))
        case "$status" in
            completed) ;;
            *) pending=$((pending + 1)) ;;
        esac
        # gh prints a null conclusion as "-": that run is still going, not failed.
        case "$conclusion" in
            success|skipped|-|"") ;;
            *) failed=$((failed + 1)) ;;
        esac
        case " $seen " in
            *" $id "*) ;;
            *)
                # The first poll is the baseline, not a discovery: everything
                # already there is the backlog this script was started for.
                if [ "$first_poll" -eq 0 ] && [ -n "$seen" ]; then
                    new_during_watch=1
                    printf '[%s] new run appeared: #%s (%s)\n' "$(stamp)" "$id" "$event"
                fi
                seen="$seen $id"
                ;;
        esac
    done <<EOF
$tsv
EOF

    if [ "$total" -eq 0 ]; then
        if [ "$announced_empty" -eq 0 ]; then
            printf '[%s] no run for %s yet.\n' "$(stamp)" "$TAG"
            printf '  A pushed tag normally starts one within a minute. If it does not,\n'
            printf '  check https://www.githubstatus.com before dispatching by hand:\n'
            printf '  a manual dispatch into this same tag counts as a second run.\n'
            announced_empty=1
        fi
        if [ "$ONCE" -eq 1 ]; then
            exit 3
        fi
        sleep "$INTERVAL"
        continue
    fi

    printf '[%s] %d run(s), %d pending, %d failed\n' "$(stamp)" "$total" "$pending" "$failed"
    first_poll=0

    # Say it when the picture changes, not on every poll.
    if [ "$total" -gt 1 ] && [ "$tsv" != "$dup_signature" ]; then
        dup_signature="$tsv"
        printf '  !! %s has %d runs - the tag was built more than once:\n' "$TAG" "$total"
        while IFS=$'\t' read -r id event status conclusion created; do
            [ -n "$id" ] || continue
            print_run "#$id" "$event" "$status" "$conclusion" "$created"
        done <<EOF
$tsv
EOF
        printf '  Two builds of one tag race on altstore-source.json; the later asset can\n'
        printf '  disagree with the size the earlier run wrote. Compare them before shipping.\n'
    fi

    if [ "$ONCE" -eq 1 ] || [ "$pending" -eq 0 ]; then
        break
    fi
    sleep "$INTERVAL"
done

printf '\nResult for %s\n' "$TAG"
while IFS=$'\t' read -r id event status conclusion created; do
    [ -n "$id" ] || continue
    print_run "#$id" "$event" "$status" "$conclusion" "$created"
done <<EOF
$tsv
EOF

release_url=$(gh release view "$TAG" --json url --jq .url 2>/dev/null || true)
[ -n "$release_url" ] && printf 'Release: %s\n' "$release_url"
[ "$new_during_watch" -eq 1 ] && printf 'Note: a second run started while watching - that alone is worth a look.\n'

if [ "$failed" -gt 0 ]; then
    printf 'Verdict: at least one run did not succeed.\n'
    exit 1
fi
if [ "$total" -gt 1 ]; then
    printf 'Verdict: more than one run for one tag.\n'
    exit 2
fi
printf 'Verdict: one run, all green.\n'
exit 0

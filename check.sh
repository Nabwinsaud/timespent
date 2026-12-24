#!/bin/sh
# Compare Timespent's log with what macOS itself recorded.
log="$HOME/Library/Application Support/Timespent/events.jsonl"
[ -f "$log" ] || { echo "No log yet: $log"; exit 1; }
since=$(head -1 "$log" | sed 's/.*"at":"\([^"]*\)".*/\1/' | cut -c1-19 | tr T ' ')

echo "== Timespent"
grep -E '"event":"(start|quit|sleep|wake|powerOff)"' "$log" |
    sed -E 's/.*"at":"([^"]*)".*"event":"([^"]*)".*/\1  \2/'

echo; echo "== macOS, since $since (background wakes left out)"
# Sleeping again after a background wake is not a new sleep, so only changes are printed.
pmset -g log | awk -v since="$since" '
    $4 == "Sleep" && $5 == "Entering" { new = "sleep" }
    $4 == "Wake"  && $5 != "Requests" { new = "wake" }
    new && new != state { state = new; if ($1 " " $2 >= since) print $1 "T" $2 "  " new }
    { new = "" }'

echo; echo "== macOS, recent boots and shutdowns"
last -6 reboot shutdown

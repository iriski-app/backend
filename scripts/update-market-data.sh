#!/usr/bin/env bash
set -u

if [[ $# -eq 0 ]]; then
    update_date=$(TZ=Europe/Moscow date -d yesterday +%F)
elif [[ $# -eq 2 && $1 == "--date" ]] && date -d "$2" +%F >/dev/null 2>&1 && [[ $(date -d "$2" +%F) == "$2" ]]; then
    update_date=$2
else
    printf 'Usage: %s [--date YYYY-MM-DD]\n' "$0" >&2
    exit 2
fi

lock_file="${UPDATE_LOCK_FILE:-/tmp/iriski-market-data.lock}"
exec 9>"$lock_file" || exit 1
if ! flock -n 9; then
    echo "Another market data update is running" >&2
    exit 1
fi

status=0
for source in fx-collector collector; do
    succeeded=0
    for attempt in 1 2 3; do
        printf 'date=%s source=%s attempt=%s status=started\n' "$update_date" "$source" "$attempt"
        if "./bin/$source" --date "$update_date"; then
            printf 'date=%s source=%s status=success\n' "$update_date" "$source"
            succeeded=1
            break
        fi
        printf 'date=%s source=%s attempt=%s status=failed\n' "$update_date" "$source" "$attempt" >&2
        if [[ $attempt -lt 3 ]]; then
            sleep 30
        fi
    done
    if [[ $succeeded -eq 0 ]]; then
        status=1
    fi
done
exit "$status"

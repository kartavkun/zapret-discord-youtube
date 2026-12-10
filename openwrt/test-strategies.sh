#!/bin/sh
# Run by the LuCI worker while it holds the service operation lock.
set -eu
project=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
scan=$1
endpoints='www.youtube.com youtubei.googleapis.com i.ytimg.com redirector.googlevideo.com discord.com cdn.discordapp.com'

check_endpoint() {
    host=$1
    ok=0
    for protocol in http tls12 tls13; do
        case "$protocol" in
            http) set -- "http://$host/";;
            tls12) set -- --tlsv1.2 --tls-max 1.2 "https://$host/";;
            tls13) set -- --tlsv1.3 --tls-max 1.3 "https://$host/";;
        esac
        if curl -4 --noproxy '*' --http1.1 --head --silent --output /dev/null \
            --connect-timeout 3 --max-time 4 "$@"; then
            ok=$((ok + 1))
        fi
    done
    printf '%s\n' "$ok" >"$scan/check.$host"
}

sh "$project/install.sh" --list >"$scan/presets"
total=$(wc -l <"$scan/presets" | tr -d ' ')
[ "$total" -gt 0 ] || { echo 'Список стратегий пуст.'; exit 1; }
index=0
: >"$scan/scores"
while IFS= read -r strategy; do
    index=$((index + 1))
    printf '%s/%s · %s\n' "$index" "$total" "$strategy" >"$scan/progress.next"
    mv "$scan/progress.next" "$scan/progress"
    if ! ZAPRET_TRIAL_DIR="$scan" sh "$project/install.sh" "$strategy" >"$scan/install.log" 2>&1; then
        printf '%s\t%s\n' -1 "$strategy" >>"$scan/scores"
        continue
    fi
    rm -f "$scan"/check.*
    for host in $endpoints; do
        check_endpoint "$host" &
    done
    wait
    score=$(awk '{n += $1} END { print n + 0 }' "$scan"/check.*)
    printf '%s\t%s\n' "$score" "$strategy" >>"$scan/scores"
done <"$scan/presets"

printf 'Проверено на роутере: %s стратегий. HTTP, TLS 1.2 и TLS 1.3 по IPv4.\n' "$total"
sort -nr "$scan/scores" | awk -F '\t' '{
    if ($1 < 0) printf "ошибка запуска · %s\n", $2
    else printf "%2d/18 · %s\n", $1, $2
}'

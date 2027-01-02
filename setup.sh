#!/bin/sh
# Run from a local checkout/archive of the openwrt branch.
set -eu
. "$(dirname "$0")/openwrt/common.sh"
require_router
[ "$#" -le 1 ] || fail 'использование: sh setup.sh [папка с релизом zapret2]'
lock_config
if ! command -v curl >/dev/null 2>&1 || [ ! -s /etc/ssl/certs/ca-certificates.crt ]; then
    prepare_downloads 8>&-
fi

legacy_dir=/opt/zapret
legacy_service=/etc/init.d/zapret
legacy_running=
legacy_enabled=
migrating=
new_install=
pending=$ZAPRET_DIR.setup-pending
work=
cleanup() {
    result=$?
    if [ "$result" != 0 ] && [ -n "$migrating" ]; then
        if [ -x "$SERVICE" ]; then
            "$SERVICE" stop 8>&- || true
            "$SERVICE" disable 8>&- || true
        fi
        [ -z "$legacy_enabled" ] || "$legacy_service" enable 8>&- || true
        [ -z "$legacy_running" ] || "$legacy_service" start 8>&- || true
        echo 'Установка zapret2 не завершилась. Восстановлено прежнее состояние службы zapret.' >&2
    fi
    [ -z "$work" ] || rm -rf "$work"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

if [ -x "$ZAPRET_DIR/nfq2/nfqws2" ] && [ -x "$SERVICE" ]; then
    if [ -f "$pending" ]; then
        new_install=1
        strategy=$(current_strategy) || strategy=
    else
        strategy=$(current_strategy) || strategy=general
    fi
else
    new_install=1
    if [ "$#" -eq 1 ]; then
        upstream=$(CDPATH= cd -- "$1" && pwd)
        [ -f "$upstream/install_easy.sh" ] && [ -d "$upstream/nfq2" ] ||
            fail "в $upstream нет распакованного релиза zapret2"
    else
        work=$(mktemp -d /tmp/zapret2-install.XXXXXX)
        fetch https://api.github.com/repos/bol-van/zapret2/releases/latest "$work/release.json"
        version=$(sed -n 's/.*"tag_name": *"\([^"]*\)".*/\1/p' "$work/release.json" | head -n 1)
        case "$version" in ''|*[!a-zA-Z0-9._-]*) fail 'не удалось определить версию zapret2';; esac
        asset=zapret2-$version-openwrt-embedded.tar.gz
        fetch "https://github.com/bol-van/zapret2/releases/download/$version/$asset" "$work/$asset"
        tar -xzf "$work/$asset" -C "$work"
        upstream=
        for dir in "$work"/zapret2-*/; do
            [ -f "$dir/install_easy.sh" ] && [ -d "$dir/nfq2" ] && upstream=$dir
        done
        [ -n "$upstream" ] || fail 'в архиве нет релиза zapret2'
    fi
    mkdir -p "$(dirname "$pending")"
    : >"$pending"
fi

# A disabled legacy install is a rollback copy after the first successful cutover.
if [ -x "$legacy_service" ] &&
   { "$legacy_service" running >/dev/null 2>&1 || "$legacy_service" enabled >/dev/null 2>&1; }; then
    migrating=1
    if [ -z "${strategy:-}" ] && [ -f "$legacy_dir/config" ]; then
        old=$(sed -n '1s/^# //p;1q' "$legacy_dir/config" | tr -d ' _')
        strategies=$(sh "$PROJECT_DIR/install.sh" --list)
        while IFS= read -r name; do
            if [ "$(printf '%s' "$name" | tr -d ' _')" = "$old" ]; then
                strategy=$name
                break
            fi
        done <<STRATEGIES
$strategies
STRATEGIES
    fi
    if "$legacy_service" enabled >/dev/null 2>&1; then
        legacy_enabled=1
        "$legacy_service" disable 8>&-
    fi
    if "$legacy_service" running >/dev/null 2>&1; then
        legacy_running=1
        "$legacy_service" stop 8>&-
    fi
fi

if [ -n "${upstream:-}" ]; then
    (cd "$upstream" && sh ./install_easy.sh) 8>&-
fi
[ -x "$SERVICE" ] && [ -x "$ZAPRET_DIR/nfq2/nfqws2" ] || fail 'штатная установка zapret2 не завершена'
if [ -n "$migrating" ]; then
    mkdir -p "$ZAPRET_DIR/hostlists"
    for path in "$legacy_dir"/hostlists/*-user.txt "$legacy_dir"/hostlists/.game_filter.enabled \
        "$legacy_dir"/hostlists/.youtube_ws.enabled; do
        if [ -f "$path" ] && [ ! -e "$ZAPRET_DIR/hostlists/${path##*/}" ]; then
            cp -p "$path" "$ZAPRET_DIR/hostlists/"
        fi
    done
fi
if [ -n "$new_install" ] && [ ! -e "$ZAPRET_DIR/config.router" ]; then
    # Keep network choices from the upstream installer, or from the live legacy configuration.
    source_config=$ZAPRET_DIR/config
    if [ -n "$migrating" ] && [ -f "$legacy_dir/config" ]; then
        source_config=$legacy_dir/config
    fi
    if [ -f "$source_config" ]; then
        detect_firewall=
        if [ "$source_config" = "$legacy_dir/config" ] && command -v fw4 >/dev/null 2>&1; then
            detect_firewall=1
        fi
        {
            printf '%s\n' 'DISABLE_IPV6=0'
            awk -v detect_firewall="$detect_firewall" '
                /^FWTYPE=/ && detect_firewall { next }
                /^(FWTYPE|POSTNAT|OPENWRT_LAN|OPENWRT_WAN4|OPENWRT_WAN6|DISABLE_IPV4|DISABLE_IPV6|FLOWOFFLOAD)=/ { print }
            ' "$source_config"
        } >"$ZAPRET_DIR/config.router"
    fi
    if [ -n "$migrating" ] && [ -f "$legacy_dir/config.router" ]; then
        printf '\n' >>"$ZAPRET_DIR/config.router"
        cat "$legacy_dir/config.router" >>"$ZAPRET_DIR/config.router"
    fi
fi
sh "$PROJECT_DIR/install.sh" "${strategy:-general}"
"$SERVICE" running 8>&-
[ -z "$new_install" ] || "$SERVICE" enable 8>&-
rm -f "$pending"
migrating=
if [ -d /usr/share/luci/menu.d ] && [ -x /etc/init.d/rpcd ]; then
    if ! sh "$PROJECT_DIR/install-luci.sh"; then
        fail 'Zapret2 запущен, но установить страницу LuCI не удалось. Повторите sh install-luci.sh.'
    fi
fi

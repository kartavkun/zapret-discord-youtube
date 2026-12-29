#!/bin/sh
set -eu
. "$(dirname "$0")/openwrt/common.sh"
if [ "${1:-}" = --help ]; then
    echo 'Использование: sh install.sh [имя стратегии [off|tcp|udp|all] | --list | --check имя стратегии]'
    exit 0
fi
if [ "${1:-}" = --list ]; then
    for file in "$PROJECT_DIR"/strategies/*; do
        [ -f "$file" ] && [ "${file##*/}" != config.base ] && basename "$file"
    done
    exit 0
fi
check=
if [ "${1:-}" = --check ]; then
    [ "$#" -eq 2 ] || fail 'укажите имя стратегии для проверки'
    shift
    check=1
fi
require_router
[ "$#" -le 2 ] || fail 'проверьте аргументы через --help'
game=${2:-}
case "$game" in ''|off|tcp|udp|all) ;; *) fail 'игровой режим: off|tcp|udp|all';; esac
strategy=${1:-general}
case "$strategy" in ''|*/*|config.base) fail "укажите имя стратегии из --list";; esac
strategy_file=$PROJECT_DIR/strategies/$strategy
[ -f "$strategy_file" ] || fail "неизвестная стратегия: $strategy"
[ -x "$ZAPRET_DIR/nfq2/nfqws2" ] || fail 'сначала установите движок zapret2'
[ -n "$check" ] || [ -x "$SERVICE" ] || fail 'сначала выполните sh setup.sh'
if [ -n "${ZAPRET_TRIAL_DIR:-}" ]; then
    [ "$#" -eq 1 ] && [ -d "$ZAPRET_TRIAL_DIR" ] || fail 'некорректный режим тестирования'
fi
lock_config
work=$(mktemp -d "$ZAPRET_DIR/.configure.XXXXXX")
marker=$ZAPRET_DIR/hostlists/.game_filter.enabled
marker_changed=
config_changed=
rollback_game() {
    [ -n "$marker_changed" ] || return 0
    if [ -f "$work/game.previous" ]; then
        mv "$work/game.previous" "$marker"
    else
        rm -f "$marker"
    fi
    marker_changed=
}
rollback_config() {
    [ -n "$config_changed" ] || return 0
    if [ -f "$work/config.previous" ]; then
        mv "$work/config.previous" "$ZAPRET_DIR/config"
        "$SERVICE" restart 8>&- || true
    else
        rm -f "$ZAPRET_DIR/config"
        "$SERVICE" stop 8>&- || true
    fi
    config_changed=
}
cleanup() {
    rollback_game
    rollback_config
    rm -rf "$work"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
# The desktop defaults in main force iptables. OpenWrt with fw4 uses nftables.
firewall=
if command -v fw4 >/dev/null 2>&1; then
    firewall=nftables
fi
# Preserve local network settings separately from the selected strategy.
{
    printf '# %s\n' "$strategy"
    # Insert the profile before the base config's YouTube Lua post-processing.
    awk -v profile="$strategy_file" -v firewall="$firewall" '
        /^FWTYPE=/ {
            if (firewall != "") print "FWTYPE=" firewall
            next
        }
        /^#NFQWS2_OPT=$/ {
            while ((getline line < profile) > 0) print line
            close(profile)
            next
        }
        { print }
    ' "$PROJECT_DIR/strategies/config.base"
    printf '\n'
    [ ! -f "$ZAPRET_DIR/config.router" ] || cat "$ZAPRET_DIR/config.router"
} > "$work/config"
sh -n "$work/config"
# nfqws2 reads these files after dropping root privileges, including when called by rpcd.
(umask 022; mkdir -p "$ZAPRET_DIR/hostlists" "$ZAPRET_DIR/files/fake")
if [ -z "${ZAPRET_TRIAL_DIR:-}" ]; then
    for file in "$PROJECT_DIR"/hostlists/*.txt; do
        name=${file##*/}
        case "$name" in
            *-user.txt) [ ! -e "$ZAPRET_DIR/hostlists/$name" ] || continue;;
        esac
        cp "$file" "$ZAPRET_DIR/hostlists/$name"
        chmod 644 "$ZAPRET_DIR/hostlists/$name"
    done
    if [ ! -f "$ZAPRET_DIR/.wsuser" ]; then
        printf '%s\n' daemon >"$ZAPRET_DIR/.wsuser"
    fi
    for name in quic-upgrade.lua wssize-compensate.lua wssize-retry.lua; do
        cp "$PROJECT_DIR/lua/$name" "$ZAPRET_DIR/lua/$name"
        chmod 644 "$ZAPRET_DIR/lua/$name"
    done
    mkdir -p "$ZAPRET_DIR/init.d/openwrt/custom.d"
    cp "$PROJECT_DIR/openwrt/custom.d/50-wssize.sh" "$ZAPRET_DIR/init.d/openwrt/custom.d/50-wssize.sh"
    chmod 644 "$ZAPRET_DIR/init.d/openwrt/custom.d/50-wssize.sh"
fi
# Download only payloads referenced by this strategy, not every upstream asset.
for name in $(strategy_fake_names "$strategy_file"); do
    file=$ZAPRET_DIR/files/fake/$name
    if [ ! -s "$file" ]; then
        fetch "https://raw.githubusercontent.com/Flowseal/zapret-discord-youtube/main/bin/$name" "$work/$name"
        [ -s "$work/$name" ] || fail "пустой файл $name"
        chmod 644 "$work/$name"
        mv "$work/$name" "$file"
    else
        chmod 644 "$file"
    fi
done
if [ -n "$game" ]; then
    [ ! -f "$marker" ] || cp -p "$marker" "$work/game.previous"
    marker_changed=1
    if [ "$game" = off ]; then
        rm -f "$marker"
    else
        printf '%s\n' "$game" > "$work/game"
        mv "$work/game" "$marker"
    fi
fi
# Evaluate in a subshell; do not pollute installation variables with the config.
(
    ZAPRET_BASE=$ZAPRET_DIR
    . "$work/config"
    [ -n "${NFQWS2_OPT:-}" ] || fail 'NFQWS2_OPT пуст'
    set -f
    # Match the Lua initialization and queue used by the upstream OpenWrt service.
    "$ZAPRET_DIR/nfq2/nfqws2" --dry-run --qnum="${QNUM:-300}" --user="$WS_USER" --fwmark="$DESYNC_MARK" \
        --lua-init=@"$ZAPRET_DIR/lua/zapret-lib.lua" \
        --lua-init=@"$ZAPRET_DIR/lua/zapret-antidpi.lua" \
        --lua-init=@"$ZAPRET_DIR/lua/zapret-auto.lua" $NFQWS2_OPT
) || fail 'nfqws2 отклонил стратегию; прежний config сохранён'
[ -z "$check" ] || exit 0
if [ -n "${ZAPRET_TRIAL_DIR:-}" ]; then
    # OpenWrt's upstream service sources ZAPRET_CONFIG for this restart only.
    trial_config=$ZAPRET_TRIAL_DIR/config
    cp "$work/config" "$trial_config"
    if ! ZAPRET_CONFIG="$trial_config" "$SERVICE" restart 8>&- ||
       ! ZAPRET_CONFIG="$trial_config" "$SERVICE" running 8>&-; then
        "$SERVICE" restart 8>&- || true
        fail 'не удалось запустить тестовую стратегию'
    fi
    echo "Запущена тестовая стратегия: $strategy"
    exit 0
fi
backup=$ZAPRET_DIR/config.backup
[ ! -f "$ZAPRET_DIR/config" ] || cp -p "$ZAPRET_DIR/config" "$work/config.previous"
config_changed=1
mv "$work/config" "$ZAPRET_DIR/config"
publish_backup() {
    [ -f "$work/config.previous" ] || return 0
    cp -p "$work/config.previous" "$work/config.backup" && mv "$work/config.backup" "$backup"
}
if ! "$SERVICE" restart 8>&- || ! publish_backup; then
    fail "не удалось применить настройки zapret; возвращаем предыдущую конфигурацию"
fi
config_changed= marker_changed=
# Keep the CLI installer's autostart behavior. Applying settings in LuCI leaves it to the service controls.
[ -n "$game" ] || "$SERVICE" enable 8>&-
echo "Применена стратегия: $strategy"

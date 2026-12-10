#!/bin/sh
set -eu
. "$(dirname "$0")/openwrt/common.sh"
case "${1:-help}" in
    help|--help)
        echo 'Использование: sh utils-zapret.sh КОМАНДА [АРГУМЕНТ]'
        echo 'Команды: list, switch ИМЯ, start, stop, restart, status, enable, disable,'
        echo '         game off|tcp|udp|all, log, restore'
        exit 0;;
    list) exec sh "$PROJECT_DIR/install.sh" --list;;
    switch) shift; exec sh "$PROJECT_DIR/install.sh" "$@";;
esac
require_router
[ -x "$SERVICE" ] || fail "служба zapret не установлена"
case "$1" in
    status) exec "$SERVICE" status;;
    start|stop|restart|enable|disable)
        lock_config
        "$SERVICE" "$1" 8>&-
        ;;
    log) logread -e zapret; exit;;
    restore)
        [ -f "$ZAPRET_DIR/config.backup" ] || fail "нет config.backup"
        lock_config
        work=$(mktemp -d "$ZAPRET_DIR/.restore.XXXXXX")
        trap 'rm -rf "$work"' EXIT
        [ ! -f "$ZAPRET_DIR/config" ] || cp -p "$ZAPRET_DIR/config" "$work/original"
        cp -p "$ZAPRET_DIR/config.backup" "$work/config"
        mv "$work/config" "$ZAPRET_DIR/config"
        if ! "$SERVICE" restart 8>&-; then
            if [ -f "$work/original" ]; then
                mv "$work/original" "$ZAPRET_DIR/config"
                "$SERVICE" restart 8>&- || true
            else
                rm -f "$ZAPRET_DIR/config"
                "$SERVICE" stop 8>&- || true
            fi
            fail "не удалось запустить службу с резервной конфигурацией"
        fi
        ;;
    game)
        lock_config
        mode=${2:-}
        marker=$ZAPRET_DIR/hostlists/.game_filter.enabled
        case "$mode" in
            off) rm -f "$marker";;
            tcp|udp|all) printf '%s\n' "$mode" > "$marker";;
            *) fail "game off|tcp|udp|all";;
        esac
        "$SERVICE" restart 8>&-
        ;;
    *) fail "неизвестная команда: $1";;
esac

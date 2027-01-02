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
        lock_config
        [ -f "$ZAPRET_DIR/config.backup" ] || fail "нет config.backup"
        work=$(mktemp -d "$ZAPRET_DIR/.restore.XXXXXX")
        trap 'rm -rf "$work"' EXIT
        [ ! -f "$ZAPRET_DIR/config" ] || cp -p "$ZAPRET_DIR/config" "$work/original"
        cp -p "$ZAPRET_DIR/config.backup" "$work/config"
        cleanup_restore() {
            trap '' HUP INT TERM
            if restore_live_config "$work/original"; then
                rm -rf "$work"
            else
                echo "Ошибка отката, рабочая папка сохранена: $work" >&2
            fi
        }
        trap cleanup_restore EXIT
        trap 'exit 1' HUP INT TERM
        mv "$work/config" "$ZAPRET_DIR/config"
        restart_service || fail "не удалось запустить службу с резервной конфигурацией"
        trap 'rm -rf "$work"' EXIT
        ;;
    game)
        mode=${2:-}
        case "$mode" in
            off|tcp|udp|all) ;;
            *) fail "game off|tcp|udp|all";;
        esac
        lock_config
        marker=$ZAPRET_DIR/hostlists/.game_filter.enabled
        work=$(mktemp -d "$ZAPRET_DIR/.game.XXXXXX")
        trap 'rm -rf "$work"' EXIT
        [ ! -f "$marker" ] || cp -p "$marker" "$work/game.previous"
        cleanup_game() {
            restore_game_mode "$marker" "$work"
            restart_service || true
            rm -rf "$work"
        }
        trap cleanup_game EXIT
        trap 'exit 1' HUP INT TERM
        write_game_mode "$mode" "$marker" "$work"
        restart_service || fail 'не удалось применить GameFilter; возвращаем предыдущий режим'
        trap 'rm -rf "$work"' EXIT
        ;;
    *) fail "неизвестная команда: $1";;
esac

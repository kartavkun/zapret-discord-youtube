# Shared helpers for BusyBox ash. Source from an entry point.
PROJECT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
ZAPRET_DIR=${ZAPRET_DIR:-/opt/zapret2}
SERVICE=/etc/init.d/zapret2
ZAPRET_STATE=/var/run/zapret-configs
fail() { echo "Ошибка: $*" >&2; exit 1; }
require_router() {
    [ -f /etc/openwrt_release ] || fail "нужен OpenWrt"
    [ "$(id -u)" = 0 ] || fail "запустите от root"
}
fetch() {
    if command -v curl >/dev/null 2>&1; then
        curl -fL --retry 2 --connect-timeout 10 --max-time 60 -o "$2" "$1"
    elif command -v uclient-fetch >/dev/null 2>&1; then
        uclient-fetch -O "$2" "$1"
    elif command -v wget >/dev/null 2>&1; then
        wget -O "$2" "$1"
    else
        fail "установите wget и ca-bundle через opkg или apk"
    fi
}

# Use the firmware feeds; package dependencies supply TLS and compression support.
install_openwrt_packages() {
    if command -v apk >/dev/null 2>&1; then
        apk update || fail "не удалось обновить индексы apk"
        apk add "$@" || fail "не удалось установить зависимости"
    elif command -v opkg >/dev/null 2>&1; then
        opkg update || fail "не удалось обновить индексы opkg"
        opkg install "$@" || fail "не удалось установить зависимости"
    else
        fail "не найден пакетный менеджер OpenWrt (opkg/apk)"
    fi
}

prepare_downloads() {
    install_openwrt_packages ca-bundle curl
}

# The first line is written by install.sh. Unmanaged upstream configs may have a comment too.
current_strategy() {
    [ -f "$ZAPRET_DIR/config" ] || return 1
    selected=$(sed -n '1s/^# //p;1q' "$ZAPRET_DIR/config")
    case "$selected" in ''|*/*|config.base) return 1;; esac
    [ -f "$PROJECT_DIR/strategies/$selected" ] || return 1
    printf '%s\n' "$selected"
}

# Serialize settings changes from SSH and LuCI when flock is available.
lock_config() {
    if command -v flock >/dev/null 2>&1; then
        if [ "${ZAPRET_CONFIG_LOCKED:-}" != 1 ]; then
            (umask 077; mkdir -p "$ZAPRET_STATE")
            exec 8>"$ZAPRET_STATE/config.lock"
        fi
        flock -xn 8 || fail "подождите завершения другой операции zapret"
        export ZAPRET_CONFIG_LOCKED=1
    fi
    [ ! -f "$ZAPRET_STATE/scan/token" ] ||
        [ "${1:-}" = "$ZAPRET_STATE/scan" ] || fail 'дождитесь окончания перебора стратегий'
    recover_config
}

restart_service() {
    "$SERVICE" restart 8>&- && "$SERVICE" running 8>&-
}

restart_current_config() {
    if [ -f "$ZAPRET_DIR/config" ]; then
        restart_service
    else
        "$SERVICE" stop 8>&-
    fi
}

rollback_config_files() (
    failed=
    while IFS= read -r record; do
        path=${record#?}
        case "$record" in
            +*)
                previous=$1/previous/$path
                # An earlier recovery may already have moved this backup back.
                if [ -e "$previous" ] || [ -L "$previous" ]; then
                    mv -f "$previous" "$ZAPRET_DIR/$path" || failed=1
                fi;;
            -*) rm -f "$ZAPRET_DIR/$path" || failed=1;;
        esac
    done <"$1/changes"
    [ -z "$failed" ]
)

recover_config() {
    for interrupted in "$ZAPRET_DIR"/.configure.*; do
        [ -f "$interrupted/changes" ] || continue
        if [ ! -f "$interrupted/committed" ]; then
            if [ "${ZAPRET_CONFIG_LOCKED:-}" != 1 ]; then
                IFS= read -r owner <"$interrupted/owner" || fail "не удалось прочитать журнал: $interrupted"
                if kill -0 "$owner" 2>/dev/null; then
                    fail 'подождите завершения другой операции zapret'
                fi
            fi
            rollback_config_files "$interrupted" || fail "ошибка восстановления файлов: $interrupted"
            if [ -f "$interrupted/activate" ] && ! restart_current_config; then
                echo 'Файлы восстановлены, но перезапуск службы не удался.' >&2
            fi
            echo 'Восстановлены файлы после прерванной смены стратегии.' >&2
        fi
        rm -f "$interrupted/changes" && rm -rf "$interrupted" || fail "не удалось удалить журнал: $interrupted"
    done
    return 0
}

restore_live_config() {
    if [ -f "$1" ]; then
        mv "$1" "$ZAPRET_DIR/config" && restart_service
    else
        rm -f "$ZAPRET_DIR/config" && "$SERVICE" stop 8>&-
    fi
}

write_game_mode() {
    if [ "$1" = off ]; then
        rm -f "$2"
    else
        printf '%s\n' "$1" >"$3/game.next" && mv "$3/game.next" "$2"
    fi
}

restore_game_mode() {
    if [ -f "$2/game.previous" ]; then
        mv "$2/game.previous" "$1"
    else
        rm -f "$1"
    fi
}

strategy_fake_names() {
    grep -oE 'files/fake/[A-Za-z0-9_.-]+' "$@" | sed 's|.*/||' | sort -u
}

# Shared helpers for BusyBox ash. Source from an entry point.
PROJECT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
ZAPRET_DIR=${ZAPRET_DIR:-/opt/zapret2}
SERVICE=/etc/init.d/zapret2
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
    command -v flock >/dev/null 2>&1 || return 0
    exec 8>"$ZAPRET_DIR/.configure.lock"
    flock -xn 8 || fail "подождите завершения другой операции zapret"
}

strategy_fake_names() {
    grep -oE 'files/fake/[A-Za-z0-9_.-]+' "$@" | sed 's|.*/||' | sort -u
}

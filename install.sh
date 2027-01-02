#!/bin/sh
set -eu
. "$(dirname "$0")/openwrt/common.sh"
if [ "${1:-}" = --help ]; then
    echo 'Использование: sh install.sh [имя стратегии [off|tcp|udp|all [all|"IPv4 IPv4 ..."]] | --list | --check имя стратегии]'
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
[ "$#" -le 3 ] || fail 'проверьте аргументы через --help'
game=${2:-}
case "$game" in ''|off|tcp|udp|all) ;; *) fail 'игровой режим: off|tcp|udp|all';; esac
strategy=${1:-general}
case "$strategy" in ''|*/*|config.base) fail "укажите имя стратегии из --list";; esac
strategy_file=$PROJECT_DIR/strategies/$strategy
[ -f "$strategy_file" ] || fail "неизвестная стратегия: $strategy"
[ -x "$ZAPRET_DIR/nfq2/nfqws2" ] || fail 'сначала установите движок zapret2'
[ -n "$check" ] || [ -x "$SERVICE" ] || fail 'сначала выполните sh setup.sh'
if [ -n "${ZAPRET_TRIAL_DIR:-}" ]; then
    [ -z "$check" ] && [ "$#" -eq 1 ] && [ -d "$ZAPRET_TRIAL_DIR" ] || fail 'некорректный режим тестирования'
fi
lock_config "${ZAPRET_TRIAL_DIR:-}"
work=$(mktemp -d "$ZAPRET_DIR/.configure.XXXXXX")
marker=$ZAPRET_DIR/hostlists/.game_filter.enabled
publish_file() {
    relative_path=$2
    live_path=$ZAPRET_DIR/$relative_path
    previous_path=$work/previous/$relative_path
    record=-
    [ ! -d "$live_path" ] || fail "ожидался файл: $live_path"
    if [ -e "$live_path" ] || [ -L "$live_path" ]; then
        (umask 077; mkdir -p "$(dirname "$previous_path")")
        cp -pP "$live_path" "$previous_path"
        record=+
    fi
    printf '%s%s\n' "$record" "$relative_path" >>"$work/changes"
    if [ -n "$1" ]; then
        mv -f "$1" "$live_path"
    else
        rm -f "$live_path"
    fi
}
cleanup() {
    trap '' HUP INT TERM
    if [ -f "$work/changes" ] && [ ! -f "$work/committed" ]; then
        if ! rollback_config_files "$work"; then
            echo "Ошибка отката, рабочая папка сохранена: $work" >&2
            return
        fi
        if [ -f "$work/activate" ] && ! restart_current_config; then
            echo 'Файлы восстановлены, но перезапуск службы не удался.' >&2
        fi
    fi
    rm -f "$work/changes"
    rm -rf "$work"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
printf '%s\n' "$$" >"$work/owner"
# Let zapret2 detect the backend on older OpenWrt releases.
firewall=
if command -v fw4 >/dev/null 2>&1; then
    firewall=nftables
fi
# Preserve local network settings separately from the selected strategy.
router=$ZAPRET_DIR/config.router
if [ "$#" -eq 3 ]; then
    # config.router is sourced as root. Only allow literal addresses before writing shell code.
    case "$3" in
        all) requested=;;
        ''|*[!0-9.\ ]*) fail 'Укажите IPv4-адреса через пробел.';;
        *) requested=$3;;
    esac
    [ ! -L "$router" ] || fail 'Измените список устройств вручную в config.router по символьной ссылке.'
    if [ -f "$router" ]; then
        awk '!/^ZAPRET_CLIENTS="[0-9. ]*"$/' "$router" >"$work/config.router"
    fi
    router=$work/config.router
    printf 'ZAPRET_CLIENTS="%s"\n' "$requested" >>"$router"
    chmod 600 "$router"
fi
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
    [ ! -f "$router" ] || cat "$router"
} > "$work/config"
chmod 600 "$work/config"
sh -n "$work/config"
# Keep candidate assets off the live paths until nfqws2 accepts the config.
asset_base=$ZAPRET_DIR
if [ -z "${ZAPRET_TRIAL_DIR:-}" ]; then
    asset_base=$work/assets
    chmod 711 "$work"
    (umask 022; mkdir -p "$asset_base/hostlists" "$asset_base/lua" "$asset_base/files")
    for file in "$PROJECT_DIR"/hostlists/*.txt; do
        name=${file##*/}
        case "$name" in
            *-user.txt)
                if [ -e "$ZAPRET_DIR/hostlists/$name" ]; then
                    ln -s "$ZAPRET_DIR/hostlists/$name" "$asset_base/hostlists/$name"
                    continue
                fi;;
        esac
        cp "$file" "$asset_base/hostlists/$name"
        chmod 644 "$asset_base/hostlists/$name"
    done
    if [ -f "$ZAPRET_DIR/.wsuser" ]; then
        ln -s "$ZAPRET_DIR/.wsuser" "$asset_base/.wsuser"
    else
        printf '%s\n' daemon >"$asset_base/.wsuser"
    fi
    for setting in "$marker" "$ZAPRET_DIR/hostlists/.youtube_ws.enabled"; do
        [ ! -f "$setting" ] || cp -p "$setting" "$asset_base/hostlists/"
    done
    [ -z "$game" ] || write_game_mode "$game" "$asset_base/hostlists/${marker##*/}" "$work"
    for name in quic-upgrade.lua wssize-compensate.lua wssize-retry.lua; do
        cp "$PROJECT_DIR/lua/$name" "$asset_base/lua/$name"
        chmod 644 "$asset_base/lua/$name"
    done
fi
fake_names=$(strategy_fake_names "$strategy_file")
(umask 022; mkdir -p "$work/fake")
for name in $fake_names; do
    file=$ZAPRET_DIR/files/fake/$name
    if [ -s "$file" ]; then
        ln -s "$file" "$work/fake/$name"
    else
        fetch "https://raw.githubusercontent.com/Flowseal/zapret-discord-youtube/main/bin/$name" "$work/fake/$name"
        [ -s "$work/fake/$name" ] || fail "пустой файл $name"
        chmod 644 "$work/fake/$name"
    fi
done
publish_fakes() {
    (umask 022; mkdir -p "$ZAPRET_DIR/files/fake")
    for name in $fake_names; do
        [ -L "$work/fake/$name" ] || publish_file "$work/fake/$name" "files/fake/$name"
    done
}
if [ "$asset_base" != "$ZAPRET_DIR" ]; then
    ln -s "$work/fake" "$asset_base/files/fake"
    # Keep extra files referenced by local router settings visible during validation.
    for file in "$ZAPRET_DIR"/* "$ZAPRET_DIR"/hostlists/* "$ZAPRET_DIR"/lua/* "$ZAPRET_DIR"/files/* "$ZAPRET_DIR"/files/fake/*; do
        relative=${file#"$ZAPRET_DIR/"}
        [ ! -e "$file" ] || [ -e "$asset_base/$relative" ] || ln -s "$file" "$asset_base/$relative"
    done
else
    # Trial configs run against the installed tree.
    publish_fakes
fi
# Evaluate in a subshell; do not pollute installation variables with the config.
(
    ZAPRET_BASE=$asset_base
    . "$work/config"
    [ -n "${NFQWS2_OPT:-}" ] || fail 'NFQWS2_OPT пуст'
    if [ -n "${ZAPRET_CLIENTS:-}" ]; then
        [ "${FWTYPE:-}" = nftables ] && [ "${DISABLE_IPV4:-}" != 1 ] &&
            [ -z "${POSTNAT_ALL:-}" ] && grep -q '[$]FW_EXTRA_PRE' "$ZAPRET_DIR/common/nft.sh" ||
            fail 'ZAPRET_CLIENTS требует zapret2 с FW_EXTRA_PRE, nftables и IPv4 без POSTNAT_ALL'
        clients=$(printf '%s\n' "$ZAPRET_CLIENTS" | awk '{
            for (i = 1; i <= NF; i++) {
                if (split($i, octet, "[.]") != 4) exit 1
                for (j = 1; j <= 4; j++)
                    if (octet[j] !~ /^(0|[1-9][0-9]?[0-9]?)$/ || octet[j]+0 > 255) exit 1
                if (!seen[$i]++) list = list (length(list) ? ", " : "") $i
            }
        } END { if (!length(list)) exit 1; print list }') ||
            fail 'ZAPRET_CLIENTS должен содержать IPv4-адреса через пробел'
        # Conntrack retains the initiating LAN address after NAT and on replies.
        filter="ct original ip saddr { $clients }"
        nft --check "add table inet z2_check_$$; add chain inet z2_check_$$ clients; add rule inet z2_check_$$ clients $filter counter" ||
            fail 'nftables отклонил фильтр ZAPRET_CLIENTS'
        printf '\n# ZAPRET_CLIENTS %s\nDISABLE_IPV6=1\nFW_EXTRA_PRE="%s ${FW_EXTRA_PRE:-}"\n' "$clients" "$filter" >>"$work/config" ||
            fail 'не удалось сохранить фильтр устройств'
    fi
    set -f
    # Match the Lua initialization and queue used by the upstream OpenWrt service.
    "$ZAPRET_DIR/nfq2/nfqws2" --dry-run --qnum="${QNUM:-300}" --user="$WS_USER" --fwmark="$DESYNC_MARK" \
        --lua-init=@"$ZAPRET_DIR/lua/zapret-lib.lua" \
        --lua-init=@"$ZAPRET_DIR/lua/zapret-antidpi.lua" \
        --lua-init=@"$ZAPRET_DIR/lua/zapret-auto.lua" $NFQWS2_OPT 8>&-
) || fail 'проверка конфигурации не пройдена, прежний config сохранён'
[ -z "$check" ] || exit 0
if [ -n "${ZAPRET_TRIAL_DIR:-}" ]; then
    # OpenWrt's upstream service sources ZAPRET_CONFIG for this restart only.
    trial_config=$ZAPRET_TRIAL_DIR/config
    cp "$work/config" "$trial_config"
    : >>"$work/changes"
    : >"$work/activate"
    ZAPRET_CONFIG="$trial_config" restart_service || fail 'не удалось запустить тестовую стратегию'
    : >"$work/committed"
    echo "Запущена тестовая стратегия: $strategy"
    exit 0
fi
cp "$PROJECT_DIR/openwrt/custom.d/50-wssize.sh" "$work/50-wssize.sh"
chmod 644 "$work/50-wssize.sh"
(umask 022; mkdir -p "$ZAPRET_DIR/hostlists" "$ZAPRET_DIR/init.d/openwrt/custom.d")
for file in "$asset_base"/hostlists/*.txt "$asset_base"/lua/*.lua "$asset_base/.wsuser"; do
    [ -L "$file" ] || publish_file "$file" "${file#"$asset_base/"}"
done
publish_fakes
publish_file "$work/50-wssize.sh" init.d/openwrt/custom.d/50-wssize.sh
if [ -n "$game" ]; then
    if [ "$game" = off ]; then
        publish_file '' "hostlists/${marker##*/}"
    else
        publish_file "$asset_base/hostlists/${marker##*/}" "hostlists/${marker##*/}"
    fi
fi
[ ! -f "$ZAPRET_DIR/config" ] || cp -p "$ZAPRET_DIR/config" "$work/config.backup"
: >"$work/activate"
[ "$#" -ne 3 ] || publish_file "$work/config.router" config.router
publish_file "$work/config" config
restart_service || fail "не удалось применить настройки zapret; возвращаем предыдущую конфигурацию"
if [ -f "$work/config.backup" ]; then
    publish_file "$work/config.backup" config.backup
fi
: >"$work/committed"
echo "Применена стратегия: $strategy"

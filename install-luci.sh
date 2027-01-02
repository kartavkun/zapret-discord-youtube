#!/bin/sh
set -eu
. "$(dirname "$0")/openwrt/common.sh"
require_router

name=zapret-configs
menu=/usr/share/luci/menu.d/luci-app-$name.json
acl=/usr/share/rpcd/acl.d/luci-app-$name.json
plugin=/usr/libexec/rpcd/$name
view=/www/luci-static/resources/view/$name.js
pointer=/etc/zapret-configs-project

case "${1:-}" in
    --remove)
        lock_config
        rm -f "$menu" "$acl" "$plugin" "$view" "$pointer" /tmp/luci-indexcache
        [ ! -x /etc/init.d/rpcd ] || /etc/init.d/rpcd restart 8>&-
        echo 'Приложение Zapret удалено из LuCI.'
        exit 0;;
    '') ;;
    *) fail 'использование: sh install-luci.sh [--remove]';;
esac

[ -d /usr/share/luci/menu.d ] && [ -x /etc/init.d/rpcd ] || fail 'сначала установите LuCI'
[ -x "$SERVICE" ] && [ -x "$ZAPRET_DIR/nfq2/nfqws2" ] || fail 'сначала выполните sh setup.sh'
if ! command -v flock >/dev/null 2>&1; then
    install_openwrt_packages flock 8>&-
fi
lock_config
[ -r /usr/share/libubox/jshn.sh ] || fail 'не найдена библиотека jshn'
assets=$PROJECT_DIR/openwrt/luci/root
for path in "$menu" "$acl" "$plugin" "$view"; do
    [ -f "$assets$path" ] || fail "в проекте отсутствует $path"
done

work=$(mktemp -d /etc/.zapret-luci.XXXXXX)
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
printf '%s\n' "$PROJECT_DIR" >"$work/project"
chmod 600 "$work/project"
mv "$work/project" "$pointer"

for path in "$plugin" "$acl" "$view" "$menu"; do
    mkdir -p "${path%/*}"
    cp "$assets$path" "$path"
    chmod 644 "$path"
    [ "$path" != "$plugin" ] || chmod 755 "$path"
done
rm -f /tmp/luci-indexcache
/etc/init.d/rpcd restart 8>&-
attempt=0
until ubus -t 1 list "$name" >/dev/null 2>&1; do
    attempt=$((attempt + 1))
    [ "$attempt" -lt 5 ] || fail "rpcd не зарегистрировал приложение Zapret"
    sleep 1
done
echo 'Готово. Откройте «Службы → Zapret» в LuCI.'

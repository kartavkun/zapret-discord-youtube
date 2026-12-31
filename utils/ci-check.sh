#!/bin/bash
# проверки перед релизом и в CI. $1 = имя архива без .tar.gz
set -euo pipefail

cd "$(dirname "$0")/.."
name="${1:-zapret-discord-youtube-ci}"

bash -n install.sh
bash -n utils-zapret.sh
bash -n module/fixfilecontext.sh
bash -n openwrt/custom.d/50-wssize.sh

lua_check=""
for candidate in luac5.4 luac; do
  command -v "$candidate" >/dev/null 2>&1 && { lua_check="$candidate"; break; }
done
[ -n "$lua_check" ] || { echo "нет luac5.4/luac, проверка lua пропущена"; lua_check=""; }
[ -z "$lua_check" ] || "$lua_check" -p utils/test-zapret.lua

test -x install.sh
test -f strategies/config.base
grep -q '^#NFQWS2_OPT=$' strategies/config.base

if grep -rIl $'\r' install.sh utils-zapret.sh strategies; then
  echo "CRLF в файлах выше, git должен хранить LF"
  exit 1
fi

# OpenWrt derives the download list directly from every profile.
expected_fakes=$(grep -ho 'files/fake/[^"]*' strategies/* | sed 's|files/fake/||' | sort -u)
actual_fakes=$(sh -c '. ./openwrt/common.sh; strategy_fake_names "$@"' check strategies/general*)
test "$expected_fakes" = "$actual_fakes"
for test in tests/openwrt-*.py; do python3 "$test"; done
node --test tests/openwrt-luci-strategy.cjs

# blob/seqovl_pattern/pattern должны быть объявлены в том же профиле
for cfg in strategies/general*; do
  declared=$(grep -oE -- '--blob=[A-Za-z0-9_]+:' "$cfg" | cut -d= -f2 | tr -d ':')
  for blob in $(grep -hoE '(blob|seqovl_pattern|pattern)=[A-Za-z0-9_]+' "$cfg" | cut -d= -f2 | sort -u); do
    case "$blob" in
      0x*|fake_default_tls|fake_default_http|fake_default_quic|live_tls) continue ;;
    esac
    grep -qE -- "--lua-init=$blob=" "$cfg" && continue
    echo "$declared" | grep -qx "$blob" || { echo "не объявлен $blob в $cfg"; exit 1; }
  done
done

# архив: состав и отсутствие служебного
git archive --format=tar.gz --prefix="$name/" -o "$name.tar.gz" HEAD
listing=$(tar tzf "$name.tar.gz")
echo "$listing"

for bad in .gitignore .gitattributes utils/ci-check.sh; do
  if echo "$listing" | grep -qx "$name/$bad"; then
    echo "лишнее в архиве: $bad"
    exit 1
  fi
done
if echo "$listing" | grep -q "^$name/\.github/"; then
  echo "лишнее в архиве: .github"
  exit 1
fi

for good in install.sh utils-zapret.sh VERSION README.md LICENSE.txt strategies/config.base \
            lua/quic-upgrade.lua lua/wssize-compensate.lua lua/wssize-retry.lua hostlists/list-general.txt \
            module/zapret.service utils/test-zapret.lua bootstrap.sh setup.sh install-luci.sh \
            openwrt/test-strategies.sh openwrt/luci/root/usr/libexec/rpcd/zapret-configs; do
  echo "$listing" | grep -qx "$name/$good" || { echo "нет в архиве: $good"; exit 1; }
done
if [ "$(echo "$listing" | grep -c "^$name/strategies/")" -lt 25 ]; then
  echo "в архиве меньше 25 файлов стратегий"
  exit 1
fi

sha256sum "$name.tar.gz" > "$name.tar.gz.sha256"
cat "$name.tar.gz.sha256"

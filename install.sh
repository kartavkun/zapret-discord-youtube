#!/bin/bash
# ставит zapret2 в ~/zapret: движок, профиль и служба
# запуск: ./install.sh [--allow-root] или bash <(wget -qO- .../install.sh)
# повторный запуск меняет только профиль, движок и фейки не качает

ALLOW_ROOT=0
for arg in "$@"; do
  [ "$arg" = "--allow-root" ] && ALLOW_ROOT=1
done

REPO_URL="${REPO_URL:-https://github.com/kartavkun/zapret-discord-youtube.git}"
# движок и списки, правятся без root
ZAPRET_DIR="${ZAPRET_DIR:-$HOME/zapret}"
# движок в подпапке, чтобы config/hostlists/скрипты не мешались с его файлами
ENGINE_DIR="$ZAPRET_DIR/zapret2"
# репа со скриптами и стратегиями
REPO_DIR="$ZAPRET_DIR"

# фейки лежат в репе Flowseal, отдельным пакетом их не собрать
FLOWSEAL_BIN_URL="https://github.com/Flowseal/zapret-discord-youtube/raw/refs/heads/main/bin"

# dinit-юниты для Chimera берём из форка по пину: поднял коммит - обнови хэши ниже
DINIT_COMMIT="f4434adba1a6adb53452fd389605bcdfb496f594"
DINIT_BASE_URLS=(
  "https://raw.githubusercontent.com/Lintech-1/zapret2/$DINIT_COMMIT/init.d/dinit"
  "https://codeberg.org/Lintech/zapret2/raw/commit/$DINIT_COMMIT/init.d/dinit"
)

TMP_DIR=$(mktemp -d "${TMPDIR:-/tmp}/zapret2-install.XXXXXX") || exit 1
trap 'rm -rf "$TMP_DIR"' EXIT

# первый запуск = движка не было, только тогда спрашиваем про alias
FIRST_INSTALL=0
# профиль реально применили, а не вышли из меню
INSTALL_DONE=0

detect_privilege_escalation() {
  if [ -f /etc/os-release ] && grep -qi "secureblue" /etc/os-release && command -v run0 &>/dev/null; then
    echo "run0"
  elif command -v doas &>/dev/null; then
    echo "doas"
  elif command -v sudo-rs &>/dev/null; then
    echo "sudo-rs"
  elif command -v sudo &>/dev/null; then
    echo "sudo"
  elif command -v run0 &>/dev/null; then
    echo "run0"
  else
    echo ""
  fi
}

# нужен настоящий tty для меню и ввода пароля
if [ ! -t 0 ] || [ ! -t 1 ]; then
  if [ -e /dev/tty ]; then
    exec </dev/tty >/dev/tty 2>&1
  else
    echo "Нет tty, установщик интерактивный."
    exit 1
  fi
fi

if [ "$(id -u)" -eq 0 ]; then
  echo
  echo "ВНИМАНИЕ: установка от root не рекомендуется и не тестировалась."
  echo "Файлы будут лежать в $ZAPRET_DIR, служба запустится от root."
  echo "Если что-то сломается из-за прав, SELinux, обновлений или самой службы,"
  echo "это остаётся на вас."
  if [ "$ALLOW_ROOT" -ne 1 ]; then
    echo "Если всё равно нужно, добавьте флаг --allow-root при запуске установщика."
    exit 1
  fi
  ELEVATE_CMD=""
  echo
else
  ELEVATE_CMD=$(detect_privilege_escalation)
  if [ -z "$ELEVATE_CMD" ]; then
    echo "Не найдены sudo, sudo-rs, doas или run0. Без них службу не поднять."
    exit 1
  fi
fi

choose_gentoo_emerge_mode() {
  if [ -n "$GENTOO_EMERGE_MODE" ]; then
    return 0
  fi

  while true; do
    echo "Обнаружен Portage/emerge. Выберите способ установки пакетов:"
    echo "1. Сборка из исходников (обычный Gentoo способ)"
    echo "2. Бинарные пакеты через --getbinpkg (если доступны)"
    read -rp "Введите номер [1/2]: " emerge_choice

    case "$emerge_choice" in
      1)
        GENTOO_EMERGE_MODE="source"
        export GENTOO_EMERGE_MODE
        break ;;
      2)
        GENTOO_EMERGE_MODE="binary"
        export GENTOO_EMERGE_MODE
        break ;;
      *)
        echo "Неверный выбор. Введите 1 или 2." ;;
    esac
  done
}

emerge_install() {
  choose_gentoo_emerge_mode

  if [ "$GENTOO_EMERGE_MODE" = "binary" ]; then
    $ELEVATE_CMD emerge --ask=n --getbinpkg --noreplace --oneshot "$@"
  else
    $ELEVATE_CMD emerge --ask=n --noreplace --oneshot "$@"
  fi
}

install_packages() {
  local pm="$1"
  shift

  case "$pm" in
    epm)
      $ELEVATE_CMD epm -i "$@" ;;
    apt)
      $ELEVATE_CMD apt update && $ELEVATE_CMD apt install -y --no-install-recommends "$@" ;;
    apt-get)
      # в ALT apt-rpm не знает --no-install-recommends
      if [ -f /etc/altlinux-release ]; then
        $ELEVATE_CMD apt-get update && $ELEVATE_CMD apt-get install -y "$@"
      else
        $ELEVATE_CMD apt-get update && $ELEVATE_CMD apt-get install -y --no-install-recommends "$@"
      fi ;;
    nala)
      $ELEVATE_CMD nala update && $ELEVATE_CMD nala install -y "$@" ;;
    yum)
      $ELEVATE_CMD yum install -y "$@" ;;
    dnf)
      $ELEVATE_CMD dnf install -y "$@" ;;
    pacman)
      $ELEVATE_CMD pacman -Sy --noconfirm "$@" ;;
    zypper)
      $ELEVATE_CMD zypper install -y "$@" ;;
    xbps-install)
      $ELEVATE_CMD xbps-install -Sy "$@" ;;
    slapt-get)
      $ELEVATE_CMD slapt-get -i --no-prompt "$@" ;;
    apk)
      $ELEVATE_CMD apk add "$@" ;;
    emerge)
      # на Gentoo пакеты зовутся иначе, сюда попадают только wget/git
      emerge_install net-misc/wget dev-vcs/git ;;
    eopkg)
      $ELEVATE_CMD eopkg update-repo && $ELEVATE_CMD eopkg install "$@" ;;
    rpm-ostree)
      echo "ВНИМАНИЕ: rpm-ostree требует перезагрузку после установки пакетов."
      $ELEVATE_CMD rpm-ostree install "$@"
      echo "Перезагрузитесь и запустите install.sh снова."
      exit 0 ;;
    *)
      echo "Неизвестный пакетный менеджер: $pm"
      return 1 ;;
  esac
}

detect_pm() {
  local managers=(nala epm apt apt-get rpm-ostree yum dnf pacman zypper xbps-install slapt-get apk emerge eopkg)
  local candidate

  for candidate in "${managers[@]}"; do
    command -v "$candidate" &>/dev/null && { echo "$candidate"; return 0; }
  done

  return 1
}

# wget или curl, что найдётся. один хелпер чтобы не плодить ветки по всему скрипту
fetch() {
  # $1 = url, $2 = файл или "-" для stdout
  if command -v wget &>/dev/null; then
    if [ "$2" = "-" ]; then wget -qO- "$1"; else wget -qO "$2" "$1"; fi
  elif command -v curl &>/dev/null; then
    if [ "$2" = "-" ]; then curl -fsSL "$1"; else curl -fsSL -o "$2" "$1"; fi
  else
    return 1
  fi
}

# wget/curl нужны для движка и фейков, релизному архиву git не требуется
ensure_fetch_tools() {
  if command -v wget &>/dev/null || command -v curl &>/dev/null; then
    return 0
  fi

  local pm
  if ! pm=$(detect_pm); then
    echo "Не нашёл пакетный менеджер. Поставьте wget (или curl) вручную."
    exit 1
  fi

  echo "Ставлю wget через $pm..."
  install_packages "$pm" wget
}

# git нужен только чтобы клонировать репу, при распакованном архиве не нужен
ensure_git() {
  command -v git &>/dev/null && return 0

  local pm
  if ! pm=$(detect_pm); then
    echo "Не нашёл пакетный менеджер. Поставьте git вручную."
    exit 1
  fi

  echo "Ставлю git через $pm..."
  install_packages "$pm" git
}

# firewall tools по FWTYPE из конфига, по умолчанию nftables
ensure_fw_tools() {
  local pm fwtype=nftables
  # у обычного пользователя в PATH может не быть sbin (ALT)
  PATH="$PATH:/usr/sbin:/sbin"

  # FWTYPE выбирается в параметрах после профиля, до установки службы
  if [ -f "$ZAPRET_DIR/config" ]; then
    fwtype=$(sed -n 's/^FWTYPE=//p' "$ZAPRET_DIR/config" | tail -n 1)
  fi
  [ -n "$fwtype" ] || fwtype=nftables

  if [ "$fwtype" = "nftables" ]; then
    command -v nft &>/dev/null && return 0

    if is_gentoo_linux && command -v emerge &>/dev/null; then
      emerge_install net-firewall/nftables
      return
    fi

    if ! pm=$(detect_pm); then
      echo "Не нашёл пакетный менеджер. Поставьте nftables вручную."
      return 1
    fi
    echo "Ставлю nftables через $pm..."
    install_packages "$pm" nftables || {
      echo "Не удалось поставить nftables."
      return 1
    }
    return
  fi

  command -v iptables &>/dev/null && command -v ipset &>/dev/null && return 0

  if is_gentoo_linux && command -v emerge &>/dev/null; then
    local packages=()
    command -v iptables >/dev/null 2>&1 || packages+=("net-firewall/iptables")
    command -v ipset >/dev/null 2>&1 || packages+=("net-firewall/ipset")
    [ ${#packages[@]} -gt 0 ] || return 0
    echo "Для работы zapret на Gentoo нужны iptables и ipset."
    emerge_install "${packages[@]}"
    return
  fi

  # ipset на Chimera лежит в user репозитории, нужен только для iptables
  prepare_chimera_linux

  if ! pm=$(detect_pm); then
    echo "Не нашёл пакетный менеджер. Поставьте iptables и ipset вручную."
    return 1
  fi

  echo "Ставлю iptables и ipset через $pm..."
  install_packages "$pm" iptables ipset || {
    echo "Не удалось поставить iptables/ipset."
    return 1
  }
}

# проверка на активный SELinux, getenforce есть не везде
is_selinux_active() {
  if command -v getenforce &>/dev/null; then
    mode=$(getenforce 2>/dev/null)
    [[ "$mode" == "Enforcing" || "$mode" == "Permissive" ]]
    return
  fi

  if [ -d /sys/fs/selinux ] && [ -e /sys/fs/selinux/enforce ]; then
    # selinuxfs бывает смонтирован и при выключенном SELinux, тогда attr/current = kernel
    local cur
    cur=$(tr -d '\0' < /proc/self/attr/current 2>/dev/null)
    [ -n "$cur" ] && [ "$cur" != "kernel" ]
    return
  fi

  return 1
}

is_chimera_linux() {
  [ -f "/etc/os-release" ] && grep -Eq '^ID="?chimera"?$' /etc/os-release
}

is_gentoo_linux() {
  [ -f "/etc/os-release" ] && grep -Eq '^ID="?gentoo"?$' /etc/os-release
}

ensure_tcp_timestamps() {
  local current
  current=$(cat /proc/sys/net/ipv4/tcp_timestamps 2>/dev/null)
  if [ "$current" != "0" ]; then
    return 0
  fi
  echo "tcp_timestamps выключены, включаю для стратегий zapret..."
  # ALT применяет /etc/net/sysctl.conf после systemd-sysctl и перебивает sysctl.d
  $ELEVATE_CMD sh -c '
    echo "net.ipv4.tcp_timestamps = 1" > /etc/sysctl.d/90-zapret-tcp-timestamps.conf
    if [ -f /etc/net/sysctl.conf ]; then
      sed -i "s/^net\.ipv4\.tcp_timestamps[[:space:]]*=.*/net.ipv4.tcp_timestamps = 1/" /etc/net/sysctl.conf
      grep -q "^net\.ipv4\.tcp_timestamps[[:space:]]*=" /etc/net/sysctl.conf || echo "net.ipv4.tcp_timestamps = 1" >> /etc/net/sysctl.conf
    fi
    echo 1 > /proc/sys/net/ipv4/tcp_timestamps
  ' || echo "Не удалось включить tcp_timestamps, стратегии с tcp_ts могут не работать"
}

prepare_chimera_linux() {
  is_chimera_linux || return 0
  command -v apk >/dev/null 2>&1 || return 0
  command -v ipset >/dev/null 2>&1 && return 0

  echo "Обнаружен Chimera Linux. Подключение user репозитория для ipset..."
  if ! apk info -e chimera-repo-user >/dev/null 2>&1; then
    $ELEVATE_CMD apk add chimera-repo-user
  fi
  $ELEVATE_CMD apk update
}

# --- репа со скриптами и стратегиями ---

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# код порта кладём рядом с данными: ~/zapret/install.sh, strategies и т.д.
sync_port() {
  local src="$1"
  local item

  [ "$src" = "$ZAPRET_DIR" ] && return 0

  echo "Раскладываю скрипты в $ZAPRET_DIR..."
  mkdir -p "$ZAPRET_DIR"
  rm -rf "$ZAPRET_DIR/strategies" "$ZAPRET_DIR/utils" "$ZAPRET_DIR/module" "$ZAPRET_DIR/nixos"
  for item in install.sh utils-zapret.sh VERSION strategies module utils lua flake.nix flake.lock nixos openwrt; do
    [ -e "$src/$item" ] || continue
    cp -a "$src/$item" "$ZAPRET_DIR/"
  done

  # списки по умолчанию не затирают пользовательские
  mkdir -p "$ZAPRET_DIR/hostlists"
  cp -rn "$src/hostlists/." "$ZAPRET_DIR/hostlists/"
}

# папка могла остаться от установки через sudo: возвращаем владельца, иначе
# sync_port и write_config падают на config.bak/config.tmp
ensure_owner() {
  [ -d "$ZAPRET_DIR" ] || return 0
  [ -w "$ZAPRET_DIR" ] && return 0

  echo "Возвращаю владельца $ZAPRET_DIR пользователю $(id -un)..."
  if ! $ELEVATE_CMD chown -R "$(id -u):$(id -g)" "$ZAPRET_DIR"; then
    echo "Не удалось. Исправьте вручную: sudo chown -R $(id -un):$(id -gn) $ZAPRET_DIR"
    exit 1
  fi

  # chown не добавляет запись, если папка была 555 или на read-only монтировании
  $ELEVATE_CMD chmod -R u+rwX "$ZAPRET_DIR" 2>/dev/null || true
  if [ ! -w "$ZAPRET_DIR" ]; then
    echo "Папка всё ещё не пишется: $ZAPRET_DIR"
    echo "Проверьте монтирование или права: sudo chmod -R u+rwX $ZAPRET_DIR"
    exit 1
  fi
}

# при `bash <(wget -qO- ...)` рядом скрипта нет, качаем репу во временную папку
ensure_repo() {
  local src

  if [ -f "$SCRIPT_DIR/strategies/config.base" ]; then
    src="$SCRIPT_DIR"
  else
    ensure_git
    src="$TMP_DIR/port"
    echo "Клонирование репозитория..."
    if ! git clone --depth 1 "$REPO_URL" "$src"; then
      echo "Не удалось клонировать $REPO_URL"
      exit 1
    fi
  fi

  sync_port "$src"
  REPO_DIR="$ZAPRET_DIR"
}

# --- движок ---

ensure_engine() {
  if [ -x "$ENGINE_DIR/init.d/sysv/zapret2" ] && [ -x "$ENGINE_DIR/nfq2/nfqws2" ]; then
    echo "Движок уже стоит: $ENGINE_DIR"
    return 0
  fi

  FIRST_INSTALL=1
  ensure_fetch_tools

  # старая раскладка: движок лежал прямо в ~/zapret, переносим файлы в подпапку
  if [ -x "$ZAPRET_DIR/nfq2/nfqws2" ]; then
    echo "Переношу движок в $ENGINE_DIR..."
    mkdir -p "$ENGINE_DIR"
    local entry
    for entry in binaries blockcheck2.d blockcheck2.sh common config.default docs files \
                 init.d install_bin.sh install_easy.sh install_prereq.sh ip2net ipset \
                 lua Makefile mdig nfq2 uninstall_easy.sh; do
      [ -e "$ZAPRET_DIR/$entry" ] && mv "$ZAPRET_DIR/$entry" "$ENGINE_DIR/"
    done
  else
    echo "Определение последней версии zapret2..."
    # api может вернуть JSON в одну строку, поэтому берём именно тег после "tag_name"
    ZAPRET_VERSION=$(fetch "https://api.github.com/repos/bol-van/zapret2/releases/latest" - |
      grep '"tag_name"' |
      sed -E 's/.*"tag_name"[[:space:]]*:[[:space:]]*"([^"]+)".*/\1/' |
      head -n 1)
    case "$ZAPRET_VERSION" in
      v[0-9]*) ;;
      *) ZAPRET_VERSION="" ;;
    esac

    if [ -z "$ZAPRET_VERSION" ]; then
      echo "GitHub API молчит, смотрю теги через git..."
      ZAPRET_VERSION=$(git ls-remote --tags https://github.com/bol-van/zapret2.git |
                      grep -v '\^{}' |
                      awk -F/ '{print $NF}' |
                      sort -V |
                      tail -n 1)
      if [ -z "$ZAPRET_VERSION" ]; then
        echo "Не удалось определить версию zapret2."
        exit 1
      fi
    fi

    echo "Последняя версия zapret2: $ZAPRET_VERSION"

    ARCHIVE="zapret2-$ZAPRET_VERSION.tar.gz"
    if ! fetch "https://github.com/bol-van/zapret2/releases/download/$ZAPRET_VERSION/$ARCHIVE" "$TMP_DIR/$ARCHIVE"; then
      echo "Не удалось скачать $ARCHIVE"
      exit 1
    fi

    if ! tar -xf "$TMP_DIR/$ARCHIVE" -C "$TMP_DIR"; then
      echo "Не удалось распаковать $ARCHIVE"
      exit 1
    fi

    ZAPRET_EXTRACT_DIR=$(find "$TMP_DIR" -mindepth 1 -maxdepth 1 -type d -name 'zapret2-*' | head -n 1)
    if [ -z "$ZAPRET_EXTRACT_DIR" ] || [ ! -x "$ZAPRET_EXTRACT_DIR/init.d/sysv/zapret2" ]; then
      echo "В архиве нет zapret2 (init.d/sysv/zapret2)."
      exit 1
    fi

    echo "Установка zapret2 в $ENGINE_DIR..."
    mv "$ZAPRET_EXTRACT_DIR" "$ENGINE_DIR" || exit 1
  fi

  # symlink на бинарник под нашу архитектуру, nfqws2 живёт в nfq2/
  if ! ZAPRET_BASE="$ENGINE_DIR" sh "$ENGINE_DIR/install_bin.sh"; then
    echo "Не удалось подобрать бинарники zapret2."
    exit 1
  fi
}

# демон работает под владельцем установки, иначе после dropcaps не прочтёт ~/zapret
ensure_wsuser() {
  [ -d "$ZAPRET_DIR" ] || return 0
  if ! printf '%s\n' "$(id -un)" > "$ZAPRET_DIR/.wsuser"; then
    echo "Не удалось записать $ZAPRET_DIR/.wsuser"
    exit 1
  fi
}

# движок ищет config/hostlists/.wsuser рядом с собой, а они наши общие
ensure_links() {
  ln -sfn ../config "$ENGINE_DIR/config"
  ln -sfn ../hostlists "$ENGINE_DIR/hostlists"
  ln -sfn ../.wsuser "$ENGINE_DIR/.wsuser"
}

# quic-upgrade.lua нужен ALT13 и FAKE TLS AUTO ALT3/ALT4, движок его не содержит
ensure_lua() {
  [ -d "$ENGINE_DIR/lua" ] || return 0
  # профили с quic_upgrade и wssize_compensate ссылаются на эти файлы, движок их не содержит
  local name
  for name in quic-upgrade.lua wssize-compensate.lua wssize-retry.lua; do
    if ! cp -f "$REPO_DIR/lua/$name" "$ENGINE_DIR/lua/$name"; then
      echo "Не удалось скопировать lua/$name"
      exit 1
    fi
  done
}

# хук для WS, работает в nftables и iptables; при выключенном WS сам молчит
ensure_ws_hook() {
  local src="$REPO_DIR/openwrt/custom.d/50-wssize.sh"
  local dst="$ENGINE_DIR/init.d/sysv/custom.d/50-wssize.sh"
  [ -f "$src" ] && [ -d "$(dirname "$dst")" ] || return 0
  if ! cp -f "$src" "$dst"; then
    echo "Не удалось скопировать 50-wssize.sh в sysv/custom.d"
    exit 1
  fi
}

ensure_fakes() {
  local fake_dir="$ENGINE_DIR/files/fake"
  # весь набор Flowseal: utils-zapret умеет подменять активные фейки любым из них
  # shortcut: список захардкожен, новые файлы у Flowseal добавлять сюда руками
  local binaries=(
    "ACTIVE_DISCORD_UDP.bin"
    "ACTIVE_GAME_UDP.bin"
    "quic_initial_4pda_to.bin"
    "quic_initial_5ka_ru.bin"
    "quic_initial_lemana_pro.bin"
    "quic_initial_rutube_ru.bin"
    "quic_initial_steam_chat_com.bin"
    "quic_initial_steamcommunity_com.bin"
    "quic_initial_steamstatic_com.bin"
    "quic_initial_tencent_com.bin"
    "quic_initial_www_google_com_2.bin"
    "quic_initial_www_google_com_3.bin"
    "quic_initial_www_google_com.bin"
    "stun2.bin"
    "stun.bin"
    "tls_clienthello_4pda_to.bin"
    "tls_clienthello_5ka_ru.bin"
    "tls_clienthello_awswaf_com.bin"
    "tls_clienthello_max_ru.bin"
    "tls_clienthello_sochi_park.bin"
    "tls_clienthello_steam_chat_com.bin"
    "tls_clienthello_steamstatic_com.bin"
    "tls_clienthello_teamspeak_com.bin"
    "tls_clienthello_www_google_com_2.bin"
    "tls_clienthello_www_google_com_3.bin"
    "tls_clienthello_www_google_com.bin"
    "tls_clienthello_www_sferum_ru.bin"
  )

  mkdir -p "$fake_dir"

  local binary
  for binary in "${binaries[@]}"; do
    [ -f "$fake_dir/$binary" ] && continue

    echo "Скачивание $binary..."
    if ! fetch "$FLOWSEAL_BIN_URL/$binary" "$fake_dir/$binary"; then
      # половину файла оставлять нельзя, иначе в следующий раз решим что он есть
      rm -f "$fake_dir/$binary"
      echo "Не удалось скачать $binary"
      exit 1
    fi
  done
}

# cp -n: пользовательские списки не затираем
ensure_lists() {
  mkdir -p "$ZAPRET_DIR/hostlists"
  # REPO_DIR уже указывает на ZAPRET_DIR: списки разложил sync_port, копировать сами в себя нечего
  [ "$REPO_DIR" = "$ZAPRET_DIR" ] && return 0
  if ! cp -rn "$REPO_DIR/hostlists/." "$ZAPRET_DIR/hostlists/"; then
    echo "Не удалось скопировать hostlists."
    exit 1
  fi
}

# --- служба ---

install_systemd_service() {
  local tmp
  tmp=$(mktemp)
  if ! sed "s|@ENGINE_DIR@|$ENGINE_DIR|g" "$REPO_DIR/module/zapret.service" > "$tmp"; then
    echo "Не удалось собрать zapret.service"
    rm -f "$tmp"
    return 1
  fi
  # на Secureblue SELinux не даёт systemd запускать скрипт из home напрямую, идём через /bin/sh
  if [ -f /etc/os-release ] && grep -qi "secureblue" /etc/os-release; then
    sed -i -e 's|^ExecStart=|ExecStart=/bin/sh |' -e 's|^ExecStop=|ExecStop=/bin/sh |' "$tmp"
  fi
  # старую службу гасим пока unit ещё прежний, иначе zapret1 останется висеть
  $ELEVATE_CMD systemctl stop zapret 2>/dev/null || true
  $ELEVATE_CMD cp "$tmp" /etc/systemd/system/zapret.service
  rm -f "$tmp"
  $ELEVATE_CMD systemctl daemon-reload
  $ELEVATE_CMD systemctl enable zapret
  if ! $ELEVATE_CMD systemctl restart zapret; then
    echo "Служба не поднялась. Смотри: journalctl -u zapret -n 50 --no-pager"
    return 1
  fi
}

install_openrc_service() {
  $ELEVATE_CMD rc-service zapret stop 2>/dev/null || true
  $ELEVATE_CMD tee /etc/init.d/zapret >/dev/null <<EOF
#!/sbin/openrc-run
ZAPRET_INIT="$ENGINE_DIR/init.d/sysv/zapret2"
start() { "\$ZAPRET_INIT" start; }
stop() { "\$ZAPRET_INIT" stop; }
EOF
  $ELEVATE_CMD chmod 755 /etc/init.d/zapret
  $ELEVATE_CMD rc-update add zapret default
  $ELEVATE_CMD rc-service zapret restart
}

install_runit_service() {
  $ELEVATE_CMD sv down zapret 2>/dev/null || true
  $ELEVATE_CMD mkdir -p /etc/sv/zapret
  # runit не умеет держать демон zapret напрямую, он фонится и выходит, поэтому sleep
  $ELEVATE_CMD tee /etc/sv/zapret/run >/dev/null <<EOF
#!/bin/sh
"$ENGINE_DIR/init.d/sysv/zapret2" stop >/dev/null 2>&1
"$ENGINE_DIR/init.d/sysv/zapret2" start
exec sleep infinity
EOF
  $ELEVATE_CMD tee /etc/sv/zapret/finish >/dev/null <<EOF
#!/bin/sh
"$ENGINE_DIR/init.d/sysv/zapret2" stop
EOF
  $ELEVATE_CMD chmod 755 /etc/sv/zapret/run /etc/sv/zapret/finish
  if [ -d /var/service ]; then
    $ELEVATE_CMD ln -sf /etc/sv/zapret /var/service/zapret
  elif [ -d /etc/service ]; then
    $ELEVATE_CMD ln -sf /etc/sv/zapret /etc/service/zapret
  fi
  $ELEVATE_CMD sv up zapret 2>/dev/null || true
}

install_s6_service() {
  $ELEVATE_CMD s6-rc -d change zapret 2>/dev/null || true

  # в движке пути /opt/zapret2, подставляем наш ENGINE_DIR
  $ELEVATE_CMD rm -rf /etc/s6/adminsv/zapret
  $ELEVATE_CMD mkdir -p /etc/s6/adminsv/zapret
  local f
  for f in type up down; do
    sed "s|/opt/zapret2|$ENGINE_DIR|g" "$ENGINE_DIR/init.d/s6/zapret2/$f" > "$TMP_DIR/s6-$f"
    $ELEVATE_CMD cp "$TMP_DIR/s6-$f" "/etc/s6/adminsv/zapret/$f"
  done
  $ELEVATE_CMD chmod 755 /etc/s6/adminsv/zapret/up /etc/s6/adminsv/zapret/down

  $ELEVATE_CMD mkdir -p /etc/s6/adminsv/default/contents.d
  $ELEVATE_CMD touch /etc/s6/adminsv/default/contents.d/zapret
  $ELEVATE_CMD s6-db-reload
  $ELEVATE_CMD s6-rc -u change zapret
}

install_dinit_service() {
  local src="$TMP_DIR/dinit"
  local spec name expected actual url ok
  # имя:sha256, считано с файлов в форке
  local files=(
    "zapret2:e5821933efd1e4e81db4d7da33aba5a506719d2cdd632af0f4904b082d1408ea"
    "zapret2-start.sh:2436e7f4277a22c930bc91e2b1c2c588f3fbeeef0fce8b730ee4470c72fefd08"
    "zapret2-stop.sh:c704110b81a1857c30607523a0fc0992724fd89c3240a0ae8facf9ed49783050"
  )

  mkdir -p "$src"
  for spec in "${files[@]}"; do
    name="${spec%%:*}"
    expected="${spec#*:}"
    ok=0
    for url in "${DINIT_BASE_URLS[@]}"; do
      if fetch "$url/$name" "$src/$name" 2>/dev/null; then
        ok=1
        break
      fi
    done
    if [ "$ok" -ne 1 ]; then
      echo "Не удалось скачать dinit-скрипт $name"
      return 1
    fi
    actual=$(sha256sum "$src/$name" | cut -d' ' -f1)
    if [ "$actual" != "$expected" ]; then
      echo "Хэш $name не совпал."
      echo "Файлы в форке изменили: обнови хэши в install.sh."
      return 1
    fi
  done

  # в форке пути /opt/zapret2, у нас движок лежит в ENGINE_DIR
  for name in zapret2 zapret2-start.sh zapret2-stop.sh; do
    sed "s|/opt/zapret2|$ENGINE_DIR|g" "$src/$name" > "$src/$name.ready"
  done

  # обёртки кладём в движок, юнит dinit ищет их по этому пути
  mkdir -p "$ENGINE_DIR/init.d/dinit"
  cp "$src/zapret2-start.sh.ready" "$ENGINE_DIR/init.d/dinit/zapret2-start.sh"
  cp "$src/zapret2-stop.sh.ready" "$ENGINE_DIR/init.d/dinit/zapret2-stop.sh"
  chmod 755 "$ENGINE_DIR/init.d/dinit/zapret2-start.sh" "$ENGINE_DIR/init.d/dinit/zapret2-stop.sh"

  $ELEVATE_CMD dinitctl stop zapret 2>/dev/null || true
  $ELEVATE_CMD mkdir -p /etc/dinit.d
  $ELEVATE_CMD cp "$src/zapret2.ready" /etc/dinit.d/zapret
  $ELEVATE_CMD dinitctl enable zapret
  $ELEVATE_CMD dinitctl start zapret
}

install_service() {
  if is_selinux_active; then
    echo "Обнаружен SELinux, применяю правила..."
    bash "$REPO_DIR/module/fixfilecontext.sh" "$ZAPRET_DIR" || echo "fixfilecontext.sh не отработал"
  fi

  ensure_tcp_timestamps

  if ! ensure_fw_tools; then
    exit 1
  fi

  if [ ! -x "$ENGINE_DIR/init.d/sysv/zapret2" ]; then
    echo "Нет $ENGINE_DIR/init.d/sysv/zapret2, движок не установлен."
    exit 1
  fi

  INIT_SYSTEM=$(ps -p 1 -o comm= 2>/dev/null)

  if command -v systemctl >/dev/null 2>&1 && [ -d /run/systemd/system ]; then
    echo "Служба через systemd..."
    install_systemd_service
  elif command -v rc-service >/dev/null 2>&1; then
    echo "Служба через OpenRC..."
    install_openrc_service
  elif command -v sv >/dev/null 2>&1 && [ -d /etc/sv ]; then
    echo "Служба через runit..."
    install_runit_service
  elif command -v s6-rc >/dev/null 2>&1 && [ -d /etc/s6/adminsv ]; then
    echo "Служба через s6..."
    install_s6_service
  elif command -v dinitctl >/dev/null 2>&1 && [ -d /etc/dinit.d ]; then
    echo "Служба через dinit..."
    install_dinit_service
  elif [ "$INIT_SYSTEM" = init ]; then
    echo "Служба через sysvinit..."
    if [ -f /etc/slackware-version ]; then
      $ELEVATE_CMD /etc/rc.d/rc.zapret stop 2>/dev/null || true
      $ELEVATE_CMD ln -sf "$ENGINE_DIR/init.d/sysv/zapret2" /etc/rc.d/rc.zapret
      $ELEVATE_CMD sh -c '
        if ! grep -q "/etc/rc.d/rc.zapret" /etc/rc.d/rc.local 2>/dev/null; then
          printf "\n# zapret\n[ -x /etc/rc.d/rc.zapret ] && /etc/rc.d/rc.zapret start\n" >> /etc/rc.d/rc.local
        fi
        if [ ! -f /etc/rc.d/rc.local_shutdown ]; then
          printf "#!/bin/sh\n" > /etc/rc.d/rc.local_shutdown
          chmod 755 /etc/rc.d/rc.local_shutdown
        fi
        if ! grep -q "/etc/rc.d/rc.zapret" /etc/rc.d/rc.local_shutdown; then
          printf "# zapret\n[ -x /etc/rc.d/rc.zapret ] && /etc/rc.d/rc.zapret stop\n" >> /etc/rc.d/rc.local_shutdown
        fi
      '
      $ELEVATE_CMD /etc/rc.d/rc.zapret start
    else
      $ELEVATE_CMD service zapret stop 2>/dev/null || true
      $ELEVATE_CMD ln -sf "$ENGINE_DIR/init.d/sysv/zapret2" /etc/init.d/zapret
      if command -v update-rc.d >/dev/null 2>&1; then
        $ELEVATE_CMD update-rc.d zapret defaults
      elif command -v chkconfig >/dev/null 2>&1; then
        $ELEVATE_CMD chkconfig --add zapret
        $ELEVATE_CMD chkconfig zapret on
      fi
      $ELEVATE_CMD service zapret start
    fi
  else
    echo "Неизвестная система инициализации ($INIT_SYSTEM)."
    echo "Запускайте вручную: sudo $ENGINE_DIR/init.d/sysv/zapret2 start"
  fi
}

# --- профиль ---

setup_shell_shortcuts() {
  local current_shell shell_config alias_dir config_line utils_line
  current_shell=$(basename "$SHELL")

  declare -A shell_configs=(
    [bash]="$HOME/.bashrc"
    [zsh]="$HOME/.zshrc"
    [fish]="$HOME/.config/fish/config.fish"
    [ksh]="$HOME/.kshrc"
    [mksh]="$HOME/.kshrc"
    [tcsh]="$HOME/.tcshrc"
    [csh]="$HOME/.tcshrc"
  )

  shell_config="${shell_configs[$current_shell]}"

  if [ -z "$shell_config" ]; then
    echo "Неизвестный shell ($current_shell), alias не трогаю"
    return 0
  fi

  [ -f "$shell_config" ] || touch "$shell_config"

  # в rc пишем $HOME/..., чтобы alias пережил перенос репы
  alias_dir="${REPO_DIR/#$HOME/\$HOME}"
  config_line="alias zapret-config='$alias_dir/install.sh'"
  utils_line="alias zapret-utils='$alias_dir/utils-zapret.sh'"

  # всё уже правильно, файл не трогаем; дубли от старых версий считаем поводом переписать
  if [ "$(grep -c '^alias zapret-config=' "$shell_config")" = 1 ] &&
     [ "$(grep -c '^alias zapret-utils=' "$shell_config")" = 1 ] &&
     grep -qxF "$config_line" "$shell_config" && grep -qxF "$utils_line" "$shell_config"; then
    echo "Alias уже на месте: $shell_config"
    return 0
  fi

  # строк нет вообще: спрашиваем, но отказ помним, чтобы не приставать каждый раз
  if ! grep -q '^alias zapret-config=' "$shell_config" && ! grep -q '^alias zapret-utils=' "$shell_config"; then
    [ -f "$ZAPRET_DIR/.no-alias" ] && return 0

    local response
    echo
    while true; do
      echo "Добавить быстрые команды zapret-config и zapret-utils? [Y/n]"
      read -rp "> " response
      case "${response,,}" in
        y|yes|д|да|"") break ;;
        n|no|н|нет)
          touch "$ZAPRET_DIR/.no-alias"
          return 0 ;;
        *) echo "Ответьте Y/N (или Д/Н)" ;;
      esac
    done
  fi

  # перед записью снимаем прошлый отказ
  rm -f "$ZAPRET_DIR/.no-alias"

  # строки от старой версии могли смотреть в ~/zapret-configs, переписываем на наш REPO_DIR
  cp -f "$shell_config" "$shell_config.zapret.bak"
  sed -i -e '/^alias zapret-config=/d' -e '/^alias zapret-utils=/d' "$shell_config"

  if ! grep -q "# быстрые команды для управления zapret" "$shell_config"; then
    printf '\n# быстрые команды для управления zapret\n' >> "$shell_config"
  fi

  printf '%s\n' "$config_line" "$utils_line" >> "$shell_config"
  echo "Alias записаны в $shell_config (бэкап: $shell_config.zapret.bak)"
  echo "Открой новый терминал, чтобы они подхватились"
}

# strategies/* содержат только NFQWS2_OPT, общая часть в strategies/config.base
validate_config() {
  local config="$1"
  local out

  [ -f "$config" ] || return 1

  # без --user: валидация от пользователя, служба запускает от root
  out=$( (
    export ZAPRET_BASE="$ENGINE_DIR"
    . "$config"
    "$ENGINE_DIR/nfq2/nfqws2" --dry-run --qnum=300 \
      --lua-init=@"$ENGINE_DIR/lua/zapret-lib.lua" \
      --lua-init=@"$ENGINE_DIR/lua/zapret-antidpi.lua" \
      --lua-init=@"$ENGINE_DIR/lua/zapret-auto.lua" $NFQWS2_OPT
  ) 2>&1 )

  echo "$out" | grep -q "command line parameters verified"
}

write_config() {
  local strategy="$1"
  local target="$ZAPRET_DIR/config"
  local tmp="$target.tmp"
  local backup="$target.bak"
  local body="$TMP_DIR/strategy.body"
  local name

  name=$(basename "$strategy")
  tail -n +2 "$strategy" > "$body" || { echo "Не прочитать $strategy"; return 1; }

  if head -1 "$strategy" | grep -q '^# \[old\]'; then
    cat "$strategy" > "$tmp"
  elif [ -f "$target" ] && grep -q '^NFQWS2_OPT="' "$target"; then
    # меняем только OPT, остальные параметры пользователя не трогаем
    cp -f "$target" "$backup"
    awk -v body="$body" '
      BEGIN { while ((getline l < body) > 0) b = b l "\n" }
      /^NFQWS2_OPT="/ { printf "%s", b; skip=1; next }
      skip { if ($0 == "\"") skip=0; next }
      { print }
    ' "$target" > "$tmp"
    sed -i "1s|.*|# $name|" "$tmp"
  else
    if ! {
      printf '# %s\n\n' "$name"
      sed -e "/^#NFQWS2_OPT=/r $body" -e "/^#NFQWS2_OPT=/d" "$REPO_DIR/strategies/config.base"
    } > "$tmp"; then
      echo "Не удалось записать $tmp"
      rm -f "$tmp"
      return 1
    fi
  fi

  # старые конфиги собраны без блока WS или с блоком из прошлой версии без маркеров:
  # без актуального блока режим включается в меню, а профиля в nfqws2 нет
  if ! grep -q '^# >>> youtube-ws' "$tmp"; then
    awk '
      /^# Youtube WS: / { inws = 1; buf = $0 "\n"; next }
      inws {
        buf = buf $0 "\n"
        if ($0 == "fi") {
          if (buf !~ /YOUTUBE_WS_PROFILE=/) printf "%s", buf
          inws = 0; buf = ""
        }
        next
      }
      { print }
      END { if (inws) printf "%s", buf }
    ' "$tmp" > "$tmp.ws" && mv -f "$tmp.ws" "$tmp"
    sed -n '/^# >>> youtube-ws/,/^# <<< youtube-ws/p' "$REPO_DIR/strategies/config.base" >> "$tmp"
  fi

  # без NFQWS2_OPT конфиг пустой, рабочий не затираем
  if ! grep -q '^NFQWS2_OPT="' "$tmp"; then
    echo "В $name нет NFQWS2_OPT"
    rm -f "$tmp"
    return 1
  fi

  if ! validate_config "$tmp"; then
    echo "Конфиг $name не прошёл проверку."
    rm -f "$tmp"
    [ -f "$backup" ] && mv -f "$backup" "$target"
    rm -f "$body"
    return 1
  fi

  mv -f "$tmp" "$target"
  rm -f "$backup" "$body"
}

# параметры берём из upstream: те же ask_list/write_config_var, что в install_easy
run_settings() {
  local config="$ZAPRET_DIR/config"
  local backup="$TMP_DIR/config.before"

  if [ ! -f "$config" ]; then
    echo "Сначала выбери профиль."
    return 1
  fi

  cp -f "$config" "$backup" || return 1

  (
    export UNAME="$(uname)" EXEDIR="$ENGINE_DIR" ZAPRET_BASE="$ENGINE_DIR" ZAPRET_RW="$ZAPRET_DIR" ZAPRET_CONFIG="$config"
    . "$ENGINE_DIR/common/base.sh"
    . "$ENGINE_DIR/common/dialog.sh"
    . "$ENGINE_DIR/common/installer.sh"
    . "$config"

    echo
    echo "select firewall type :"
    ask_list FWTYPE "iptables nftables" "$FWTYPE" && write_config_var FWTYPE

    echo
    local ipv6_default=N
    [ "$DISABLE_IPV6" != "1" ] && ipv6_default=Y
    if ask_yes_no "$ipv6_default" "enable ipv6 support"; then
      DISABLE_IPV6=0
    else
      DISABLE_IPV6=1
    fi
    write_config_var DISABLE_IPV6

    echo
    echo "select flow offload :"
    ask_list FLOWOFFLOAD "donttouch none" "$FLOWOFFLOAD" && write_config_var FLOWOFFLOAD

    # как в install_easy: LAN/WAN можно оставить пустыми (NONE/ANY), тогда движок ищет сам.
    # при nftables + flow offload LAN обязателен, поэтому пустой вариант без имени
    local iface_opt flow_off=0
    if [ "$FWTYPE" = nftables ] && { [ "$FLOWOFFLOAD" = software ] || [ "$FLOWOFFLOAD" = hardware ]; }; then
      flow_off=1
    fi

    echo
    echo "select LAN interface :"
    iface_opt=""
    [ "$flow_off" = 1 ] || iface_opt=NONE
    if ask_list IFACE_LAN "${iface_opt:+$iface_opt }$(ls /sys/class/net)" "${IFACE_LAN:-$iface_opt}"; then
      [ "$IFACE_LAN" = "$iface_opt" ] && IFACE_LAN=""
      write_config_var IFACE_LAN
    fi

    echo
    echo "select WAN interface :"
    iface_opt=""
    [ "$flow_off" = 1 ] || iface_opt=ANY
    if ask_list IFACE_WAN "${iface_opt:+$iface_opt }$(ls /sys/class/net)" "${IFACE_WAN:-$iface_opt}"; then
      [ "$IFACE_WAN" = "$iface_opt" ] && IFACE_WAN=""
      write_config_var IFACE_WAN
    fi
  )

  if ! validate_config "$config"; then
    cp -f "$backup" "$config"
    echo "Конфиг не прошёл проверку, вернул прежний."
    return 1
  fi

  # пакеты ставим сразу после выбора, чтобы смена firewall не падала на старте службы
  if ! ensure_fw_tools; then
    cp -f "$backup" "$config"
    echo "Не удалось поставить пакеты для выбранного firewall."
    return 1
  fi

  echo "Параметры сохранены."
}

choose_config() {
  local dir="$1"
  local entries=()
  local entry

  # однозначные номера дополняем нулём: иначе ALT10 встанет раньше ALT2.
  # LC_ALL=C даёт порядок как в проводнике: ALT, ALT2 ... ALT14
  # shortcut: хватает до ALT99, дальше нужен нормальный natural sort
  while IFS= read -r entry; do
    entries+=("$entry")
  done < <(
    for entry in "$dir"/*; do
      name=$(basename "$entry")
      [ "$name" = "config.base" ] && continue
      key=$(printf '%s' "$name" | sed -E 's/([0-9])\)$/0\1)/')
      printf '%s\t%s\n' "$key" "$entry"
    done | LC_ALL=C sort -t "$(printf '\t')" -k1,1 | cut -f2-
  )

  if [ ${#entries[@]} -eq 0 ]; then
    echo "В $dir нет конфигов."
    exit 1
  fi

  while true; do
    clear 2>/dev/null || true
    echo "Выберите конфиг или папку для входа:"
    for i in "${!entries[@]}"; do
      name="$(basename "${entries[$i]}")"
      if [ -d "${entries[$i]}" ]; then
        echo "$((i+1)). [Папка] $name"
      else
        echo "$((i+1)). $name"
      fi
    done
    echo "0. Назад"

    read -rp "Введите номер: " choice

    [ "$choice" = "0" ] && return 1

    if [[ "$choice" =~ ^[0-9]+$ ]] && [ "$choice" -ge 1 ] && [ "$choice" -le "${#entries[@]}" ]; then
      selected="${entries[$((choice-1))]}"
      if [ -d "$selected" ]; then
        choose_config "$selected" || continue
        return
      fi
      echo "Установка конфига $(basename "$selected")..."
      if ! write_config "$selected"; then
        exit 1
      fi
      if ! run_settings; then
        exit 1
      fi
      if ! install_service; then
        echo "Конфиг записан, но служба не поднялась."
        exit 1
      fi
      echo "Установка завершена успешно!"
      INSTALL_DONE=1
      return
    fi

    echo "Неверный выбор. Попробуйте снова."
    echo
  done
}

# --- порядок работы ---

ensure_owner
ensure_repo
ensure_engine
ensure_wsuser
ensure_links
ensure_lua
ensure_ws_hook
ensure_fakes
ensure_lists

# после переноса или переустановки движка старый юнит смотрит на прежний путь
if [ "$FIRST_INSTALL" -eq 1 ] && [ -f "$ZAPRET_DIR/config" ]; then
  echo "Обновляю службу под новый путь движка..."
  install_service || echo "Служба не поднялась, смотри journal"
fi

clear 2>/dev/null || true
choose_config "$REPO_DIR/strategies"

# alias проверяем всегда: битые строки от прошлых версий надо переписать
[ "$INSTALL_DONE" -eq 1 ] && setup_shell_shortcuts

#!/bin/bash
set -e

# Определяем каталог, где лежит сам скрипт
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR" || exit 1

# Функция для определения доступной утилиты повышения привилегий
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
    echo "sudo"
  fi
}

# Используем ту же команду повышения прав, что и в install.sh
if [ "$(id -u)" -eq 0 ]; then
  ELEVATE_CMD=""
else
  ELEVATE_CMD="${ELEVATE_CMD:-$(detect_privilege_escalation)}"
fi

# первым аргументом приходит ZAPRET_DIR (обычно ~/zapret)
ZAPRET_DIR="${1:-${ZAPRET_DIR:-$HOME/zapret}}"

# Выбираем нужный модуль в зависимости от системы
if [ -f "/etc/os-release" ] && grep -qi "secureblue" /etc/os-release; then
  echo "Обнаружена система Secureblue. Используем CIL модуль..."
  $ELEVATE_CMD sh -c 'semodule -X 300 -i "$1"' sh "$SCRIPT_DIR/zapret-secureblue.cil"
  $ELEVATE_CMD sh -c 'restorecon -R "$1"' sh "$ZAPRET_DIR"
  echo "✓ SELinux CIL модуль и контексты успешно установлены для Secureblue"
  exit 0
fi

if [ -f "/etc/os-release" ] && grep -qi "bazzite" /etc/os-release; then
  echo "Обнаружена система Bazzite. Используем специализированный SELinux модуль..."
  MODULE_FILE="./zapret-bazzite.te"
  OUTPUT_MOD="$SCRIPT_DIR/zapret_bazzite.mod"
  OUTPUT_PP="$SCRIPT_DIR/zapret_bazzite.pp"
elif [ -f "/etc/os-release" ] && grep -q "VARIANT_ID=silverblue" /etc/os-release; then
  echo "Обнаружена система Fedora Silverblue. Используем специализированный SELinux модуль (от Bazzite)..."
  MODULE_FILE="./zapret-bazzite.te"
  OUTPUT_MOD="$SCRIPT_DIR/zapret_bazzite.mod"
  OUTPUT_PP="$SCRIPT_DIR/zapret_bazzite.pp"
else
  echo "Используем стандартный SELinux модуль..."
  MODULE_FILE="./zapret.te"
  OUTPUT_MOD="$SCRIPT_DIR/zapret.mod"
  OUTPUT_PP="$SCRIPT_DIR/zapret.pp"
fi

echo "Компиляция SELinux модуля для zapret..."
checkmodule -M -m -o "$OUTPUT_MOD" "$MODULE_FILE"
semodule_package -o "$OUTPUT_PP" -m "$OUTPUT_MOD"

echo "Установка SELinux модуля..."
$ELEVATE_CMD semodule -i "$OUTPUT_PP"

echo "Установка контекстов файлов..."
$ELEVATE_CMD semanage fcontext -a -t bin_t "$ZAPRET_DIR/init.d/sysv/zapret2" 2>/dev/null || true

# для всей папки (важно для Bazzite)
$ELEVATE_CMD semanage fcontext -a -t bin_t "$ZAPRET_DIR(/.*)?" 2>/dev/null || true

echo "Применение контекстов..."
$ELEVATE_CMD restorecon -R -v "$ZAPRET_DIR"

echo "✓ SELinux модуль успешно установлен"

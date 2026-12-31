# 🚀 zapret2 - Обход блокировок Discord и YouTube

> Зеркало: https://codeberg.org/Lintech/zapret-discord-youtube

> [!NOTE]
> **Внимание**: Этот репозиторий - **некоммерческая** *User-Friendly* сборка [оригинального проекта zapret2](https://github.com/bol-van/zapret2).
>
> 🔒 **Безопасность**: используются оригинальные бинарники с проверяемыми хэшами. zapret2 - open-source, бинарники можно собрать самому.
>
> ⭐ **Поддержка проекта**: рад [звездочке](https://github.com/kartavkun/zapret-discord-youtube/stargazers) в правом верхнем углу.

## 📄 Лицензия

Проект распространяется по MIT. Полный текст в [LICENSE](./LICENSE.txt).

## ⚡ Установка

Нужен Linux с `sudo` (или `doas`/`run0`) и любая система инициализации: systemd, OpenRC, runit, s6, dinit, sysvinit. По умолчанию используется `nftables`, `iptables`/`ipset` остаются выбором в меню.

### Вариант 1: одной командой

```bash
bash <(wget -qO- https://raw.githubusercontent.com/kartavkun/zapret-discord-youtube/main/install.sh)
```

Если wget нет:

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/kartavkun/zapret-discord-youtube/main/install.sh)
```

### Вариант 2: релизный архив

Стабильная версия без `git clone`, удобно для SteamDeck и систем с read-only rootfs. Скачайте `zapret-discord-youtube-*.tar.gz` из [релизов](https://github.com/kartavkun/zapret-discord-youtube/releases), распакуйте и запустите:

```bash
cd ~/Downloads
tar xzf zapret-discord-youtube-*.tar.gz
cd zapret-discord-youtube-*/
./install.sh
```

Распаковывать можно куда угодно: установщик разложит скрипты в `~/zapret`, туда же поставит движок. `git` не нужен, скачаются только движок и фейки. После установки папку с архивом можно удалить - обновления качаются через `utils-zapret.sh`.

### Что делает установщик

1. Проверяет `wget`/`curl` и `git` (git только для клона репы), при необходимости ставит их через ваш пакетный менеджер.
2. Берёт репу из папки запуска или клонирует её во временную.
3. Раскладывает `install.sh`, `utils-zapret.sh`, `strategies/`, `utils/` в `~/zapret`.
4. Качает последний релиз zapret2 в `~/zapret/zapret2` и ставит бинарник под вашу архитектуру.
5. Докачивает фейки и копирует списки в `~/zapret/hostlists`, пишет `~/zapret/.wsuser`.
6. Ставит `nftables` (по умолчанию) или `iptables`/`ipset` по выбранному firewall, предлагает профиль и поднимает службу.

Всё живёт в одной папке:

```
~/zapret/
├── install.sh          # меню профилей
├── utils-zapret.sh     # управление
├── strategies/         # профили
├── utils/              # тестер
├── module/             # юнит службы
├── config              # выбранный профиль, создаётся при установке
├── hostlists/          # списки, правятся без root
├── .wsuser             # владелец установки
└── zapret2/            # движок: nfq2, lua, files, init.d
```

Движок в подпапке, чтобы не мешаться с конфигом и списками. Внутри `zapret2/` файлы `config`, `hostlists` и `.wsuser` - симлинки на данные из корня: движок видит их рядом с собой, а вы правите в одном месте.

Переустановка движка не трогает профили и списки, обновление скриптов не требует заново качать движок. Root просит только `sudo` на установку службы и пакетов.

Повторный запуск не качает движок и фейки заново, это просто смена профиля.

### SteamDeck

- всё ставится в `/home/deck`, rootfs не трогаем
- из архива `git` не нужен, хватит `wget` или `curl`, плюс `nftables`
- если их нет, установщик попробует `pacman`, а на SteamOS это упадёт из-за read-only. Тогда один раз:
  ```bash
  sudo steamos-readonly disable
  sudo pacman -S wget nftables
  sudo steamos-readonly enable
  ```
- дальше обычный запуск, служба поднимется через systemd

## 🎮 Использование

Запуск меню выбора профиля:

```bash
~/zapret/install.sh
```

Или через alias, если согласились при установке:

```bash
zapret-config
```

Если отказались, установщик запомнит это в `~/zapret/.no-alias`; удалите файл, чтобы он спросил снова.

**Профили:**

- `general` - базовая
- `general (ALT)` до `general (ALT14)` - альтернативы
- `general (FAKE TLS AUTO)` и варианты - TLS-фейк генерируется на лету
- `general (SIMPLE FAKE)` - проще и легче, неплохо для МГТС

YouTube WS - не отдельный профиль, а режим поверх любого выбранного: отдельный профиль с wssize для googlevideo. Включён по умолчанию, переключается в меню.

Каждый файл в `strategies/` содержит только блок `NFQWS2_OPT`, остальное в `strategies/config.base`. `install.sh` подставляет стратегию на место заглушки `#NFQWS2_OPT=`. Вручную то же самое:

```bash
cd ~/zapret
sed -e "/^#NFQWS2_OPT=/r strategies/general" -e "/^#NFQWS2_OPT=/d" strategies/config.base > config
```

Имя профиля в первой строке дописывает только `install.sh`, по нему меню понимает, что сейчас включено.

После выбора профиля служба перезапускается сама. `install_easy.sh` не используется, конфиг пишется прямо в `~/zapret/config`.

При смене профиля меняется только блок `NFQWS2_OPT`, остальные настройки в `config` остаются как были. После выбора профиля установщик спрашивает firewall (`nftables` по умолчанию, `iptables` для старых систем), IPv6, flow offload и интерфейсы LAN/WAN, как это делал `install_easy.sh` в zapret1. Пустой интерфейс (`NONE`/`ANY`) значит «движок ищет сам»; при `nftables` с flow offload LAN обязателен. Перед записью конфиг проверяется через `nfqws2 --dry-run`, при ошибке возвращается предыдущий.

## 🗒️ Списки адресов

Добавлять домены и IP можно в:

- **`~/zapret/hostlists/list-general-user.txt`** - домены, поддомены учитываются
- **`~/zapret/hostlists/list-exclude-user.txt`** - исключения по домену
- **`~/zapret/hostlists/ipset-exclude-user.txt`** - исключения по IP и подсетям

Или через меню `utils-zapret.sh`, пункт добавления домена. Можно кидать домен, URL или поддомен, из URL вытащится хост.

## 🎛️ Управление

```bash
~/zapret/utils-zapret.sh
```

| Пункт | Что делает |
|---|---|
| Game Filter | игровые порты: выкл, TCP, UDP, TCP+UDP |
| YouTube WS | wssize для googlevideo: выкл, disorder, disorder2, fake |
| IPSet Filter | режимы `loaded`, `none`, `any` |
| Служба | статус, старт, стоп, автозапуск |
| Обновить IPSet | тянет свежий список IP |
| Обновить hosts | правит hosts для Discord |
| Обновить файлы проекта | обновляет скрипты и профили, не трогая конфиг и списки |
| Откатить обновление | возвращает прошлую версию файлов проекта |
| Добавить домен | пишет в пользовательские списки |
| Тесты | прогон профилей по списку целей |
| Заменить фейки | подменяет активные Discord/Game UDP фейки |

**Режимы IPSet:**

- `loaded` - полный список, обычный режим
- `none` - только тестовый IP, минимум нагрузки
- `any` - пусто, обход выключен

**Game Filter:**

- выключен - игровые порты не трогаем
- TCP+UDP, только TCP, только UDP - порты 1024-65535

**YouTube WS:**

Режим лежит в `~/zapret/hostlists/.youtube_ws.enabled`, строка `mode=...`. Отдельного файла стратегии больше нет: профиль `GooglevideoWS` подставляется в любой выбранный. Профиль работает только по IPv4, IPv6 идёт обычными профилями.

- `ws-disorder` - по умолчанию, `multidisorder:pos=1,midsld-1`
- `ws-disorder2` - другой набор точек разреза
- `ws-fake` - плюс `fake` из четырёх нулевых байт
- `disabled` - выключить

На OpenWrt этого мало: после первых пакетов движок перестаёт видеть поток и окно срывается. Селективный хук лежит в `openwrt/custom.d/50-wssize.sh`: на OpenWrt скопируйте его в `/opt/zapret2/init.d/openwrt/custom.d/` вручную и перезапустите службу zapret2, а на обычном Linux установщик сам кладёт его в `zapret2/init.d/sysv/custom.d/` и обновляет при обновлении файлов. Хук работает при `FWTYPE=nftables` и `FWTYPE=iptables` и ничего не делает при выключенном WS. Без него остаётся только общий keepalive для 443, а это заметная нагрузка.

Если убираете хук вручную, сначала остановите службу, потом удаляйте файл, иначе правила останутся. Если файл уже удалён, верните его на место, остановите службу и удалите снова; для nftables таблицу можно убрать через `sudo nft delete table inet z2_wssize_selective`.

Нужен, когда видео тянется с забаненного GGC. Окно 1:1 заставляет сервер отдавать ответ мелкими кусками, и фильтр не видит `16 03 03` целиком. Цена - скорость на таком узле: вплоть до 144p, пока не переключится на живой кеш.

## 🧪 Тесты

`utils-zapret.sh`, пункт 9. Нужен `lua` **5.2 или новее**: `test-zapret.lua` использует `goto`, на 5.1 не запустится.

Тестер проверяет доступность целей по HTTP, TLS 1.2 и TLS 1.3, результат кладёт в `~/zapret/utils/log/`. Во время теста служба перезапускается на каждом профиле, так что пару минут интернет будет прыгать.

## 🛠️ Служба

```bash
# systemd
sudo systemctl status zapret
sudo systemctl restart zapret
journalctl -u zapret -n 50 --no-pager

# OpenRC
sudo rc-service zapret restart

# runit
sudo sv restart zapret

# dinit
sudo dinitctl restart zapret

# s6
sudo s6-rc -d change zapret && sudo s6-rc -u change zapret
```

**Удалить:**

```bash
sudo systemctl disable --now zapret
sudo rm -f /etc/systemd/system/zapret.service
sudo systemctl daemon-reload
rm -rf ~/zapret
```

Для OpenRC/runit/s6/dinit/sysvinit уберите `/etc/init.d/zapret`, `/etc/sv/zapret`, `/etc/s6/adminsv/zapret` или `/etc/dinit.d/zapret*` вместо юнита.

> [!WARNING]
> Переход с zapret1: служба тоже называется `zapret`, а старый демон - `nfqws`. Перед установкой остановите старое: `sudo systemctl disable --now zapret`. Установщик тоже гасит службу перед заменой юнита, но старые правила лучше убрать руками. `/opt/zapret` после переезда можно удалить.

## 🔄 Обновление

- **движок**: переименуйте `~/zapret/zapret2` в `~/zapret/zapret2.old` и запустите `install.sh`; конфиг и списки не тронутся, старую папку можно удалить
- **скрипты и профили**: `utils-zapret.sh`, пункт 6
- **откат**: `utils-zapret.sh`, пункт 7

## 📦 Релизы

Тег `v*` собирает архив и создаёт релиз через GitHub Actions. Ручной запуск workflow собирает архив без релиза. В архиве только файлы репы, движок и фейки качает установщик.

## ❄️ Для пользователей NixOS

> [!IMPORTANT]
> Каждая конфигурация NixOS уникальна, поэтому пример ниже нужно адаптировать под вашу систему. Используйте его только как ориентир.

> [!NOTE]
> Для поддержки Flake в NixOS добавьте следующую строку в файл `/etc/nixos/configuration.nix` (см. подробнее [Flakes](https://wiki.nixos.org/wiki/Flakes/ru))

**Включите поддержку Flakes в вашем конфиге:**
```nix
nix.settings.experimental-features = [ "nix-command" "flakes" ];
```

**Пример интеграции в ваш `flake.nix` (можете его поместить в `/etc/nixos/flake.nix`):**
```nix
{
  description = "NixOS configuration with zapret-discord-youtube";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11"; # Укажите свою ветку NixOS. 25.11 уже EOL, лучше 26.05 и новее.
    zapret-discord-youtube.url = "github:kartavkun/zapret-discord-youtube";
    # пакет и модуль должны собираться на вашем nixpkgs, а не тянуть второй
    zapret-discord-youtube.inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs = { self, nixpkgs, zapret-discord-youtube }: {
    nixosConfigurations.your-hostname = nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      modules = [
        ./configuration.nix

        zapret-discord-youtube.nixosModules.withTestTools
        {
          services.zapret-discord-youtube = {
            enable = true;
            firewallType = "nftables";  # "nftables" (по умолчанию) или "iptables" для старых систем
            configName = "general (ALT)";  # Или любой конфиг из папки strategies (general, general (ALT), general (SIMPLE FAKE) и т.д.)

            # Game Filter: "null" (отключен), "all" (TCP+UDP), "tcp" (только TCP), "udp" (только UDP)
            gameFilter = "null";  # или "all", "tcp", "udp"

            # YouTube WS: null (по умолчанию ws-disorder), "ws-disorder", "ws-disorder2", "ws-fake", "disabled"
            youtubeWs = null;

            # IPv6 в zapret: true, если у провайдера есть IPv6 и без него обход не работает
            ipv6 = false;

            # Подмена активных фейков (аналог пункта "Заменить активные фейки" в utils-zapret).
            # Режим 1: ИМЯ .bin из репозитория Flowseal, файлы качаются сами
            # activeDiscordFake = "tls_clienthello_4pda_to.bin";
            # activeGameFake = "quic_initial_tencent_com.bin";
            # Режим 2: СВОЙ фейк по пути в вашей репе конфигов (например через home-manager)
            # activeDiscordFake = ../my-fakes/discord.bin;
            # activeGameFake = ../my-fakes/game.bin;
            # Подмена применяется при nixos-rebuild switch

            # Добавляем кастомные домены в list-general-user.txt
            listGeneral = [ "example.com" "test.org" "mysite.net" ];

            # Добавляем домены в list-exclude-user.txt (исключения)
            listExclude = [ "ubisoft.com" "origin.com" ];

            # Добавляем IP адреса в ipset-all.txt
            ipsetAll = [ "192.168.1.0/24" "10.0.0.1" ];

            # Добавляем IP адреса в ipset-exclude-user.txt (исключения)
            ipsetExclude = [ "203.0.113.0/24" ];

            # Необязательно: пользовательские hostlists и конфиги.
            # extraHostlists может содержать несколько файлов.
            # Если нужен пример для GitHub, раскомментируйте блок ниже
            # и оставьте в configName выбранный вами готовый конфиг.
            #
            # extraHostlists."list-github.txt" = [
            #   "github.com"
            #   "api.github.com"
            #   "raw.githubusercontent.com"
            #   "objects.githubusercontent.com"
            #   "githubusercontent.com"
            #   "githubassets.com"
            # ];
            #
            # extraHostlists."list-custom.txt" = [
            #   "example.com"
            #   "example.org"
            # ];
            #
            # nfqwsAppend = [
            #   ''--filter-tcp=443 --hostlist="$ZAPRET_BASE/hostlists/list-github.txt" --payload=tls_client_hello --lua-desync=fake:blob=fake_default_tls:tcp_md5''
            # ];
            #
            # Для полностью ручного конфига можно создать отдельный файл:
            # extraConfigs."my-custom-config" = ''
            #   NFQWS2_ENABLE=1
            #   NFQWS2_OPT="
            #   --filter-tcp=443 --hostlist="$ZAPRET_BASE/hostlists/list-github.txt" --payload=tls_client_hello --lua-desync=fake:blob=fake_default_tls:tcp_md5
            #   "
            # '';
          };
        }
      ];
    };
  };
}
```

> [!TIP]
> Применение Zapret в сочетании с [Encrypted DNS](https://nixos.wiki/wiki/Encrypted_DNS) или [DNScrypt-proxy](https://github.com/DNSCrypt/dnscrypt-proxy) также может помочь вам получить доступ к сайтам.

**Тестирование стратегий на NixOS:**

Так как `/nix/store` доступен только для чтения, подключите модуль с тестовыми инструментами:

```nix
zapret-discord-youtube.nixosModules.withTestTools
```

После `nixos-rebuild switch` запустите:

```bash
sudo zapret-test-strategies
```

Утилита создаёт временную writable-копию zapret в `/run/zapret-discord-youtube-test`, пишет логи в `/var/log/zapret-discord-youtube-test` и после теста возвращает основной сервис. Основные результаты сохраняются в файлах `test-zapret-*.txt`, а вывод перезапуска zapret - в `restart.log`.

Если тестовые инструменты не нужны, используйте обычный модуль:

```nix
zapret-discord-youtube.nixosModules.default
```


## ✅ Поддержка дистрибутивов

Порт собирается на zapret2, все профили прогнаны через `nfqws2 --dry-run`, первый живой запуск прошёл на CachyOS (профиль `general (EXP)`, служба поднялась, списки читаются). Остальные строки ждут проверки - подтвердите на своей системе и поменяйте на галочку, это самый полезный вклад в проект.

| Дистрибутив | Инициализация | Статус |
|---|---|---|
| ![Arch Linux](https://img.shields.io/badge/Arch_Linux-1793D1?logo=arch-linux&logoColor=white) | systemd | ✅ проверено |
| ![CachyOS](https://img.shields.io/badge/CachyOS-00AEEF?logo=linux&logoColor=white) | systemd | ✅ проверено |
| ![Artix Linux](https://img.shields.io/badge/Artix_Linux-10A0CC?logo=artix-linux&logoColor=white) | OpenRC / runit / s6 / dinit | 🧪 ждёт проверки |
| ![Void Linux](https://img.shields.io/badge/Void_Linux-478061?logo=void-linux&logoColor=white) | runit | 🧪 ждёт проверки |
| ![Slackware](https://img.shields.io/badge/Slackware-4B0062?logo=slackware&logoColor=white) | sysvinit | ✅ проверено |
| ![Alpine Linux](https://img.shields.io/badge/Alpine_Linux-0D597F?logo=alpine-linux&logoColor=white) | OpenRC | 🧪 ждёт проверки |
| ![Gentoo](https://img.shields.io/badge/Gentoo-54487A?logo=gentoo&logoColor=white) | OpenRC | 🧪 ждёт проверки |
| ![Solus](https://img.shields.io/badge/Solus-5294E2?logo=solus&logoColor=white) | systemd | 🧪 ждёт проверки |
| ![ALT Linux](https://img.shields.io/badge/ALT_Linux-0066CC?logo=linux&logoColor=white) | systemd | ✅ проверено |
| ![Ximper Linux](https://img.shields.io/badge/Ximper_Linux-FF6600?logo=linux&logoColor=white) | systemd | ✅ проверено |
| ![AntiX Linux](https://img.shields.io/badge/AntiX_Linux-0078D7?logo=debian&logoColor=white) | sysvinit / runit | 🧪 ждёт проверки |
| ![Ubuntu](https://img.shields.io/badge/Ubuntu-E95420?logo=ubuntu&logoColor=white) | systemd | 🧪 ждёт проверки |
| ![Kubuntu](https://img.shields.io/badge/Kubuntu-0079C1?logo=kubuntu&logoColor=white) | systemd | 🧪 ждёт проверки |
| ![Pop!_OS](https://img.shields.io/badge/Pop!_OS-48B9C7?logo=popos&logoColor=white) | systemd | 🧪 ждёт проверки |
| ![Fedora](https://img.shields.io/badge/Fedora-blue?logo=Fedora&logoColor=white) | systemd | 🧪 ждёт проверки |
| ![Fedora Silverblue](https://img.shields.io/badge/Fedora_Silverblue-51A2DA?logo=Fedora&logoColor=white) | systemd, immutable | ✅ проверено |
| ![Secureblue](https://img.shields.io/badge/Secureblue-4B0082?logo=Fedora&logoColor=white) | systemd, immutable, SELinux | ✅ проверено |
| ![Bazzite](https://img.shields.io/badge/Bazzite-8A2BE2) | systemd, immutable | ✅ проверено |
| ![SteamOS](https://img.shields.io/badge/SteamOS-1A9FFF?logo=steam&logoColor=white) | systemd, immutable | 🧪 ждёт проверки |
| ![openSUSE](https://img.shields.io/badge/openSUSE-73BA25?logo=opensuse&logoColor=white) | systemd | 🧪 ждёт проверки |
| ![NixOS](https://img.shields.io/badge/NixOS-5277C3?logo=nixos&logoColor=white) | flake | ✅ проверено |
| ![Chimera Linux](https://img.shields.io/badge/Chimera_Linux-EF2D5E?logo=linux&logoColor=white) | dinit | ✅ проверено |

Установщик умеет systemd, OpenRC, runit, s6, dinit и sysvinit. На Chimera отдельно подключается `chimera-repo-user`, без него нет `ipset`.

## ❓ Решение проблем

1. **Права** - `install.sh` запускается от пользователя, root просит сам через `sudo`. Если всё же нужно от root, добавьте флаг `--allow-root` (`bash install.sh --allow-root` или `bash <(curl -fsSL https://raw.githubusercontent.com/kartavkun/zapret-discord-youtube/main/install.sh) --allow-root`): файлы уйдут в `/root/zapret`, служба будет работать от root, возможные проблемы с правами, SELinux, обновлениями и службой остаются на вас. С такой установкой в issues, даже если напишете без шаблона, разбираться не буду: сначала ставьте от обычного пользователя
2. **Discord висит на подключении** - `utils-zapret.sh`, пункт 5 (обновить hosts)
3. **Обход не работает** - попробуйте другой профиль, обновите IPSet, проверьте режим `loaded`, прогоните тесты
4. **Служба не поднимается** - `journalctl -u zapret -n 50 --no-pager`, там видно ошибки Lua и nfqws2
5. **Свой путь установки** - `ZAPRET_DIR=/путь` переопределяет `~/zapret`
6. **В журнале `cannot access hostlist file`** - демон ходит в `~/zapret` как обычный uid и не пробил закрытую домашнюю папку. `install.sh` пишет владельца установки в `~/zapret/.wsuser`; если файла нет, перезапустите `install.sh`

> [!IMPORTANT]
> **Стратегии перестают работать.** DPI обновляется, профиль может умереть через месяц. Если не помогает ни один - берите существующий и меняйте параметры, либо ждите обновления стратегий из upstream.

**Для сложных случаев:**
- Linux: [zapret2 issues](https://github.com/bol-van/zapret2/issues)
- Windows: [Flowseal issues](https://github.com/Flowseal/zapret-discord-youtube/issues)

## 💝 Поддержка проекта

- ⭐ **Звездочка** репозиторию
- 💰 **[Поддержать разработчика](https://t.me/kartavslinks/8)**
- 🐛 **Баги и идеи** через issues

**Поддержите оригинального разработчика zapret:**
https://github.com/bol-van/zapret/issues/590

## 📈 История звезд

<a href="https://www.star-history.com/#kartavkun/zapret-discord-youtube&Date">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/svg?repos=kartavkun/zapret-discord-youtube&type=Date&theme=dark" />
    <source media="(prefers-color-scheme: light)" srcset="https://api.star-history.com/svg?repos=kartavkun/zapret-discord-youtube&type=Date" />
    <img alt="Star History Chart" src="https://api.star-history.com/svg?repos=kartavkun/zapret-discord-youtube&type=Date" />
  </picture>
</a>

## 🙏 Благодарности

- **[@bol-van](https://github.com/bol-van/)** - создатель [zapret2](https://github.com/bol-van/zapret2)
- **[@Flowseal](https://github.com/Flowseal)** - конфигурации и фейки
- **Сообществу** - тесты и обратная связь

### 🩷 Контрибьюторы

[![Contributors](https://contrib.rocks/image?repo=kartavkun/zapret-discord-youtube)](https://github.com/kartavkun/zapret-discord-youtube/graphs/contributors)

---

**🚀 Наслаждайтесь свободным интернетом!**

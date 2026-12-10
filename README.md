# 🚀 Zapret - Обход блокировок Discord и YouTube

> Зеркало: https://codeberg.org/Lintech/zapret-discord-youtube

> [!NOTE]
> **Внимание**: Этот репозиторий - **некоммерческая** *User-Friendly* сборка [оригинального проекта zapret](https://github.com/bol-van/zapret).
>
> 📡 **Ветка OpenWrt**: Адаптация для роутеров со штатной службой zapret. Используется [bol-van/zapret](https://github.com/bol-van/zapret) (nfqws).
>
> ⭐ **Поддержка проекта**: Буду очень рад [поставленной звездочке](https://github.com/kartavkun/zapret-discord-youtube/stargazers) в правом верхнем углу! 🙂

## 📄 Лицензия

Этот проект распространяется на условиях лицензии MIT.
Полный текст лицензии можно найти в файле [LICENSE](./LICENSE.txt).

## ⚡ Быстрая установка

### 📡 Для пользователей OpenWrt

**Автоматическая установка одной командой через SSH от root:**

```sh
uclient-fetch -O /tmp/zapret-bootstrap.sh https://raw.githubusercontent.com/kartavkun/zapret-discord-youtube/openwrt/bootstrap.sh && sh /tmp/zapret-bootstrap.sh
```

**Если у вас уже установлен curl:**

```sh
curl -fL -o /tmp/zapret-bootstrap.sh https://raw.githubusercontent.com/kartavkun/zapret-discord-youtube/openwrt/bootstrap.sh && sh /tmp/zapret-bootstrap.sh
```

Загрузчик сам скачает ветку `openwrt` в `/root/zapret-configs` и запустит установку. `uclient-fetch` — штатный загрузчик OpenWrt, поэтому curl заранее устанавливать не нужно. Предыдущая папка проекта, если она есть, сохраняется в `/root/zapret-configs.backup.*/project`.

> [!NOTE]
> **Заранее устанавливать пакеты не нужно.** Скрипт сам определит `opkg` или `apk`, обновит индексы и установит `curl` и `ca-bundle`. Нужны права **root** и доступ роутера в Интернет.

**Что делает скрипт установки:**

- 📦 Устанавливает зависимости через пакетный менеджер OpenWrt
- ⬇️ Скачивает релиз zapret из официального репозитория
- 🛠️ Запускает штатный `install_easy.sh` для выбора бинарников и настройки firewall
- 🎯 Применяет конфигурацию `general`
- ✅ Включает автозапуск службы `/etc/init.d/zapret`
- 🌐 Добавляет страницу **Службы → Zapret**, если на роутере уже есть LuCI

> [!IMPORTANT]
> При первой установке подтвердите копирование в `/opt/zapret` и включение **nfqws**. Для **firewall4** выберите **nftables**. В обычной конфигурации роутера можно принять значения по умолчанию для интерфейсов, фильтрации и дополнительных пакетов. На роутере достаточно штатного `/bin/sh`.

> [!TIP]
> Если zapret уже установлен, скрипт использует существующую службу и повторно применяет текущую стратегию проекта. Для конфигурации без распознаваемой стратегии он выберет `general`.

**Установка с USB-накопителя:**

Если в оперативной памяти мало места, заранее распакуйте официальный релиз zapret на USB-накопитель и передайте путь к нему:

```sh
sh /tmp/zapret-bootstrap.sh /mnt/usb/zapret-ВАША_ВЕРСИЯ
```

Этот аргумент используется при первой установке. Для `/opt/zapret`, списков и дополнительных пакетов нужно свободное место на overlay или внешнем накопителе. Полный архив релиза требует существенно больше места, чем установленный zapret.

> [!NOTE]
> Команды скачивания берут опубликованную версию ветки `openwrt` с GitHub. Для установки из локальной копии перенесите её на роутер в `/root/zapret-configs` и выполните `cd /root/zapret-configs && sh setup.sh`.

## 🌐 Настройка в LuCI

После установки откройте **Службы → Zapret**. Если вы уже были в LuCI, войдите заново после перезапуска `rpcd`.

- Выберите стратегию и режим GameFilter, затем нажмите **Применить**. Страница покажет результат проверки и перезапуска службы.
- Нажмите **Проверить активную стратегию**, чтобы проверить HTTPS-доступ к сайту, API, изображениям и видеосерверам YouTube, а также к Discord и его CDN. Проверяйте с того устройства и браузера, где возникает сбой. Для сравнения примените другой пресет и повторите проверку. Тест показывает факт получения HTTPS-ответа. Воспроизведение видео и голосовая связь требуют отдельной проверки.
- Здесь же можно посмотреть состояние, запустить или остановить службу, настроить автозапуск и восстановить предыдущий `/opt/zapret/config`. Восстановление файла сохраняет текущий режим GameFilter.

Если LuCI появился после установки Zapret или Zapret уже настроен, добавьте страницу отдельно по SSH:

```sh
cd /root/zapret-configs
sh install-luci.sh
```

Этот скрипт использует существующие настройки Zapret. При необходимости он устанавливает пакет `flock` из репозитория прошивки. LuCI нужен доступ к каталогу проекта, поэтому храните его по тому же пути после установки.

Чтобы убрать страницу LuCI и сохранить установленную службу, выполните `sh install-luci.sh --remove` из каталога проекта.

## 🎮 Использование

### 🔧 Выбор конфигурации

**Посмотреть доступные конфигурации:**

```sh
cd /root/zapret-configs
sh install.sh --list
```

**Применить выбранную конфигурацию:**

```sh
sh install.sh 'general (SIMPLE FAKE)'
```

**Доступные конфигурации:**

- `general` — базовая конфигурация
- `general(ALT)` и варианты — альтернативные стратегии
- `general (FAKE_TLS_AUTO)` и варианты — с автогенерацией TLS
- `general (SIMPLE FAKE)` и варианты — стратегии SIMPLE FAKE

Каждый актуальный файл в `configs/` содержит блок `NFQWS_OPT`. Общие параметры находятся в `configs/config.base`. Архивные полные Linux-конфиги из `configs/old configs` в этой ветке не применяются.

> [!TIP]
> Названия с пробелами и скобками указывайте в кавычках. Дополнительные fake-файлы выбранной стратегии скачиваются из репозитория Flowseal, если их ещё нет в установленном zapret.

### 🛡️ Проверка и резервная копия

Перед заменой `/opt/zapret/config` скрипт проверяет параметры через `nfqws --dry-run`. После успешного применения предыдущая конфигурация сохраняется в `/opt/zapret/config.backup`. При ошибке переключения скрипт возвращает исходную конфигурацию и режим GameFilter.

**Вернуть предыдущую конфигурацию вручную:**

```sh
sh utils-zapret.sh restore
```

> [!NOTE]
> После проверки параметров через `nfqws --dry-run` можно отдельно проверить HTTPS-доступ кнопкой в LuCI. Списки и скачанные fake-файлы вместе с config не откатываются.

## 🗒️ Добавление адресов прочих ресурсов

Списки установленного zapret находятся в `/opt/zapret/hostlists/`:

- **`list-general-user.txt`** — дополнительные домены для обхода
- **`list-exclude-user.txt`** — исключения доменов
- **`ipset-exclude-user.txt`** — исключения IP-адресов и подсетей

**Пример добавления домена:**

```sh
printf '%s\n' 'example.com' >> /opt/zapret/hostlists/list-general-user.txt
/etc/init.d/zapret restart
```

Пользовательские файлы `*-user.txt` и состояние игрового фильтра сохраняются при переключении конфигурации. Остальные списки обновляются из локальной копии проекта.

## 🎛️ Управление и тестирование

### 🔄 Управление режимами

**Доступные команды:**

| Команда | Описание |
|---------|----------|
| `sh utils-zapret.sh list` | Показать конфигурации |
| `sh utils-zapret.sh switch 'general(ALT)'` | Переключить конфигурацию |
| `sh utils-zapret.sh status` | Проверить состояние службы |
| `sh utils-zapret.sh restart` | Перезапустить zapret |
| `sh utils-zapret.sh log` | Показать журнал zapret |
| `sh utils-zapret.sh restore` | Восстановить предыдущий config |

**GameFilter:**

| Команда | Режим |
|---------|-------|
| `sh utils-zapret.sh game off` | Выключен (по умолчанию) |
| `sh utils-zapret.sh game tcp` | Игровые порты TCP |
| `sh utils-zapret.sh game udp` | Игровые порты UDP |
| `sh utils-zapret.sh game all` | Игровые порты TCP и UDP |

> [!WARNING]
> GameFilter обрабатывает порты **1024–65535** выбранных протоколов и увеличивает нагрузку на роутер.

### 🔄 Обновление репозитория

Повторите команду установки через загрузчик или обновите файлы в `/root/zapret-configs` из ветки **`openwrt`** и запустите `sh setup.sh`. Установщик повторно применит текущую стратегию и обновит страницу LuCI.

> [!IMPORTANT]
> Используйте именно ветку **`openwrt`**. Скрипты ветки `main` предназначены для настольных Linux-систем. Автоматическое обновление проекта в этой версии не предусмотрено.

## 🛠️ Управление службой

**Штатные команды OpenWrt:**

```sh
/etc/init.d/zapret start
/etc/init.d/zapret stop
/etc/init.d/zapret restart
/etc/init.d/zapret status
/etc/init.d/zapret enable
/etc/init.d/zapret disable
```

**Если хотите удалить zapret, сначала выполните `sh install-luci.sh --remove` из каталога проекта, затем:**

```sh
sh /opt/zapret/uninstall_easy.sh
```

### 🌐 Настройка сети роутера

По умолчанию firewall определяется средствами zapret, IPv6 разрешён, а лимиты ipset и число потоков DNS уменьшены для роутеров.

Для своих сетей создайте файл **`/opt/zapret/config.router`**, например:

```sh
OPENWRT_LAN="lan guest"
# При необходимости укажите логические интерфейсы OpenWrt:
# OPENWRT_WAN4="wan"
# OPENWRT_WAN6="wan6"
# DISABLE_IPV6=1
# FLOWOFFLOAD=software
```

После изменения файла повторно примените выбранную конфигурацию:

```sh
cd /root/zapret-configs
sh install.sh general
```

> [!IMPORTANT]
> Если у вас уже настроен zapret, перед первым применением перенесите индивидуальные параметры сети из `/opt/zapret/config` в `config.router`. Этот файл добавляется после общей части конфигурации и сохраняется при переключении стратегий.

> [!NOTE]
> По умолчанию используется `FLOWOFFLOAD=none`: zapret отключает flow offloading, чтобы трафик не обходил NFQUEUE. Это может снизить скорость маршрутизации.

## ✅ Протестировано на

| Среда | Статус | Примечания |
|-------|--------|------------|
| Локальные проверки | ✅ Пройдены | Генерация актуальных конфигураций, сохранение списков, откат и установка зависимостей с заглушками |
| Роутер с OpenWrt | 🧪 Ожидает проверки | На реальном устройстве пока не проверено |

## ❓ Решение проблем

**Частые проблемы:**

1. **Права доступа** — запускайте скрипты от **root**.
2. **Не устанавливаются зависимости** — проверьте доступ роутера в Интернет и доступность репозиториев `opkg` или `apk`.
3. **Не хватает памяти при скачивании** — используйте распакованный релиз на USB-накопителе.
4. **Ошибка проверки конфигурации** — проверьте сообщение `nfqws`: возможны неподдерживаемые параметры или отсутствующие файлы. Прежний config при такой ошибке сохраняется.
5. **Обход не работает** — попробуйте другую конфигурацию и проверьте журнал командой `sh utils-zapret.sh log`.

> [!IMPORTANT]
> **Стратегии зависят от провайдера и могут переставать работать.** Попробуйте альтернативные варианты из `configs/`. Если ни один не помогает, потребуется подобрать параметры под ваше подключение.

**Для сложных случаев:**

- 📖 [Официальная документация zapret](https://github.com/bol-van/zapret/blob/master/docs/readme.md)
- 🛠️ [Официальный установщик](https://github.com/bol-van/zapret/blob/master/install_easy.sh)
- 🐛 [Вопросы по оригинальному zapret](https://github.com/bol-van/zapret/issues)

## 💝 Поддержка проекта

- ⭐ **Поставить звездочку** репозиторию (вверху страницы)
- 💰 **[Поддержать разработчика](https://t.me/kartavslinks/8)**
- 🐛 **Сообщить о багах** и предложить улучшения

**Поддержите оригинального разработчика zapret:**
https://github.com/bol-van/zapret/issues/590

## 📈 История звезд

<a href="https://star-history.dera.page/#kartavkun/zapret-discord-youtube&Date">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://star-history.dera.page/svg?repos=kartavkun/zapret-discord-youtube&type=Date&theme=dark" />
    <source media="(prefers-color-scheme: light)" srcset="https://star-history.dera.page/svg?repos=kartavkun/zapret-discord-youtube&type=Date" />
    <img alt="Star History Chart" src="https://star-history.dera.page/svg?repos=kartavkun/zapret-discord-youtube&type=Date" />
  </picture>
</a>

## 🙏 Благодарности

- **[@bol-van](https://github.com/bol-van/)** - создатель оригинального [zapret](https://github.com/bol-van/zapret/)
- **[@Flowseal](https://github.com/Flowseal)** - за конфигурации для Windows и Linux
- **Сообществу** - за тестирование и обратную связь

### 🩷 Контрибьюторы

[![Contributors](https://contrib.rocks/image?repo=kartavkun/zapret-discord-youtube)](https://github.com/kartavkun/zapret-discord-youtube/graphs/contributors)

---

**🚀 Наслаждайтесь свободным интернетом!**

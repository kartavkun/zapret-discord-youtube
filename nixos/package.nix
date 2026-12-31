{
  lib,
  zapret-flowseal,

  stdenv,
  fetchurl,
  makeWrapper,
  nix-update-script,
  writeText,
  bash,
  coreutils,
  curl,
  findutils,
  gawk,
  gnugrep,
  gnused,
  ipset,
  iptables,
  kmod,
  nftables,
  procps,
  util-linux,
  wget,

  configName ? "general",
  firewallType ? "nftables",
  gameFilter ? null,
  youtubeWs ? null,
  ipv6 ? false,
  listGeneral ? [ ],
  listExclude ? [ ],
  ipsetAll ? [ ],
  ipsetExclude ? [ ],
  extraHostlists ? { },
  nfqwsAppend ? [ ],
  extraConfigs ? { },
  derivedConfigs ? { },
  activeDiscordFake ? null,
  activeGameFake ? null,
}:

let
  firewallInputs =
    if firewallType == "nftables" then [ nftables ] else [ iptables ipset ];

  tls_4pda = toString (zapret-flowseal + "/bin/tls_clienthello_4pda_to.bin");
  tls_max_ru = toString (zapret-flowseal + "/bin/tls_clienthello_max_ru.bin");
  tls_sferum = toString (zapret-flowseal + "/bin/tls_clienthello_www_sferum_ru.bin");
  stun2 = toString (zapret-flowseal + "/bin/stun2.bin");
  quic_initial_4pda_to = toString (zapret-flowseal + "/bin/quic_initial_4pda_to.bin");
  quic_initial_steamcommunity_com = toString (zapret-flowseal + "/bin/quic_initial_steamcommunity_com.bin");
  quic_initial_tencent_com = toString (zapret-flowseal + "/bin/quic_initial_tencent_com.bin");
  active_discord_udp = toString (zapret-flowseal + "/bin/ACTIVE_DISCORD_UDP.bin");
  active_game_udp = toString (zapret-flowseal + "/bin/ACTIVE_GAME_UDP.bin");
  tls_sochi_park = toString (zapret-flowseal + "/bin/tls_clienthello_sochi_park.bin");
  quic_initial_rutube_ru = toString (zapret-flowseal + "/bin/quic_initial_rutube_ru.bin");
  quic_initial_5ka_ru = toString (zapret-flowseal + "/bin/quic_initial_5ka_ru.bin");
  tls_5ka_ru = toString (zapret-flowseal + "/bin/tls_clienthello_5ka_ru.bin");
  quic_lemana_pro = toString (zapret-flowseal + "/bin/quic_initial_lemana_pro.bin");
  quic_steam_chat = toString (zapret-flowseal + "/bin/quic_initial_steam_chat_com.bin");
  quic_steamstatic = toString (zapret-flowseal + "/bin/quic_initial_steamstatic_com.bin");
  tls_awswaf = toString (zapret-flowseal + "/bin/tls_clienthello_awswaf_com.bin");
  tls_steam_chat = toString (zapret-flowseal + "/bin/tls_clienthello_steam_chat_com.bin");
  tls_steamstatic = toString (zapret-flowseal + "/bin/tls_clienthello_steamstatic_com.bin");
  tls_teamspeak = toString (zapret-flowseal + "/bin/tls_clienthello_teamspeak_com.bin");
  stun = toString (zapret-flowseal + "/bin/stun.bin");
  quic_google = toString (zapret-flowseal + "/bin/quic_initial_www_google_com.bin");
  quic_google2 = toString (zapret-flowseal + "/bin/quic_initial_www_google_com_2.bin");
  quic_google3 = toString (zapret-flowseal + "/bin/quic_initial_www_google_com_3.bin");
  tls_google = toString (zapret-flowseal + "/bin/tls_clienthello_www_google_com.bin");
  tls_google2 = toString (zapret-flowseal + "/bin/tls_clienthello_www_google_com_2.bin");
  tls_google3 = toString (zapret-flowseal + "/bin/tls_clienthello_www_google_com_3.bin");
  selectedNfqwsAppendFile = writeText "zapret-nfqws-append-selected" (
    lib.concatStringsSep "\n" nfqwsAppend + "\n"
  );

  safeStoreName =
    name:
    lib.replaceStrings
      [
        " "
        "("
        ")"
        "["
        "]"
        ":"
        "/"
        "\\"
      ]
      [
        "-"
        ""
        ""
        ""
        ""
        "-"
        "-"
        "-"
      ]
      name;

  extraHostlistCommands = lib.concatStringsSep "\n" (
    lib.mapAttrsToList (
      name: domains:
      let
        content = writeText "zapret-hostlist-${safeStoreName name}" (
          lib.concatStringsSep "\n" domains + "\n"
        );
      in
      ''
        echo "Создание hostlist: ${name}"
        cp ${content} "$out/opt/zapret/hostlists/${name}"
      ''
    ) extraHostlists
  );

  extraConfigCommands = lib.concatStringsSep "\n" (
    lib.mapAttrsToList (
      name: contentText:
      let
        content = writeText "zapret-config-${safeStoreName name}" contentText;
      in
      ''
        echo "Создание конфигурации: ${name}"
        cp ${content} "$out/opt/zapret/configs/${name}"
      ''
    ) extraConfigs
  );

  derivedConfigCommands = lib.concatStringsSep "\n" (
    lib.mapAttrsToList (
      name: derived:
      let
        appendFile = writeText "zapret-nfqws-append-${safeStoreName name}" (
          lib.concatStringsSep "\n" derived.nfqwsAppend + "\n"
        );
      in
      ''
        echo "Создание производной конфигурации: ${name} <- ${derived.base}"
        if [ ! -f "$out/opt/zapret/configs/${derived.base}" ]; then
          echo "Ошибка: базовая конфигурация '${derived.base}' не найдена"
          ls -la "$out/opt/zapret/configs/" || true
          exit 1
        fi
        cp "$out/opt/zapret/configs/${derived.base}" "$out/opt/zapret/configs/${name}"
        ${lib.optionalString (derived.nfqwsAppend != [ ]) ''
        append_nfqws_rules "$out/opt/zapret/configs/${name}" ${appendFile}
        ''}
      ''
    ) derivedConfigs
  );
in

stdenv.mkDerivation rec {
  pname = "zapret-discord-youtube";
  version = "1.0.9";

  src = fetchurl {
    url = "https://github.com/bol-van/zapret2/releases/download/v${version}/zapret2-v${version}.tar.gz";
    hash = "sha256-ABROOPGa0aguVnExD8+FTwonp686F+IDiwJzNuuMqsY=";
  };

  # бинарники в релизе разложены по архитектурам
  zapretArch =
    if stdenv.hostPlatform.isAarch64 then "linux-arm64"
    else if stdenv.hostPlatform.isx86_64 then "linux-x86_64"
    else throw "zapret2: unsupported architecture";

  configsSrc = ./..;

  nativeBuildInputs = [ makeWrapper ];

  buildInputs = [
    coreutils
    bash
    gawk
    curl
    wget
    kmod
    findutils
    gnused
    gnugrep
    procps
    util-linux
  ] ++ firewallInputs;

  dontBuild = true;
  dontConfigure = true;

  postUnpack = ''
    echo "Копирование бинарников TLS..."
    mkdir -p $sourceRoot/files/fake
    cp ${tls_4pda} $sourceRoot/files/fake/tls_clienthello_4pda_to.bin
    cp ${tls_max_ru} $sourceRoot/files/fake/tls_clienthello_max_ru.bin
    cp ${tls_sferum} $sourceRoot/files/fake/tls_clienthello_www_sferum_ru.bin
    cp ${stun2} $sourceRoot/files/fake/stun2.bin
    cp ${quic_initial_4pda_to} $sourceRoot/files/fake/quic_initial_4pda_to.bin
    cp ${quic_initial_steamcommunity_com} $sourceRoot/files/fake/quic_initial_steamcommunity_com.bin
    cp ${quic_initial_tencent_com} $sourceRoot/files/fake/quic_initial_tencent_com.bin
    cp ${active_discord_udp} $sourceRoot/files/fake/ACTIVE_DISCORD_UDP.bin
    cp ${active_game_udp} $sourceRoot/files/fake/ACTIVE_GAME_UDP.bin
    cp ${tls_sochi_park} $sourceRoot/files/fake/tls_clienthello_sochi_park.bin
    cp ${quic_initial_rutube_ru} $sourceRoot/files/fake/quic_initial_rutube_ru.bin
    cp ${quic_initial_5ka_ru} $sourceRoot/files/fake/quic_initial_5ka_ru.bin
    cp ${tls_5ka_ru} $sourceRoot/files/fake/tls_clienthello_5ka_ru.bin
    cp ${quic_lemana_pro} $sourceRoot/files/fake/quic_initial_lemana_pro.bin
    cp ${quic_steam_chat} $sourceRoot/files/fake/quic_initial_steam_chat_com.bin
    cp ${quic_steamstatic} $sourceRoot/files/fake/quic_initial_steamstatic_com.bin
    cp ${tls_awswaf} $sourceRoot/files/fake/tls_clienthello_awswaf_com.bin
    cp ${tls_steam_chat} $sourceRoot/files/fake/tls_clienthello_steam_chat_com.bin
    cp ${tls_steamstatic} $sourceRoot/files/fake/tls_clienthello_steamstatic_com.bin
    cp ${tls_teamspeak} $sourceRoot/files/fake/tls_clienthello_teamspeak_com.bin
    cp ${stun} $sourceRoot/files/fake/stun.bin
    cp ${quic_google} $sourceRoot/files/fake/quic_initial_www_google_com.bin
    cp ${quic_google2} $sourceRoot/files/fake/quic_initial_www_google_com_2.bin
    cp ${quic_google3} $sourceRoot/files/fake/quic_initial_www_google_com_3.bin
    cp ${tls_google} $sourceRoot/files/fake/tls_clienthello_www_google_com.bin
    cp ${tls_google2} $sourceRoot/files/fake/tls_clienthello_www_google_com_2.bin
    cp ${tls_google3} $sourceRoot/files/fake/tls_clienthello_www_google_com_3.bin
    # Подмена активных фейков (аналог пункта "Заменить активные фейки" в utils-zapret)
    ${lib.optionalString (activeDiscordFake != null) ''
      cp -f ${activeDiscordFake} $sourceRoot/files/fake/ACTIVE_DISCORD_UDP.bin
    ''}
    ${lib.optionalString (activeGameFake != null) ''
      cp -f ${activeGameFake} $sourceRoot/files/fake/ACTIVE_GAME_UDP.bin
    ''}
  '';

  installPhase = ''
    runHook preInstall

    mkdir -p $out/opt/zapret $out/bin
    cp -r * $out/opt/zapret/

    # lua профилей: quic_upgrade, wssize_compensate и wssize_retry, в релизе zapret2 их нет
    cp ${configsSrc}/lua/quic-upgrade.lua $out/opt/zapret/lua/
    cp ${configsSrc}/lua/wssize-compensate.lua $out/opt/zapret/lua/
    cp ${configsSrc}/lua/wssize-retry.lua $out/opt/zapret/lua/

    # селективный хук WS, работает в nftables и iptables
    mkdir -p $out/opt/zapret/init.d/sysv/custom.d
    cp ${configsSrc}/openwrt/custom.d/50-wssize.sh $out/opt/zapret/init.d/sysv/custom.d/

    echo "Копирование hostlists..."
    mkdir -p $out/opt/zapret/hostlists
    cp -v ${configsSrc}/hostlists/* $out/opt/zapret/hostlists/
    ${extraHostlistCommands}

    ${lib.optionalString (listGeneral != [ ]) ''
            cat ${configsSrc}/hostlists/list-general-user.txt > $out/opt/zapret/hostlists/list-general-user.txt.tmp
            ${gnused}/bin/sed -i -e '$a\' $out/opt/zapret/hostlists/list-general-user.txt.tmp
            cat >> $out/opt/zapret/hostlists/list-general-user.txt.tmp <<'EOF'
      ${lib.concatStringsSep "\n" listGeneral}
      EOF
            mv $out/opt/zapret/hostlists/list-general-user.txt.tmp $out/opt/zapret/hostlists/list-general-user.txt
    ''}

    ${lib.optionalString (listExclude != [ ]) ''
            cat ${configsSrc}/hostlists/list-exclude-user.txt > $out/opt/zapret/hostlists/list-exclude-user.txt.tmp
            ${gnused}/bin/sed -i -e '$a\' $out/opt/zapret/hostlists/list-exclude-user.txt.tmp
            cat >> $out/opt/zapret/hostlists/list-exclude-user.txt.tmp <<'EOF'
      ${lib.concatStringsSep "\n" listExclude}
      EOF
            mv $out/opt/zapret/hostlists/list-exclude-user.txt.tmp $out/opt/zapret/hostlists/list-exclude-user.txt
    ''}

    ${lib.optionalString (ipsetAll != [ ]) ''
            cat ${configsSrc}/hostlists/ipset-all.txt > $out/opt/zapret/hostlists/ipset-all.txt.tmp
            ${gnused}/bin/sed -i -e '$a\' $out/opt/zapret/hostlists/ipset-all.txt.tmp
            cat >> $out/opt/zapret/hostlists/ipset-all.txt.tmp <<'EOF'
      ${lib.concatStringsSep "\n" ipsetAll}
      EOF
            mv $out/opt/zapret/hostlists/ipset-all.txt.tmp $out/opt/zapret/hostlists/ipset-all.txt
    ''}

    ${lib.optionalString (ipsetExclude != [ ]) ''
            cat ${configsSrc}/hostlists/ipset-exclude-user.txt > $out/opt/zapret/hostlists/ipset-exclude-user.txt.tmp
            ${gnused}/bin/sed -i -e '$a\' $out/opt/zapret/hostlists/ipset-exclude-user.txt.tmp
            cat >> $out/opt/zapret/hostlists/ipset-exclude-user.txt.tmp <<'EOF'
      ${lib.concatStringsSep "\n" ipsetExclude}
      EOF
            mv $out/opt/zapret/hostlists/ipset-exclude-user.txt.tmp $out/opt/zapret/hostlists/ipset-exclude-user.txt
    ''}

    echo "Копирование конфигураций..."
    mkdir -p $out/opt/zapret/configs
    # strategies/* содержат только NFQWS2_OPT, вставляем его в config.base на место заглушки
    # old configs помечены "# [old]" и уже полные, копируем как есть
    ( cd ${configsSrc}/strategies
      find . -type f ! -name 'config.base' | while IFS= read -r config_rel; do
        mkdir -p "$out/opt/zapret/configs/$(dirname "$config_rel")"
        if ${coreutils}/bin/head -1 "$config_rel" | ${gnugrep}/bin/grep -q '^# \[old\]'; then
          cp "$config_rel" "$out/opt/zapret/configs/$config_rel"
        else
          body="$out/opt/zapret/.config.body"
          config_name="''${config_rel#./}"
          ${coreutils}/bin/tail -n +2 "$config_rel" > "$body"
          {
            printf '# %s\n\n' "$config_name"
            ${gnused}/bin/sed -e "/^#NFQWS2_OPT=/r $body" -e "/^#NFQWS2_OPT=/d" ${configsSrc}/strategies/config.base
          } > "$out/opt/zapret/configs/$config_rel"
          rm -f "$body"
        fi
      done
    )
    ${extraConfigCommands}

    append_nfqws_rules() {
      local target="$1"
      local append_file="$2"

      if [ ! -s "$append_file" ]; then
        return 0
      fi

      if ! ${gnugrep}/bin/grep -q '^NFQWS2_OPT="$' "$target"; then
        echo "Ошибка: NFQWS2_OPT блок не найден в $target"
        exit 1
      fi

      ${gawk}/bin/awk -v append_file="$append_file" '
        function load_append() {
          while ((getline line < append_file) > 0) {
            append[++append_count] = line
          }
          close(append_file)
        }

        BEGIN {
          load_append()
          in_nfqws = 0
          last = ""
        }

        {
          if (in_nfqws) {
            if ($0 == "\"") {
              if (last != "") {
                if (last !~ /(^|[[:space:]])--new([[:space:]]|$)/) {
                  last = last " --new"
                }
                print last
                last = ""
              }

              for (idx = 1; idx <= append_count; idx++) {
                if (append[idx] != "") {
                  print append[idx]
                }
              }

              print
              in_nfqws = 0
              next
            }

            if (last != "") {
              print last
            }
            last = $0
            next
          }

          print
          if ($0 == "NFQWS2_OPT=\"") {
            in_nfqws = 1
          }
        }
      ' "$target" > "$target.tmp"
      mv "$target.tmp" "$target"
    }

    ${derivedConfigCommands}

    ${lib.optionalString (nfqwsAppend != [ ]) ''
      echo "Дополнение NFQWS_OPT для выбранной конфигурации: ${configName}"
      if [ ! -f "$out/opt/zapret/configs/${configName}" ]; then
        echo "Ошибка: конфигурация '${configName}' не найдена для nfqwsAppend"
        ls -la "$out/opt/zapret/configs/" || true
        exit 1
      fi
      append_nfqws_rules "$out/opt/zapret/configs/${configName}" ${selectedNfqwsAppendFile}
    ''}

    echo "Патчинг файлов для NixOS..."

    local utilities=(
      ${lib.optionalString (firewallType == "iptables") ''
      'iptables:${iptables}/bin/iptables'
      'ip6tables:${iptables}/bin/ip6tables' 
      'ipset:${ipset}/bin/ipset'
      ''}
      ${lib.optionalString (firewallType == "nftables") ''
      'nft:${nftables}/bin/nft'
      ''}
      'awk:${gawk}/bin/awk'
      'curl:${curl}/bin/curl'
      'wget:${wget}/bin/wget'
      'modprobe:${kmod}/bin/modprobe'
      'xargs:${findutils}/bin/xargs'
      'find:${findutils}/bin/find'
      'sed:${gnused}/bin/sed'
      'grep:${gnugrep}/bin/grep'
      'wc:${coreutils}/bin/wc'
      'cat:${coreutils}/bin/cat'
      'mkdir:${coreutils}/bin/mkdir'
      'rm:${coreutils}/bin/rm'
      'cp:${coreutils}/bin/cp'
      'mv:${coreutils}/bin/mv'
      'ln:${coreutils}/bin/ln'
      'chmod:${coreutils}/bin/chmod'
      'chown:${coreutils}/bin/chown'
      'ps:${procps}/bin/ps'
      'pkill:${procps}/bin/pkill'
      'pgrep:${procps}/bin/pgrep'
      'flock:${util-linux}/bin/flock'
      'renice:${util-linux}/bin/renice'
      'killall:${procps}/bin/killall'
      'head:${coreutils}/bin/head'
      'tail:${coreutils}/bin/tail'
      'sort:${coreutils}/bin/sort'
      'uniq:${coreutils}/bin/uniq'
      'tr:${coreutils}/bin/tr'
      'cut:${coreutils}/bin/cut'
      'echo:${coreutils}/bin/echo'
      'test:${coreutils}/bin/test'
      'printf:${coreutils}/bin/printf'
      'sleep:${coreutils}/bin/sleep'
      'id:${coreutils}/bin/id'
      'basename:${coreutils}/bin/basename'
      'dirname:${coreutils}/bin/dirname'
      'which:${coreutils}/bin/which'
    )

    for utility_pair in "''${utilities[@]}"; do
      util="''${utility_pair%%:*}"
      path="''${utility_pair##*:}"
      
      find $out/opt/zapret -type f \( -name "*.sh" -o -name "zapret2" -o -name "functions" \) \
        -exec ${gnused}/bin/sed -i \
          -e "s|^$util |$path |g" \
          -e "s|[[:space:]]$util[[:space:]]| $path |g" \
          -e "s|\"$util\"|\"$path\"|g" \
          -e "s|'$util'|'$path'|g" \
          -e "s|\`$util\`|\`$path\`|g" \
          {} \;
    done

    find $out/opt/zapret -type f -exec ${gnused}/bin/sed -i \
      -e 's|/opt/zapret2|'"$out"'/opt/zapret|g' \
      {} \;

    if [ -f "$out/opt/zapret/common/def.sh" ]; then
      {
        echo "# NixOS environment setup"
        echo "export AWK='${gawk}/bin/awk'"
        echo "export GREP='${gnugrep}/bin/grep'"
        echo ""
        cat "$out/opt/zapret/common/def.sh"
      } > "$out/opt/zapret/common/def.sh.new"
      mv "$out/opt/zapret/common/def.sh.new" "$out/opt/zapret/common/def.sh"
    fi

    find $out/opt/zapret -type f \( -name "*.sh" -o -name "create_ipset" -o -name "functions" \) -exec ${gnused}/bin/sed -i \
      -e 's|''$GREP|${gnugrep}/bin/grep|g' \
      -e 's|''$AWK|${gawk}/bin/awk|g' \
      {} \;

    find $out/opt/zapret/configs -type f -exec ${gnused}/bin/sed -i \
      -e 's|^#\?WS_USER=.*|WS_USER=root|g' \
      -e 's|^FWTYPE=.*|FWTYPE=${firewallType}|g' \
      {} \;

    if [ -f "$out/opt/zapret/init.d/sysv/functions" ]; then
      ${gnused}/bin/sed -i \
        -e 's|USEROPT="--user=\$WS_USER"|USEROPT=""|g' \
        -e 's|USEROPT="--uid \$WS_USER:\$WS_USER"|USEROPT=""|g' \
        -e 's|TPWS_OPT_BASE="\$USEROPT"|TPWS_OPT_BASE=""|g' \
        -e 's|NFQWS2_OPT_BASE="\$USEROPT |NFQWS2_OPT_BASE="|g' \
        "$out/opt/zapret/init.d/sysv/functions"
    fi

    find $out/opt/zapret -type f -exec ${gnused}/bin/sed -i \
      -e 's|--user=tpws||g' \
      -e 's|--user=root||g' \
      {} \;

    echo "Выбор конфигурации: ${configName}"
    if [ -f "$out/opt/zapret/configs/${configName}" ]; then
      cp "$out/opt/zapret/configs/${configName}" "$out/opt/zapret/config"
      ${gnused}/bin/sed -i 's/^FWTYPE=.*/FWTYPE=${firewallType}/' \
        "$out/opt/zapret/config"
      ${lib.optionalString ipv6 ''
        ${gnused}/bin/sed -i 's/^DISABLE_IPV6=.*/DISABLE_IPV6=0/' "$out/opt/zapret/config"
      ''}
      echo "Конфигурация '${configName}' установлена"
    else
      echo "Ошибка: конфигурация '${configName}' не найдена"
      ls -la "$out/opt/zapret/configs/" || true
      exit 1
    fi

    ${lib.optionalString (gameFilter != null && gameFilter != "null") ''
      echo "Установка Game Filter: ${gameFilter}"
      mkdir -p $out/opt/zapret/hostlists
      echo "${gameFilter}" > $out/opt/zapret/hostlists/.game_filter.enabled
    ''}

    ${lib.optionalString (youtubeWs != null) ''
      echo "Установка YouTube WS: ${youtubeWs}"
      mkdir -p $out/opt/zapret/hostlists
      echo "mode=${youtubeWs}" > $out/opt/zapret/hostlists/.youtube_ws.enabled
    ''}

    makeWrapper "$out/opt/zapret/binaries/${zapretArch}/nfqws2" "$out/bin/nfqws2" \
      --prefix PATH : "${
        lib.makeBinPath (
          firewallInputs
          ++ [
            coreutils
            procps
          ]
        )
      }"

    makeWrapper "$out/opt/zapret/init.d/sysv/zapret2" "$out/bin/zapret-service" \
      --prefix PATH : "${lib.makeBinPath buildInputs}"

    ln -sf "$out/opt/zapret/binaries/${zapretArch}/nfqws2" "$out/opt/zapret/nfq2/nfqws2"

    find "$out/opt/zapret" -name "*.sh" -exec chmod +x {} \;
    chmod +x "$out/opt/zapret/init.d/sysv/zapret2"
    chmod +x "$out/opt/zapret/init.d/sysv/functions"
    chmod +x "$out/opt/zapret/binaries/${zapretArch}/"*

    runHook postInstall
  '';

  passthru.updateScript = nix-update-script { };

  meta = with lib; {
    description = "DPI bypass tool with Discord and YouTube configurations";
    homepage = "https://github.com/bol-van/zapret2";
    license = licenses.mit;
    maintainers = [ ];
    platforms = platforms.linux;
  };
}

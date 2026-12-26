inputs:
{
  pkgs,
  lib,
  config,
  ...
}:

let
  cfg = config.services.zapret-discord-youtube;
  validGeneratedName =
    name:
    ! (lib.hasInfix "/" name)
    && ! (lib.hasInfix "\"" name)
    && ! (lib.hasInfix "$" name)
    && ! (lib.hasInfix "`" name)
    && ! (lib.hasInfix "\\" name)
    && ! (lib.hasInfix "\n" name);

  # голое имя .bin ("tls_clienthello_4pda_to.bin") резолвим в zapret-flowseal/bin,
  # полный путь или path-тест оставляем как есть
  resolveFake =
    v:
    if v == null then null
    else if lib.isString v && !lib.hasInfix "/" v then "${inputs.zapret-flowseal}/bin/${v}"
    else v;

  zapretPackage = pkgs.callPackage ./package.nix {
    inherit (inputs) zapret-flowseal;
    inherit (cfg)
      configName
      firewallType
      gameFilter
      youtubeWs
      ipv6
      listGeneral
      listExclude
      ipsetAll
      ipsetExclude
      extraHostlists
      nfqwsAppend
      extraConfigs
      derivedConfigs
      ;
    # голое имя .bin берётся из zapret-flowseal/bin, полный путь как есть
    activeDiscordFake = resolveFake cfg.activeDiscordFake;
    activeGameFake = resolveFake cfg.activeGameFake;
  };

  firewallDeps =
    if cfg.firewallType == "nftables" then [ pkgs.nftables ] else [ pkgs.iptables pkgs.ipset ];

  runtimeDeps = firewallDeps ++ lib.attrValues {
    inherit (pkgs)
      coreutils
      gawk
      curl
      wget
      bash
      kmod
      findutils
      gnused
      gnugrep
      procps
      util-linux
      ;
  };

  testWrapper = pkgs.writeShellScriptBin "zapret-test-strategies" ''
    set -euo pipefail

    if [ "$(${lib.getExe' pkgs.coreutils "id"} -u)" -ne 0 ]; then
      echo "Run as root: sudo zapret-test-strategies"
      exit 1
    fi

    state_root="''${ZAPRET_TEST_STATE_DIR:-/run/zapret-discord-youtube-test}"
    runtime_zapret="$state_root/zapret"
    store_zapret="${zapretPackage}/opt/zapret"
    log_dir="''${ZAPRET_TEST_LOG_DIR:-/var/log/zapret-discord-youtube-test}"
    main_was_active=0

    export PATH="${lib.makeBinPath (runtimeDeps ++ [
      pkgs.iputils
      pkgs.lua5_4
      pkgs.systemd
      pkgs.which
    ])}:$PATH"

    cleanup() {
      if [ -x "$runtime_zapret/init.d/sysv/zapret2" ]; then
        "$runtime_zapret/init.d/sysv/zapret2" stop >/dev/null 2>&1 || true
      fi

      if [ "$main_was_active" -eq 1 ]; then
        ${lib.getExe' pkgs.systemd "systemctl"} start zapret-discord-youtube.service >/dev/null 2>&1 || true
      fi
    }
    trap cleanup EXIT

    if ${lib.getExe' pkgs.systemd "systemctl"} is-active --quiet zapret-discord-youtube.service; then
      main_was_active=1
      ${lib.getExe' pkgs.systemd "systemctl"} stop zapret-discord-youtube.service
    fi

    ${lib.getExe' pkgs.coreutils "rm"} -rf -- "$state_root"
    ${lib.getExe' pkgs.coreutils "mkdir"} -p "$state_root" "$log_dir"
    ${lib.getExe' pkgs.coreutils "cp"} -a "$store_zapret" "$runtime_zapret"
    ${lib.getExe' pkgs.coreutils "chmod"} -R u+rwX "$runtime_zapret"

    path_list="$state_root/store-path-files"
    if ${lib.getExe pkgs.gnugrep} -rlZ -- "$store_zapret" "$runtime_zapret" > "$path_list"; then
      ${lib.getExe' pkgs.findutils "xargs"} -0 -r ${lib.getExe pkgs.gnused} -i "s|$store_zapret|$runtime_zapret|g" < "$path_list"
    fi
    ${lib.getExe' pkgs.coreutils "rm"} -f -- "$path_list"

    export ZAPRET_TEST_LOG_DIR="$log_dir"
    export ZAPRET_TEST_CONFIGS_DIR="${zapretPackage}/opt/zapret/configs"
    export ZAPRET_TEST_TARGETS_FILE="${../utils/targets.txt}"
    export ZAPRET_TEST_CONFIG="$runtime_zapret/config"
    export ZAPRET_TEST_IPSET_FILE="$runtime_zapret/hostlists/ipset-all.txt"
    export ZAPRET_TEST_RESTART_CMD="$runtime_zapret/init.d/sysv/zapret2 restart"
    export ZAPRET_TEST_RESTART_TIMEOUT="30"
    export ZAPRET_TEST_RESTART_LOG="$log_dir/restart.log"

    ${lib.getExe pkgs.lua5_4} ${../utils/test-zapret.lua}
    echo "Logs: $log_dir"
  '';
in

{
  imports = [
    (lib.mkRenamedOptionModule
      [ "services" "zapret-discord-youtube" "config" ]
      [ "services" "zapret-discord-youtube" "configName" ]
    )
  ];

  options.services.zapret-discord-youtube = {
    enable = lib.mkEnableOption "zapret DPI bypass for Discord and YouTube";

    configName = lib.mkOption {
      type = lib.types.str;
      default = "general";
      description = "Configuration name to use from strategies directory";
    };

    firewallType = lib.mkOption {
      type = lib.types.enum [ "nftables" "iptables" ];
      default = "nftables";
      description = "Firewall backend (FWTYPE)";
      example = "iptables";
    };

    gameFilter = lib.mkOption {
      type = lib.types.nullOr (lib.types.enum [ "all" "tcp" "udp" "null" ]);
      default = null;
      description = "Game filter mode (null or 'null' = disabled, 'all' = TCP+UDP, 'tcp' = TCP only, 'udp' = UDP only)";
      example = "all";
    };

    youtubeWs = lib.mkOption {
      type = lib.types.nullOr (lib.types.enum [ "ws-disorder" "ws-disorder2" "ws-fake" "disabled" ]);
      default = null;
      description = "YouTube WS mode (null = default ws-disorder, 'disabled' = off)";
      example = "ws-disorder";
    };

    ipv6 = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Включить IPv6 в zapret (DISABLE_IPV6=0). Нужно, если у провайдера есть IPv6 и без него обход не работает";
      example = true;
    };

    activeDiscordFake = lib.mkOption {
      type = lib.types.nullOr (lib.types.either lib.types.path (lib.types.strMatching "[^/]+[.]bin"));
      default = null;
      description = "Fake for Discord UDP: имя .bin из репозитория Flowseal или путь к своему файлу";
      example = "tls_clienthello_4pda_to.bin";
    };

    activeGameFake = lib.mkOption {
      type = lib.types.nullOr (lib.types.either lib.types.path (lib.types.strMatching "[^/]+[.]bin"));
      default = null;
      description = "Fake for game filter UDP: имя .bin из репозитория Flowseal или путь к своему файлу";
      example = "quic_initial_tencent_com.bin";
    };

    listGeneral = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Additional domains to add to list-general.txt";
      example = [
        "example.com"
        "test.org"
        "mysite.net"
      ];
    };

    listExclude = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Additional domains to add to list-exclude.txt";
      example = [
        "ubisoft.com"
        "origin.com"
      ];
    };

    ipsetAll = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Additional IP addresses/subnets to add to ipset-all.txt";
      example = [
        "192.168.1.0/24"
        "10.0.0.1"
      ];
    };

    ipsetExclude = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Additional IP addresses/subnets to add to ipset-exclude.txt";
      example = [ "203.0.113.0/24" ];
    };

    extraHostlists = lib.mkOption {
      type = lib.types.attrsOf (lib.types.listOf lib.types.str);
      default = { };
      description = "Additional hostlist files to create in hostlists directory";
      example = {
        "list-github.txt" = [
          "github.com"
          "raw.githubusercontent.com"
        ];
      };
    };

    extraConfigs = lib.mkOption {
      type = lib.types.attrsOf lib.types.lines;
      default = { };
      description = "Full custom zapret config files to create in configs directory";
      example = {
        "my-custom-config" = ''
          NFQWS2_ENABLE=1
          NFQWS2_OPT="
          --filter-tcp=443 --hostlist="$ZAPRET_BASE/hostlists/list-github.txt" --payload=tls_client_hello --lua-desync=fake:blob=fake_default_tls:tcp_md5
          "
        '';
      };
    };

    nfqwsAppend = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "NFQWS2_OPT rules to append to the selected configName";
      example = [
        ''--filter-tcp=443 --hostlist="$ZAPRET_BASE/hostlists/list-github.txt" --payload=tls_client_hello --lua-desync=fake:blob=fake_default_tls:tcp_md5''
      ];
    };

    derivedConfigs = lib.mkOption {
      type = lib.types.attrsOf (
        lib.types.submodule {
          options = {
            base = lib.mkOption {
              type = lib.types.str;
              description = "Existing config name to copy before appending nfqws2 rules";
              example = "general(ALT)";
            };

            nfqwsAppend = lib.mkOption {
              type = lib.types.listOf lib.types.str;
              default = [ ];
              description = "NFQWS2_OPT rules to append to the copied config";
              example = [
                ''--filter-tcp=443 --hostlist="$ZAPRET_BASE/hostlists/list-github.txt" --payload=tls_client_hello --lua-desync=fake:blob=fake_default_tls:tcp_md5''
              ];
            };
          };
        }
      );
      default = { };
      description = "Configs derived from existing configs with extra NFQWS2_OPT rules appended";
      example = {
        "general(ALT)-github" = {
          base = "general(ALT)";
          nfqwsAppend = [
            ''--filter-tcp=443 --hostlist="$ZAPRET_BASE/hostlists/list-github.txt" --payload=tls_client_hello --lua-desync=fake:blob=fake_default_tls:tcp_md5''
          ];
        };
      };
    };

    testTools.enable = lib.mkEnableOption "strategy testing tools for writable NixOS runtime";
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion =
          lib.all validGeneratedName (
            lib.attrNames cfg.extraHostlists ++ lib.attrNames cfg.extraConfigs ++ lib.attrNames cfg.derivedConfigs
          );
        message = "zapret-discord-youtube generated config and hostlist names must not contain '/', quotes, '$', backticks, backslashes, or newlines";
      }
      {
        assertion = lib.all (entry: validGeneratedName entry.base) (lib.attrValues cfg.derivedConfigs);
        message = "zapret-discord-youtube derivedConfigs.*.base must not contain '/', quotes, '$', backticks, backslashes, or newlines";
      }
    ];

    environment.systemPackages = [ zapretPackage ] ++ lib.optional cfg.testTools.enable testWrapper;

    users.users.tpws = {
      isSystemUser = true;
      group = "tpws";
      description = "Zapret TPWS service user";
    };

    users.groups.tpws = { };

    systemd.services.zapret-discord-youtube = {
      description = "Zapret DPI bypass for Discord and YouTube";
      after = [
        "network-online.target"
        "nss-lookup.target"
      ];
      wants = [ "network-online.target" ];
      wantedBy = [ "multi-user.target" ];

      path = runtimeDeps;

      preStart =
        let
          zapretInit = "${zapretPackage}/opt/zapret/init.d/sysv/zapret2";
        in
        ''
          ${zapretInit} stop || true
        ''
        + lib.optionalString (cfg.firewallType == "iptables") ''
          ${lib.getExe' pkgs.kmod "modprobe"} xt_NFQUEUE 2>/dev/null || true
          ${lib.getExe' pkgs.kmod "modprobe"} xt_connbytes 2>/dev/null || true
          ${lib.getExe' pkgs.kmod "modprobe"} xt_multiport 2>/dev/null || true

          if ! ${pkgs.ipset}/bin/ipset list nozapret >/dev/null 2>&1; then
            ${pkgs.ipset}/bin/ipset create nozapret hash:net
          fi
        '';

      serviceConfig = {
        Type = "forking";
        # без PIDFile systemd теряет nfqws2 и не видит падение
        PIDFile = "/run/nfqws2_1.pid";
        ExecStart = "${zapretPackage}/opt/zapret/init.d/sysv/zapret2 start";
        ExecStop = "${zapretPackage}/opt/zapret/init.d/sysv/zapret2 stop";
        ExecReload = "${zapretPackage}/opt/zapret/init.d/sysv/zapret2 restart";
        Restart = "on-failure";
        RestartSec = "5s";
        TimeoutSec = 30;

        Environment = [
          "ZAPRET_BASE=${zapretPackage}/opt/zapret"
          "PATH=${lib.makeBinPath runtimeDeps}"
        ];

        User = "root";
        Group = "root";

        AmbientCapabilities = [
          "CAP_NET_ADMIN"
          "CAP_NET_RAW"
          "CAP_SYS_MODULE"
        ];
        CapabilityBoundingSet = [
          "CAP_NET_ADMIN"
          "CAP_NET_RAW"
          "CAP_SYS_MODULE"
        ];

        NoNewPrivileges = true;
        PrivateTmp = true;
        ProtectSystem = "strict";
        ProtectHome = true;
        ReadWritePaths = [
          "/proc"
          "/sys"
          "/run"
        ];

        PrivateNetwork = false;
        ProtectKernelTunables = false;
        ProtectKernelModules = false;
        ProtectControlGroups = false;
      };

      unitConfig = {
        StartLimitInterval = "60s";
        StartLimitBurst = 3;
      };
    };

    boot.kernelModules = lib.optionals (cfg.firewallType == "iptables") [
      "xt_NFQUEUE"
      "xt_connbytes"
      "xt_multiport"
    ];

    networking.firewall.extraCommands = lib.optionalString (cfg.firewallType == "iptables") ''
      if ! ${lib.getExe pkgs.ipset} list nozapret >/dev/null 2>&1; then
        ${lib.getExe pkgs.ipset} create nozapret hash:net
      fi
    '';
  };
}

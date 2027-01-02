"""Integration checks in /tmp with stub nfqws and init service; no router writes."""
import fcntl
import os
from pathlib import Path
import shutil
import signal
import stat
import subprocess
import tempfile
import time

source = Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory(prefix='zapret-test-') as tmp:
    root = Path(tmp)
    project = root / 'project'
    project.mkdir()
    for name in ('install.sh', 'setup.sh', 'utils-zapret.sh', 'strategies', 'lua', 'hostlists', 'openwrt'):
        src = source / name
        if src.is_dir():
            shutil.copytree(src, project / name)
        else:
            shutil.copy2(src, project / name)
    target = root / 'zapret'
    (target / 'nfq2').mkdir(parents=True)
    (target / 'lua').mkdir()
    for name in ('zapret-lib.lua', 'zapret-antidpi.lua', 'zapret-auto.lua'):
        (target / 'lua' / name).touch()
    service = root / 'service'
    service.write_text(f'''#!/bin/sh
echo "$1" >> "{root}/service.log"
case "$1" in
    restart)
        [ -z "${{ZAPRET_CONFIG:-}}" ] || echo "$ZAPRET_CONFIG" >> "{root}/service.log"
        if [ -f "{root}/pause-restart" ]; then
            rm "{root}/pause-restart"
            touch "{root}/restarting"
            sleep 30
        fi
        [ ! -e "{root}/reject-restart" ] &&
            {{ [ -z "${{ZAPRET_CONFIG:-}}" ] || [ -s "$ZAPRET_CONFIG" ]; }};;
    running) [ ! -e "{root}/reject-running" ];;
esac
''')
    service.chmod(0o755)
    nfqws = target / 'nfq2/nfqws2'
    nfqws.write_text(f'''#!/bin/sh
[ "$1" = --dry-run ] && [ "$2" = "--qnum=${{EXPECTED_QNUM:-300}}" ] &&
    [ ! -e "{root}/reject-config" ] || exit 1
for option; do
    case "$option" in
        --hostlist=/*|--hostlist-exclude=/*|--ipset=/*|--ipset-exclude=/*)
            [ -r "${{option#*=}}" ] || exit 1;;
        --blob=*:@/*|--lua-init=@/*)
            [ -r "${{option#*@}}" ] || exit 1;;
    esac
done
''')
    nfqws.chmod(0o755)
    common = project / 'openwrt/common.sh'
    common.write_text(common.read_text()
                      .replace('ZAPRET_DIR=${ZAPRET_DIR:-/opt/zapret2}', f'ZAPRET_DIR={target}')
                      .replace('SERVICE=/etc/init.d/zapret2', f'SERVICE={service}')
                      .replace('/var/run/zapret-configs', str(root / 'state'))
                      + '\nrequire_router() { :; }\nprepare_downloads() { :; }\nfetch() { echo fake > "$2"; }\n')
    def run(*args, ok=True, variables=None, entry='install.sh'):
        result = subprocess.run(['sh', str(project / entry), *args], capture_output=True, text=True,
                                umask=0o077, env=dict(os.environ, **(variables or {})))
        assert (result.returncode == 0) == ok, result.stdout + result.stderr
        return result
    (target / 'config').write_text('# original\n')
    (target / 'config.router').write_text('OPENWRT_LAN="lan guest"\n')
    (target / 'hostlists').mkdir()
    user = target / 'hostlists/list-general-user.txt'
    user.write_text('my.example\n')
    run('general (SIMPLE FAKE)')
    assert user.read_text() == 'my.example\n'
    assert (target / 'config.backup').read_text() == '# original\n'
    for file in [target / 'hostlists/list-google.txt', *list((target / 'files/fake').glob('*'))]:
        assert stat.S_IMODE(file.stat().st_mode) == 0o644
    config = (target / 'config').read_text()
    assert config.index('NFQWS2_OPT="') < config.index('YOUTUBE_WS_FILE=')
    assert 'FWTYPE=iptables' not in config
    assert 'OPENWRT_LAN="lan guest"' in config
    hook = target / 'init.d/openwrt/custom.d/50-wssize.sh'
    assert hook.read_text() == (source / 'openwrt/custom.d/50-wssize.sh').read_text()
    assert stat.S_IMODE(hook.stat().st_mode) == 0o644
    # Match the upstream service queue default and honour a router override.
    (target / 'config.router').write_text('OPENWRT_LAN="lan guest"\nQNUM=321\n')
    os.environ['EXPECTED_QNUM'] = '321'
    run('general')
    config = (target / 'config').read_text()
    previous_backup = (target / 'config.backup').read_text()
    game = target / 'hostlists/.game_filter.enabled'
    game.touch()
    assert 'unknown game filter mode' in run('--check', 'general').stderr
    game.write_text('tcp\n')
    trial = root / 'state/scan'
    trial.mkdir(parents=True, exist_ok=True)
    pointer = root / 'project-pointer'
    pointer.write_text(f'{project}\n')
    jshn = root / 'jshn.sh'
    jshn.write_text('json_init() { :; }\njson_add_string() { echo "$2"; }\njson_dump() { :; }\n')
    rpc = project / 'openwrt/luci/root/usr/libexec/rpcd/zapret-configs'
    rpc.write_text(rpc.read_text()
                   .replace('/usr/share/libubox/jshn.sh', str(jshn))
                   .replace('/var/run/zapret-configs', str(trial.parent))
                   .replace('/etc/zapret-configs-project', str(pointer))
                   .replace('/opt/zapret2', str(target))
                   .replace('/etc/init.d/zapret2', str(service)))
    with (trial.parent / 'config.lock').open('w') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        result = subprocess.run(['sh', rpc, 'call', 'scan_begin'], capture_output=True, text=True, check=True)
        assert 'Дождитесь завершения' in result.stdout and not (trial / 'token').exists()
    (trial / 'token').touch()
    for args in [('switch', 'general'), ('stop',), ('restore',), ('game', 'udp')]:
        assert 'перебора' in run(*args, ok=False, entry='utils-zapret.sh').stderr
    run('general (SIMPLE FAKE)', variables={'ZAPRET_TRIAL_DIR': str(trial)})
    (trial / 'token').unlink()
    assert (trial / 'config').read_text().startswith('# general (SIMPLE FAKE)\n')
    assert str(trial / 'config') in (root / 'service.log').read_text().splitlines()
    assert (target / 'config').read_text() == config
    assert (target / 'config.backup').read_text() == previous_backup
    assert game.read_text() == 'tcp\n'
    (trial / 'token').write_text('test-token\n')
    jshn.write_text(jshn.read_text()
                    + 'json_load() { :; }\njson_get_var() { token=test-token; }\njson_add_boolean() { echo "$1:$2"; }\n')
    (root / 'reject-restart').touch()
    reply = subprocess.run(['sh', rpc, 'call', 'scan_end'], input='{}', text=True, capture_output=True, check=True)
    assert 'accepted:1' in reply.stdout
    result_file = trial.parent / 'result'
    for _ in range(100):
        if result_file.exists() and result_file.stat().st_size:
            break
        time.sleep(.02)
    assert result_file.read_text() == '1\n' and not trial.exists()
    (root / 'reject-restart').unlink()
    run('start', entry='utils-zapret.sh')

    (root / 'reject-config').touch()
    active_list = target / 'hostlists/list-google.txt'
    active_list.write_text('live.example\n')
    fake = target / 'files/fake/ACTIVE_DISCORD_UDP.bin'
    fake.unlink()
    run('--check', 'general', ok=False)
    run('general', 'udp', ok=False)
    assert active_list.read_text() == 'live.example\n'
    assert not fake.exists()
    assert (target / 'config').read_text() == config
    assert (target / 'config.backup').read_text() == previous_backup
    assert game.read_text() == 'tcp\n'
    (root / 'reject-config').unlink()
    run('--check', 'general')
    assert active_list.read_text() == 'live.example\n'
    assert not fake.exists()
    (root / 'reject-restart').touch()
    hook.write_text('# previous hook\n')
    lua_override = target / 'lua/wssize-retry.lua'
    lua_previous = root / 'previous-lua'
    lua_previous.write_text('-- previous Lua\n')
    lua_override.unlink()
    lua_override.symlink_to(lua_previous)
    run('general', 'udp', ok=False)
    assert (target / 'config').read_text() == config
    assert (target / 'config.backup').read_text() == previous_backup
    assert game.read_text() == 'tcp\n'
    assert active_list.read_text() == 'live.example\n'
    assert hook.read_text() == '# previous hook\n'
    assert lua_override.is_symlink() and lua_override.resolve() == lua_previous
    assert not fake.exists()
    (root / 'reject-restart').unlink()
    (root / 'reject-running').touch()
    run('general (SIMPLE FAKE)', 'udp', ok=False)
    run('restore', ok=False, entry='utils-zapret.sh')
    run('game', 'udp', ok=False, entry='utils-zapret.sh')
    assert (target / 'config').read_text() == config
    assert (target / 'config.backup').read_text() == previous_backup
    assert game.read_text() == 'tcp\n'
    (root / 'reject-running').unlink()

    (root / 'pause-restart').touch()
    restore = subprocess.Popen(['sh', project / 'utils-zapret.sh', 'restore'], start_new_session=True,
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try:
        for _ in range(100):
            if (root / 'restarting').exists():
                break
            time.sleep(.02)
        assert (root / 'restarting').exists()
        assert (target / 'config').read_text() == previous_backup
    finally:
        if restore.poll() is None:
            os.killpg(restore.pid, signal.SIGTERM)
        restore.wait(timeout=5)
    assert restore.returncode != 0
    assert (target / 'config').read_text() == config

    (root / 'restarting').unlink()
    (root / 'pause-restart').touch()
    interrupted = subprocess.Popen(['sh', project / 'install.sh', 'general (ALT)', 'udp'],
                                   start_new_session=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try:
        for _ in range(100):
            if (root / 'restarting').exists():
                break
            time.sleep(.02)
        assert (root / 'restarting').exists()
        assert (target / 'config').read_text().startswith('# general (ALT)\n')
    finally:
        if interrupted.poll() is None:
            os.killpg(interrupted.pid, signal.SIGKILL)
        interrupted.wait(timeout=5)
    journals = [path for path in target.glob('.configure.*') if (path / 'changes').exists()]
    assert interrupted.returncode == -signal.SIGKILL and len(journals) == 1
    # Repeat recovery after one entry had already been restored.
    (journals[0] / 'previous/config').replace(target / 'config')
    run('start', entry='utils-zapret.sh')
    assert (target / 'config').read_text() == config
    assert (target / 'config.backup').read_text() == previous_backup
    assert game.read_text() == 'tcp\n' and hook.read_text() == '# previous hook\n'
    assert not journals[0].exists()
    completed = target / '.configure.completed'
    (completed / 'previous').mkdir(parents=True)
    (completed / 'previous/config').write_text('# earlier config\n')
    (completed / 'changes').write_text('+config\n')
    (completed / 'committed').touch()
    run('start', entry='utils-zapret.sh')
    assert (target / 'config').read_text() == config and not completed.exists()

    run('game', 'udp', entry='utils-zapret.sh')
    assert game.read_text() == 'udp\n'
    run('general', 'all')
    assert game.read_text() == 'all\n'
    run('general', 'off')
    assert not game.exists()
    run('general', 'invalid', ok=False)
    run('../general', ok=False)
    for strategy in (project / 'strategies').iterdir():
        if strategy.is_file() and strategy.name != 'config.base':
            run(strategy.name)

    legacy = root / 'legacy'
    legacy_log = root / 'legacy.log'
    legacy.write_text(f'#!/bin/sh\necho "$1" >> "{legacy_log}"\n')
    legacy.chmod(0o755)
    (root / 'luci').mkdir()
    (project / 'install-luci.sh').write_text('exit 1\n')
    setup = project / 'setup.sh'
    setup.write_text(setup.read_text()
                     .replace('/opt/zapret', str(root / 'legacy-dir'))
                     .replace('/etc/init.d/zapret', str(legacy))
                     .replace('/usr/share/luci/menu.d', str(root / 'luci'))
                     .replace('/etc/init.d/rpcd', str(service)))
    log = root / 'service.log'
    log.write_text('')
    result = run(entry='setup.sh', ok=False)
    assert 'Zapret2 запущен' in result.stderr
    assert 'disable' in legacy_log.read_text().splitlines() and 'stop' in legacy_log.read_text().splitlines()
    assert 'start' not in legacy_log.read_text().splitlines()
    assert not {'stop', 'disable', 'enable'}.intersection(log.read_text().splitlines())

    upstream = root / 'upstream'
    (upstream / 'nfq2').mkdir(parents=True)
    saved_nfqws = nfqws.rename(upstream / 'nfq2/nfqws2')
    (upstream / 'install_easy.sh').write_text(f'cp "{saved_nfqws}" "{nfqws}"\n')
    legacy.unlink()
    (project / 'install-luci.sh').write_text('exit 0\n')
    log.write_text('')
    (root / 'reject-config').touch()
    run(str(upstream), entry='setup.sh', ok=False)
    pending = target.with_suffix('.setup-pending')
    assert nfqws.exists() and pending.exists()
    assert 'enable' not in log.read_text().splitlines()
    (root / 'reject-config').unlink()
    run(entry='setup.sh')
    assert not pending.exists()
    run(entry='setup.sh')
    assert log.read_text().splitlines().count('enable') == 1

    nfqws.unlink()
    (target / 'config.router').unlink()
    legacy_config = root / 'legacy-dir'
    legacy_config.mkdir()
    (legacy_config / 'config').write_text('# general\nFWTYPE=iptables\n')
    (legacy_config / 'config.router').write_text('OPENWRT_LAN="lan guest"\nQNUM=321\n')
    legacy.write_text('#!/bin/sh\nexit 0\n')
    legacy.chmod(0o755)
    bin_dir = root / 'bin'
    bin_dir.mkdir()
    fw4 = bin_dir / 'fw4'
    fw4.write_text('#!/bin/sh\nexit 0\n')
    fw4.chmod(0o755)
    run(str(upstream), entry='setup.sh', variables={'PATH': str(bin_dir) + ':' + os.environ['PATH']})
    assert 'FWTYPE=iptables' not in (target / 'config.router').read_text()
    assert 'OPENWRT_LAN="lan guest"' in (target / 'config.router').read_text()
    assert 'FWTYPE=nftables' in (target / 'config').read_text()
    print('PASS: scan recovery, rollback after signals, setup retry and firewall4 migration')

    router = target / 'config.router'
    defaults = router.read_text()
    live = target / 'config'
    assert 'FW_EXTRA_PRE=' not in live.read_text()
    env = {'PATH': str(bin_dir) + ':' + os.environ['PATH']}
    (target / 'common').mkdir()
    (target / 'common/nft.sh').write_text('nft add rule inet zapret2 postnat $FW_EXTRA_PRE "$@"\n')
    nft = bin_dir / 'nft'
    nft.write_text('#!/bin/sh\n[ "$1" = --check ] && [ -z "$REJECT_NFT" ]\n')
    nft.chmod(0o755)
    router.write_text(defaults + 'DISABLE_IPV6=0\nZAPRET_CLIENTS="192.168.1.10 192.168.1.20 192.168.1.10"')
    run('general', 'all', variables=env)
    filtered = live.read_text()
    rule = 'ct original ip saddr { 192.168.1.10, 192.168.1.20 }'
    settings = subprocess.check_output(['sh', '-c',
        'ZAPRET_BASE=$1; . "$1/config"; echo "$DISABLE_IPV6 $FW_EXTRA_PRE"', 'sh', target], text=True)
    assert settings.strip() == '1 ' + rule
    assert 'из браузера' in subprocess.check_output(['sh', rpc, 'call', 'scan_run'], text=True)
    trial.mkdir(exist_ok=True)
    (trial / 'token').touch()
    run('general (ALT)', variables=dict(env, ZAPRET_TRIAL_DIR=str(trial)))
    (trial / 'token').unlink()
    assert rule in (trial / 'config').read_text()
    run('general', ok=False, variables=dict(env, REJECT_NFT='1'))
    for value in ('192.168.1.10 10.0.0.256', '1.2.3', '010.0.0.1', '1.2.3.4/8', ' ', '1.2.3.4 } accept'):
        router.write_text(defaults + f'ZAPRET_CLIENTS="{value}"\n')
        assert 'ZAPRET_CLIENTS' in run('general', ok=False, variables=env).stderr
    router.write_text(defaults + 'FWTYPE=iptables\nZAPRET_CLIENTS=192.168.1.10\n')
    run('general', ok=False, variables=env)
    assert live.read_text() == filtered
    router.write_text(defaults + 'ZAPRET_CLIENTS=""\n')
    run('general', variables=env)
    assert 'FW_EXTRA_PRE=' not in live.read_text()
    print('PASS: IPv4 client selection, trial, validation and opt-out')

    jshn.write_text(jshn.read_text() + '''
json_get_var() {
    case "$2" in
        strategy) strategy=general;;
        game) game=off;;
        clients) clients=$TEST_CLIENTS;;
    esac
}
''')
    def apply_clients(value, ok=True):
        response = subprocess.check_output(['sh', rpc, 'call', 'apply'], input='{}', text=True,
                                           env=dict(os.environ, **env, TEST_CLIENTS=value))
        assert 'accepted:1' in response, response
        with (trial.parent / 'lock').open('r') as lock:
            fcntl.flock(lock, fcntl.LOCK_SH)
            assert result_file.read_text().strip() == ('0' if ok else '1'), (trial.parent / 'output').read_text()

    apply_clients('192.168.1.10 192.168.1.20')
    saved = router.read_text()
    assert saved == defaults + 'ZAPRET_CLIENTS="192.168.1.10 192.168.1.20"\n'
    assert rule in live.read_text()
    apply_clients('')
    assert router.read_text() == saved and rule in live.read_text()
    for invalid in ['10.0.0.999', ' ', '192.168.1.10\nX=1', f'$(touch {root}/injected)']:
        apply_clients(invalid, ok=False)
    assert not (root / 'injected').exists()
    (root / 'reject-running').touch()
    apply_clients('all', ok=False)
    (root / 'reject-running').unlink()
    assert router.read_text() == saved and rule in live.read_text()
    apply_clients('all')
    assert router.read_text() == defaults + 'ZAPRET_CLIENTS=""\n'
    assert 'FW_EXTRA_PRE=' not in live.read_text()
    print('PASS: LuCI device settings, validation and rollback')

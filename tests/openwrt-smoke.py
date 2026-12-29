"""Integration checks in /tmp with stub nfqws and init service; no router writes."""
import os
from pathlib import Path
import shutil
import stat
import subprocess
import tempfile

source = Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory(prefix='zapret-test-') as tmp:
    root = Path(tmp)
    project = root / 'project'
    project.mkdir()
    for name in ('install.sh', 'utils-zapret.sh', 'strategies', 'lua', 'hostlists', 'openwrt'):
        src = source / name
        if src.is_dir():
            shutil.copytree(src, project / name)
        else:
            shutil.copy2(src, project / name)
    target = root / 'zapret'
    (target / 'nfq2').mkdir(parents=True)
    (target / 'lua').mkdir()
    service = root / 'service'
    service.write_text('#!/bin/sh\n[ ! -e "' + str(root / 'reject-restart') + '" ]\n')
    service.chmod(0o755)
    nfqws = target / 'nfq2/nfqws2'
    nfqws.write_text('#!/bin/sh\n[ "$1" = --dry-run ] && [ "$2" = "--qnum=${EXPECTED_QNUM:-300}" ] && [ ! -e "' + str(root / 'reject-config') + '" ]\n')
    nfqws.chmod(0o755)
    common = project / 'openwrt/common.sh'
    common.write_text(common.read_text().replace('ZAPRET_DIR=${ZAPRET_DIR:-/opt/zapret2}', f'ZAPRET_DIR={target}').replace('SERVICE=/etc/init.d/zapret2', f'SERVICE={service}') + '\nrequire_router() { :; }\nfetch() { echo fake > "$2"; }\n')
    # Rewrite fixture paths, including the payload discovery pattern.
    for path in [project / 'install.sh', *list((project / 'strategies').rglob('*'))]:
        if path.is_file():
            path.write_text(path.read_text().replace('/opt/zapret2', str(target)))
    def run(*args, ok=True, variables=None):
        result = subprocess.run(['sh', str(project / 'install.sh'), *args], capture_output=True, text=True,
                                umask=0o077, env=dict(os.environ, **(variables or {})))
        assert (result.returncode == 0) == ok, result.stdout + result.stderr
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
    game.write_text('tcp\n')
    trial = root / 'trial'
    trial.mkdir()
    run('general (SIMPLE FAKE)', variables={'ZAPRET_TRIAL_DIR': str(trial)})
    assert (trial / 'config').read_text().startswith('# general (SIMPLE FAKE)\n')
    assert (target / 'config').read_text() == config
    assert (target / 'config.backup').read_text() == previous_backup
    assert game.read_text() == 'tcp\n'
    (root / 'reject-config').touch()
    run('general', 'udp', ok=False)
    assert (target / 'config').read_text() == config
    assert (target / 'config.backup').read_text() == previous_backup
    assert game.read_text() == 'tcp\n'
    (root / 'reject-config').unlink()
    (root / 'reject-restart').touch()
    run('general', 'udp', ok=False)
    assert (target / 'config').read_text() == config
    assert (target / 'config.backup').read_text() == previous_backup
    assert game.read_text() == 'tcp\n'
    (root / 'reject-restart').unlink()
    run('general', 'all')
    assert game.read_text() == 'all\n'
    run('general', 'off')
    assert not game.exists()
    run('general', 'invalid', ok=False)
    run('../general', ok=False)
    for strategy in (project / 'strategies').iterdir():
        if strategy.is_file() and strategy.name != 'config.base':
            run(strategy.name)
    print('PASS: all current strategies render; user lists, overrides, validation failure and restart rollback')

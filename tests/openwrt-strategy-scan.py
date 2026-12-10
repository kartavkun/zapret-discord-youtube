"""Verify router-side ranking without fetching anything from the network."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

source = Path(__file__).resolve().parents[1] / 'openwrt/test-strategies.sh'
with tempfile.TemporaryDirectory(prefix='zapret-router-scan-') as tmp:
    root = Path(tmp)
    (root / 'openwrt').mkdir()
    shutil.copy2(source, root / 'openwrt/test-strategies.sh')
    (root / 'scan').mkdir()
    (root / 'bin').mkdir()
    (root / 'install.sh').write_text(
        '#!/bin/sh\n'
        'case "$1" in\n'
        '  --list) printf "%s\\n" first broken "best strategy";;\n'
        '  broken) exit 1;;\n'
        '  *) echo "$1" > "$ZAPRET_TRIAL_DIR/candidate";;\n'
        'esac\n'
    )
    curl = root / 'bin/curl'
    curl.write_text('#!/bin/sh\n[ "$(cat "$TRIAL/candidate")" = "best strategy" ] || '
                    'case "$*" in *"http://"*) exit 0;; *) exit 1;; esac\n')
    curl.chmod(0o755)
    env = dict(os.environ, PATH=str(root / 'bin') + ':' + os.environ['PATH'], TRIAL=str(root / 'scan'))
    result = subprocess.run(['sh', str(root / 'openwrt/test-strategies.sh'), str(root / 'scan')],
                            env=env, capture_output=True, text=True, check=True)
    assert result.stdout.splitlines()[1:] == [
        '18/18 · best strategy', ' 6/18 · first', 'ошибка запуска · broken',
    ], result.stdout
    assert (root / 'scan/progress').read_text() == '3/3 · best strategy\n'
    print('PASS: router-side full sweep, score ranking, progress and rejected strategies')

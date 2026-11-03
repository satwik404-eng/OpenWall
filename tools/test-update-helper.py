"""Exercise the production Mac replacement script in an isolated fake Applications tree."""
from pathlib import Path
import os
import subprocess
import tempfile

original = Path('Resources/install-update.sh').read_text()
for fail_launch in [False, True]:
    with tempfile.TemporaryDirectory(prefix='openwall-helper-test-') as temp:
        root = Path(temp)
        app = root / 'Applications/OpenWall.app'
        cache = root / 'Caches'
        staged = cache / 'Updates/OpenWall.app'
        media = root / 'UserData/Media/imported.mp4'
        media.parent.mkdir(parents=True)
        media.write_bytes(b'imported video must remain exactly here')
        library = root / 'UserData/library.json'
        library.write_text('{"playlist":["imported.mp4"]}')
        for path, text in [(app, 'old version'), (staged, 'new version')]:
            path.mkdir(parents=True)
            (path/'version.txt').write_text(text)
        fake_codesign = root/'codesign'
        fake_codesign.write_text('#!/bin/sh\nexit 0\n')
        fake_open = root/'open'
        fake_open.write_text('#!/bin/sh\n' + ('exit 1\n' if fail_launch else f"printf 2.0.0 > '{cache}/launched-version.txt'\n"))
        fake_codesign.chmod(0o755); fake_open.chmod(0o755)
        script = root/'helper.sh'
        script.write_text(original.replace('/Applications/OpenWall.app', str(app)).replace('/usr/bin/codesign', str(fake_codesign)).replace('/usr/bin/open', str(fake_open)).replace('sleep 1', 'sleep 0.01'))
        result = subprocess.run(['/bin/sh', str(script), '999999999', str(staged), str(app), '2.0.0', str(cache)])
        assert media.read_bytes() == b'imported video must remain exactly here'
        assert library.read_text() == '{"playlist":["imported.mp4"]}'
        if fail_launch:
            assert result.returncode != 0
            assert (app/'version.txt').read_text() == 'old version'
            print('PASS: failed launch rolls back the application; imported media and library remain unchanged')
        else:
            assert result.returncode == 0
            assert (app/'version.txt').read_text() == 'new version'
            assert not Path(str(app)+'.previous').exists()
            assert not (cache/'Updates').exists()
            print('PASS: confirmed update replaces the app and removes the old bundle/staging; imported media and library remain unchanged')

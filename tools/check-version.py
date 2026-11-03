from pathlib import Path
import plistlib
import re
import xml.etree.ElementTree as ET
version = Path('version.txt').read_text().strip()
assert re.fullmatch(r'\d+\.\d+\.\d+', version), 'Expected a stable major.minor.patch version'
for path in ['Resources/Info.plist', 'ScreenSaver/Info.plist']:
    assert plistlib.loads(Path(path).read_bytes())['CFBundleShortVersionString'] == version, path
assert ET.parse('Windows/OpenWall.Windows.csproj').findtext('.//Version') == version
print('All app and screen-saver versions match', version)

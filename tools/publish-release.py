"""Publish verified installers, then retain only the latest stable release.

GitHub Releases is the app's release database. Source tags/history are retained.
A failed build/upload/public verification never removes the previous release.
"""
from pathlib import Path
import argparse
import hashlib
import json
import os
import re
import time
import urllib.error
import urllib.parse
import urllib.request

REPO = 'satwik404-eng/OpenWall'
REQUIRED = {
    'OpenWall-macOS-arm64.dmg': ('macos', 'arm64'),
    'OpenWall-Windows-x64-Setup.exe': ('windows', 'x64'),
    'OpenWall-Windows-arm64-Setup.exe': ('windows', 'arm64'),
}
NOTES = 'A new dark studio interface, previous/next wallpaper controls, shuffle, and an in-app updater with silent offline checks, reconnect refresh and a five-hour update cycle.'


def api(path, method='GET', data=None, raw=False):
    url = path if path.startswith('https://') else 'https://api.github.com/repos/' + REPO + path
    headers = {'Accept': 'application/vnd.github+json', 'User-Agent': 'OpenWall-Release', 'X-GitHub-Api-Version': '2022-11-28'}
    token = os.environ.get('GH_TOKEN') or os.environ.get('GITHUB_TOKEN')
    if token:
        headers['Authorization'] = 'Bearer ' + token
    if data is not None:
        if raw:
            headers['Content-Type'] = 'application/octet-stream'
        else:
            headers['Content-Type'] = 'application/json'
            data = json.dumps(data).encode()
    request = urllib.request.Request(url, data=data, headers=headers, method=method)
    with urllib.request.urlopen(request, timeout=600) as response:
        body = response.read()
        return json.loads(body) if body else None


def hash_file(path):
    digest = hashlib.sha256()
    with path.open('rb') as source:
        for chunk in iter(lambda: source.read(1024 * 1024), b''):
            digest.update(chunk)
    return digest.hexdigest()


def upload(release, path):
    existing = next((a for a in release['assets'] if a['name'] == path.name), None)
    if existing:
        # Only index/checksum files can be updated on a published release.
        if path.name in REQUIRED and not release['draft']:
            raise RuntimeError('Never replace a published installer in place; publish a new version')
        api('/releases/assets/' + str(existing['id']), 'DELETE')
    url = release['upload_url'].split('{')[0] + '?name=' + urllib.parse.quote(path.name)
    asset = api(url, 'POST', path.read_bytes(), raw=True)
    assert asset['size'] == path.stat().st_size, 'Incomplete upload'
    release['assets'] = [a for a in release['assets'] if a['name'] != path.name] + [asset]


def verify_public(manifest):
    for asset in manifest['assets']:
        for attempt in range(4):
            try:
                req = urllib.request.Request(asset['url'], headers={'User-Agent': 'OpenWall-Release-Verifier', 'Cache-Control': 'no-cache'})
                digest = hashlib.sha256(); size = 0
                with urllib.request.urlopen(req, timeout=600) as response:
                    for chunk in iter(lambda: response.read(1024 * 1024), b''):
                        digest.update(chunk); size += len(chunk)
                assert digest.hexdigest() == asset['sha256'] and size == asset['size'], asset['name']
                print('Verified public download:', asset['name'])
                break
            except (urllib.error.URLError, AssertionError):
                if attempt == 3: raise
                time.sleep(4 * (attempt + 1))


def releases():
    page = 1
    while True:
        batch = api('/releases?per_page=100&page=' + str(page))
        yield from batch
        if len(batch) < 100: break
        page += 1


def version_of(tag):
    value = tag.removeprefix('v')
    return tuple(map(int, value.split('.'))) if re.fullmatch(r'\d+\.\d+\.\d+', value) else None


def prune(current):
    version = version_of(current['tag_name'])
    removed = []
    for release in releases():
        other = version_of(release['tag_name'])
        if release['id'] == current['id'] or release['draft'] or release['prerelease'] or other is None or other >= version:
            continue
        # Explicitly authorized latest-only policy; all new installers were verified first.
        for asset in release['assets']:
            api('/releases/assets/' + str(asset['id']), 'DELETE')
        api('/releases/' + str(release['id']), 'DELETE')
        removed.append(release['tag_name'])
    print('Removed superseded release records/assets:', ', '.join(removed) or 'none')
    return removed


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--index-tag', help='Index installers manually uploaded to an already published release')
    args = parser.parse_args()
    version = args.index_tag.removeprefix('v') if args.index_tag else Path('version.txt').read_text().strip()
    assert version_of('v' + version) is not None
    tag = 'v' + version
    folder = Path('release'); folder.mkdir(exist_ok=True)
    try:
        release = api('/releases/tags/' + tag)
    except urllib.error.HTTPError as error:
        if error.code != 404 or args.index_tag: raise
        release = api('/releases', 'POST', {'tag_name': tag, 'target_commitish': os.environ.get('GITHUB_SHA', 'main'), 'name': 'OpenWall ' + version + ' — Studio UI & In-app Updater', 'body': Path('packaging/RELEASE-NOTES.md').read_text(), 'draft': True, 'prerelease': False})
    if args.index_tag:
        # Index only a complete newest stable release; never prune on a partial upload.
        assert not release['draft'] and not release['prerelease']
        newest = max((version_of(r['tag_name']) for r in releases() if not r['draft'] and not r['prerelease'] and version_of(r['tag_name']) is not None))
        assert version_of(tag) == newest, 'This is not the latest stable release'
        names = {a['name']: a for a in release['assets']}
        if not REQUIRED.keys() <= names.keys():
            print('Waiting for all Mac and Windows installers; previous release remains available.')
            return
        for name in REQUIRED:
            req = urllib.request.Request(names[name]['browser_download_url'], headers={'User-Agent':'OpenWall-Release'})
            with urllib.request.urlopen(req, timeout=600) as response, (folder/name).open('wb') as target:
                while chunk := response.read(1024 * 1024): target.write(chunk)
    elif not release['draft']:
        # CI on later source changes must not rewrite an existing public version.
        latest = api('/releases/latest')
        if latest['id'] != release['id']:
            print('A newer stable release is already published; no older assets will be republished.')
            return
        index = 'https://github.com/' + REPO + '/releases/download/' + tag + '/update-manifest.json'
        with urllib.request.urlopen(urllib.request.Request(index, headers={'User-Agent':'OpenWall-Release'}), timeout=60) as response:
            existing_manifest = json.load(response)
        assert existing_manifest['version'] == version
        verify_public(existing_manifest)
        prune(release)
        print('Existing public version verified. Increment version.txt and platform version fields for the next release.')
        return
    for name in REQUIRED:
        path = folder / name
        assert path.exists() and path.stat().st_size > 1024, 'Missing installer: ' + name
        if name.endswith('.exe'): assert path.read_bytes()[:2] == b'MZ', 'Invalid Windows installer'
        if not args.index_tag: upload(release, path)
    manifest = {'version': version, 'notes': NOTES, 'assets': [
        {'name': name, 'platform': platform, 'arch': arch, 'url': f'https://github.com/{REPO}/releases/download/{tag}/{name}', 'size': (folder/name).stat().st_size, 'sha256': hash_file(folder/name)}
        for name, (platform, arch) in REQUIRED.items()
    ]}
    manifest_path = folder/'update-manifest.json'
    manifest_path.write_text(json.dumps(manifest, indent=2)+'\n')
    sums = folder/'SHA256SUMS.txt'
    sums.write_text(''.join(a['sha256']+'  '+a['name']+'\n' for a in manifest['assets']) + hash_file(manifest_path)+'  update-manifest.json\n')
    upload(release, manifest_path); upload(release, sums)
    if release['draft']:
        release = api('/releases/'+str(release['id']), 'PATCH', {'draft': False, 'make_latest': 'true'})
    verify_public(manifest)
    # Verify the exact public index clients will use before removing fallback assets.
    index_url = f'https://github.com/{REPO}/releases/latest/download/update-manifest.json'
    with urllib.request.urlopen(urllib.request.Request(index_url,headers={'User-Agent':'OpenWall-Release-Verifier'}), timeout=60) as response:
        assert json.load(response) == manifest, 'Public latest index mismatch'
    removed = prune(release)
    (folder/'release-report.json').write_text(json.dumps({'version': version, 'release': release['html_url'], 'verified': [a['name'] for a in manifest['assets']], 'removed': removed},indent=2)+'\n')

if __name__ == '__main__': main()

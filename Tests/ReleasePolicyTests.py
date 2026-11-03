import importlib.util
from pathlib import Path
spec = importlib.util.spec_from_file_location('release_policy', 'tools/publish-release.py')
policy = importlib.util.module_from_spec(spec); spec.loader.exec_module(policy)
assert policy.version_of('v2.10.0') > policy.version_of('v2.9.0')
assert policy.version_of('v2.0.0-beta') is None
assert policy.version_of('../2.0.0') is None
records = [
    {'id':1,'tag_name':'v1.4.0','draft':False,'prerelease':False,'assets':[{'id':10},{'id':11}]},
    {'id':2,'tag_name':'v2.0.0','draft':False,'prerelease':False,'assets':[{'id':20}]},
    {'id':3,'tag_name':'v2.1.0','draft':True,'prerelease':False,'assets':[{'id':30}]},
    {'id':4,'tag_name':'v2.1.0-beta','draft':False,'prerelease':True,'assets':[{'id':40}]},
]
calls=[]
policy.releases=lambda: iter(records)
policy.api=lambda path,method='GET',data=None,raw=False:calls.append((method,path))
assert policy.prune(records[1]) == ['v1.4.0']
assert calls == [('DELETE','/releases/assets/10'),('DELETE','/releases/assets/11'),('DELETE','/releases/1')]
assert set(policy.REQUIRED)=={'OpenWall-macOS-arm64.dmg','OpenWall-Windows-x64-Setup.exe','OpenWall-Windows-arm64-Setup.exe'}
source=Path('tools/publish-release.py').read_text()
assert source.index('verify_public(manifest)\n') < source.index('removed = prune(release)')
print('PASS: complete-platform requirement, verified-before-prune order, latest-only records/assets, future drafts and source history preserved')

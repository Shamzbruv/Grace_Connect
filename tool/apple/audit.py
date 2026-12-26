"""Inventory tracked iOS resources, dependencies and platform branches. Never print secrets."""
from pathlib import Path
from collections import Counter
import subprocess, json, re, plistlib, xml.etree.ElementTree as ET, wave
from urllib.parse import urlparse,unquote

def tracked(*paths):
    return [Path(x) for x in subprocess.check_output(['git','ls-files',*paths],text=True).splitlines()]

files = tracked('ios')
out=['# Apple build inventory', '', 'Rebuild with `python3 tool/apple/audit.py` after Flutter dependency resolution. Presence checks do not certify runtime behavior, SDK signatures or permission flows.', '', '## iOS files','']
for path in files:
    data=path.read_bytes()
    kind=path.suffix
    assert data and b'com.example.graceconnect' not in data and b'BEGIN PRIVATE KEY' not in data, path
    check='source or configuration'
    if kind in ['.plist','.entitlements','.xcprivacy']:
        plistlib.loads(data)
        check='property list parsed'
    elif kind in ['.storyboard','.xcscheme','.xcworkspacedata']:
        ET.fromstring(data)
        check='XML parsed'
    elif kind in ['.json','.storekit']:
        json.loads(data)
        check='JSON parsed'
    elif kind=='.png':
        assert data[:4]==b'\x89PNG'
        check='%d × %d'%(int.from_bytes(data[16:20],'big'),int.from_bytes(data[20:24],'big'))
    elif kind=='.wav':
        with wave.open(str(path)) as w:
            duration=w.getnframes()/w.getframerate()
            assert 0<duration<30 and w.getcomptype()=='NONE',path
            check=f'PCM, {duration:.1f} seconds'
    out.append(f'- `{path}` · {check}')

out+=['','## Flutter and Dart','','Dependency | Version | Scope | iOS plugin privacy file in package','---|---|---|---']
config=Path('.dart_tool/package_config.json')
roots={x['name']:config.parent/unquote(urlparse(x['rootUri']).path) for x in json.loads(config.read_text())['packages']}
plugins={x['name'] for x in json.loads(Path('.flutter-plugins-dependencies').read_text())['plugins']['ios']}
packages=re.findall(r'^  (\w+):\n    dependency: "?([^"\n]+)"?\n.*?^    version: "([^"]+)"',Path('pubspec.lock').read_text(),re.M|re.S)
assert len(packages)>100 and plugins.issubset(dict((n,v) for n,d,v in packages))
for name,dep,version in packages:
    m='—'
    if name in plugins:
        root=roots[name]
        privacy=[p for base in ['ios','darwin','shared'] for p in (root/base).rglob('PrivacyInfo.xcprivacy')]
        for p in privacy:
            plistlib.loads(p.read_bytes())
        m='found' if privacy else 'check native SDK and packaged resources'
    out.append(f'{name} | {version} | {dep} | {m}')
out+=['','## Native dependency resolution','','See [Podfile.lock](../../ios/Podfile.lock) for transitive dependencies and checksums.','']
for entry in re.findall(r'^  - ([^\n:]+? \([^\n]+?\)):?$',Path('ios/Podfile.lock').read_text().split('DEPENDENCIES:')[0],re.M):
    out.append('- '+entry)
out+=['','## Platform checks','','Files with platform selection or mobile-specific operations. Counts are source matches. Cross-check common screens and plugin implementations in addition to these branches.','']
pattern=re.compile(r'Platform\.|defaultTargetPlatform|TargetPlatform\.|kIsWeb|\biOS\b|\bAndroid\b|MethodChannel\(')
for path in tracked('lib','packages'):
    if path.suffix!='.dart': continue
    count=len(pattern.findall(path.read_text()))
    if count:out.append(f'- `{path}` ({count})')
Path('docs/apple/inventory.md').write_text('\n'.join(out)+'\n')
print(len(files),'iOS files,',len(packages),'dependencies,',len(plugins),'iOS plugins')

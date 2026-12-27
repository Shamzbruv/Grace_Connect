"""Validate host, WidgetKit and packaged resource relationships without printing secrets."""
import argparse, pathlib, plistlib, re, subprocess, json
p=argparse.ArgumentParser()
p.add_argument('--app',type=pathlib.Path)
p.add_argument('--number',default='46')
p.add_argument('--compile-only',action='store_true')
p.add_argument('--distribution',action='store_true')
opt=p.parse_args()
if opt.distribution and opt.compile_only: raise SystemExit('Invalid mode')
def read(f):return plistlib.loads(pathlib.Path(f).read_bytes())
def require(x,msg):
    if not x: raise SystemExit(msg)
host='love.graceconnect'
widget=host+'.GraceWidgets'
group='group.'+host+'.widgets'
pbx=pathlib.Path('ios/Runner.xcodeproj/project.pbxproj').read_text()
require(pbx.count('GC_HOST_BUNDLE = '+host+';')==3 and 'com.example' not in pbx,'Wrong host configuration')
require(pbx.count('PRODUCT_BUNDLE_IDENTIFIER = "$(GC_HOST_BUNDLE).GraceWidgets";')==3,'Wrong widget configuration')
require('GoogleService-Info.plist in Sources' not in pbx and 'copy_firebase.sh' in pbx,'Firebase phase')
debug = pbx.split('97C147061CF9000F007C117D /* Debug */ = {', 1)[1].split('name = Debug;', 1)[0]
require('SWIFT_ACTIVE_COMPILATION_CONDITIONS = "$(inherited) DEBUG";' in debug, 'Missing Swift DEBUG for Runner')
require('GRACE_STOREKIT_SANDBOX' not in pbx,'Sandbox flag in shared project')
for name in ['Runner','GraceWidgets']:
    src=pathlib.Path('ios')/name
    entitlement=read(src/(name+'.entitlements'))
    require(entitlement['com.apple.security.application-groups']==['group.$(GC_HOST_BUNDLE).widgets'],'App Group')
    require(read(src/'PrivacyInfo.xcprivacy')['NSPrivacyTracking']==False,'Tracking mismatch')
    if name=='Runner':require(entitlement.get('aps-environment')=='$(GC_APS_ENVIRONMENT)','APNs missing')
info=read('ios/Runner/Info.plist')
require('remote-notification' in info['UIBackgroundModes'] and not info.get('NSAppTransportSecurity',{}).get('NSAllowsArbitraryLoads'),'ATS or APNs')
require({'gracewidgets','app.graceconnect.church'}<={s for item in info['CFBundleURLTypes'] for s in item['CFBundleURLSchemes']},'URL handlers')
icons=pathlib.Path('ios/Runner/Assets.xcassets/AppIcon.appiconset')
entries=json.loads((icons/'Contents.json').read_text())['images']
require({x['filename'] for x in entries}=={x.name for x in icons.glob('*.png')},'Icon references')
for row in entries:
    data=(icons/row['filename']).read_bytes()
    size=int(float(row['size'].split('x')[0])*int(row['scale'][0]))
    require(int.from_bytes(data[16:20],'big')==size==int.from_bytes(data[20:24],'big'),'Icon dimensions')
    if row['idiom']=='ios-marketing':require(size==1024 and data[25] in [0,2,3] and b'tRNS' not in data,'Marketing icon must be opaque')
print('Host, extension, schemes, entitlements and icon references verified')
def firebase(path):
    fb=read(path)
    require(fb['BUNDLE_ID']==host and fb['PROJECT_ID']=='graceconnect-9a97c' and re.fullmatch(r'AIza[0-9A-Za-z_-]{35}',fb['API_KEY']) and re.fullmatch(r'1:[0-9]+:ios:[0-9a-f]+',fb['GOOGLE_APP_ID']),'Mismatched Firebase configuration')
if not opt.compile_only:firebase('ios/Runner/GoogleService-Info.plist')
if not opt.app: raise SystemExit(0)
app=opt.app
extension=app/'PlugIns/GraceWidgets.appex'
for bundle,identifier in [(app,host),(extension,widget)]:
    meta=read(bundle/'Info.plist')
    require(meta['CFBundleIdentifier']==identifier and meta['UIDeviceFamily']==[1,2],'Device or bundle mismatch')
    require(meta['CFBundleVersion']==opt.number and meta['CFBundleShortVersionString']=='2.0.4','Version mismatch')
    require((bundle/meta['CFBundleExecutable']).is_file() and (bundle/'PrivacyInfo.xcprivacy').is_file(),'Executable or manifest missing')
    if opt.distribution:
        subprocess.run(['codesign','--verify','--strict',str(bundle)],check=True)
        signed=plistlib.loads(subprocess.check_output(['codesign','-d','--entitlements',':-',str(bundle)],stderr=subprocess.DEVNULL))
        require(group in signed.get('com.apple.security.application-groups',[]) and not signed.get('get-task-allow'),'Signing entitlements')
        if bundle==app:require(signed.get('aps-environment')=='production','APNs environment')
    print(identifier,meta['CFBundleShortVersionString'],meta['CFBundleVersion'],meta.get('DTSDKName'))
require((extension/'daily_grace.json').read_bytes()==pathlib.Path('assets/daily_grace.json').read_bytes(),'Widget readings')
sounds=list(pathlib.Path('ios/Runner/NotificationSounds').glob('*.wav'))
require(len(sounds)==6 and all((app/f.name).read_bytes()==f.read_bytes() for f in sounds),'Sound packaging')
if not opt.compile_only:
    firebase(app/'GoogleService-Info.plist')
    key=read(app/'Info.plist').get('GoogleMapsApiKey','')
    require(re.fullmatch(r'AIza[0-9A-Za-z_-]{35}',key),'Missing Maps configuration')
for manifest in app.rglob('PrivacyInfo.xcprivacy'):read(manifest)
print('Privacy manifests packaged:',len(list(app.rglob('PrivacyInfo.xcprivacy'))))

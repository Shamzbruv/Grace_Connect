"""For an ephemeral signing runner only. Reject development and wildcard profiles."""
import base64
import datetime as dt
import os
import pathlib
import plistlib
import re
import subprocess
import uuid

env = os.environ
if env.get('GITHUB_ACTIONS') != 'true':
    raise SystemExit('Requires an approved signing runner')
temp = pathlib.Path(env['RUNNER_TEMP'])
team = env['APPLE_TEAM_ID']
if not re.fullmatch(r'[A-Z0-9]{10}', team):
    raise SystemExit('Invalid team')
project = pathlib.Path('ios/Runner.xcodeproj/project.pbxproj')
source = project.read_text()
profiles = {}
dest = pathlib.Path.home() / 'Library/Developer/Xcode/UserData/Provisioning Profiles'
dest.mkdir(parents=True, exist_ok=True)
for target, key in [('Runner', 'APP_PROFILE_B64'), ('GraceWidgets', 'WIDGET_PROFILE_B64')]:
    raw = base64.b64decode(env[key])
    path = temp / (target + '.mobileprovision')
    path.write_bytes(raw)
    profile = plistlib.loads(subprocess.check_output(['security','cms','-D','-i',str(path)]))
    identifier = 'love.graceconnect' + ('' if target == 'Runner' else '.GraceWidgets')
    ent = profile['Entitlements']
    if (team not in profile['TeamIdentifier'] or
        ent.get('application-identifier') != team + '.' + identifier or
        'group.love.graceconnect.widgets' not in ent.get('com.apple.security.application-groups', []) or
        profile.get('ProvisionedDevices') or profile.get('ProvisionsAllDevices') or
        ent.get('get-task-allow') or
        (target == 'Runner' and ent.get('aps-environment') != 'production') or
        profile['ExpirationDate'].replace(tzinfo=dt.timezone.utc) <= dt.datetime.now(dt.timezone.utc)):
        raise SystemExit('Incorrect distribution profile for ' + target)
    uid = str(uuid.UUID(profile['UUID'])).upper()
    (dest / (uid + '.mobileprovision')).write_bytes(raw)
    profiles[identifier] = uid
    marker = 'CODE_SIGN_ENTITLEMENTS = ' + target + '/' + target + '.entitlements;'
    if source.count(marker) != 3:
        raise SystemExit('Check the signing target configurations')
    source = source.replace(marker, marker + f'''
                CODE_SIGN_STYLE = Manual;
                CODE_SIGN_IDENTITY = "Apple Distribution";
                DEVELOPMENT_TEAM = {team};
                PROVISIONING_PROFILE_SPECIFIER = "{uid}";''')
project.write_text(source)
options = dict(method='app-store-connect', destination='export', signingStyle='manual',
               teamID=team, provisioningProfiles=profiles, manageAppVersionAndBuildNumber=False,
               signingCertificate='Apple Distribution', uploadSymbols=False)
(temp / 'ExportOptions.plist').write_bytes(plistlib.dumps(options))

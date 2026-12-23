"""Offline capability check. Do not print identities, profile names, or container IDs."""
from pathlib import Path
import plistlib
import subprocess
from datetime import datetime

team = 'T99TY8STKT'
keys = ('com.apple.security.application-groups', 'com.apple.developer.icloud-container-identifiers')
profiles = []
for folder in ('Developer/Xcode/UserData/Provisioning Profiles', 'MobileDevice/Provisioning Profiles'):
    for path in (Path.home()/'Library'/folder).glob('*provisionprofile'):
        result = subprocess.run(['security', 'cms', '-D', '-i', str(path)], capture_output=True)
        if result.returncode:
            continue
        profile = plistlib.loads(result.stdout)
        if team in profile.get('TeamIdentifier', []) and profile['ExpirationDate'] > datetime.utcnow():
            profiles.append(profile['Entitlements'])
print('Unexpired local team profiles:', len(profiles))
for key in keys:
    print(key, sum(bool(p.get(key)) for p in profiles))
ids = subprocess.check_output(['security', 'find-identity', '-v', '-p', 'codesigning'], text=True)
print('Local team Developer ID:', any(team in line and 'Developer ID Application' in line for line in ids.splitlines()))

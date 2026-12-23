"""Exercise an instrumented test build with disposable profiles."""
import os
import plistlib
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

app = Path(sys.argv[1]).resolve()
# Preferences belong to the bundle identifier, whatever the home folder is, and the app saves the path of
# its library there. launchd also keeps one broker service per user, from whichever app started it first.
# The test runs a copy with identifiers of its own to leave the user's settings and their OpenEmu alone.
IDENTIFIER = 'org.openemu.OpenEmu.baseline'
BROKER = 'org.openemu.broker.baseline'
if b'PASS existing game' not in (app / 'Contents/MacOS/OpenEmu').read_bytes():
    sys.exit('Build with Scripts/Phase0/Instrumentation.xcconfig first')
if subprocess.run(['pgrep', '-x', 'OpenEmu'], stdout=subprocess.DEVNULL).returncode == 0:
    sys.exit('Quit other OpenEmu instances first')


def preferences(identifier):
    return subprocess.run(['defaults', 'export', identifier, '-'], capture_output=True, check=True).stdout


def isolated_copy(folder):
    copy = folder/'OpenEmu.app'
    subprocess.run(['cp', '-cR', str(app), str(copy)], check=True)
    for bundle, identifier in (copy/'Contents/XPCServices/broker.xpc', BROKER), (copy, IDENTIFIER):
        path = bundle/'Contents/Info.plist'
        info = plistlib.loads(path.read_bytes())
        info['CFBundleIdentifier'] = identifier
        path.write_bytes(plistlib.dumps(info))
        subprocess.run(['codesign', '--force', '--sign', '-', '--preserve-metadata=entitlements,flags', str(bundle)],
                       check=True, stderr=subprocess.DEVNULL)
    return copy/'Contents/MacOS/OpenEmu'


def run(home, binary):
    game = home/'Library/Game'
    fixture = home/'Baseline.nes'
    subprocess.run([sys.executable, str(Path(__file__).with_name('fixture.py')), str(fixture)], check=True)
    env = dict(os.environ, HOME=str(home), CFFIXED_USER_HOME=str(home), PHASE0_HOME=str(home))
    args = [str(binary), '-databasePath', str(game), '-defaultDatabasePath', str(game),
            '-saveStateFolder', (home/'States').as_uri()+'/', '-setupAssistantFinished', 'YES',
            '-stopEmulationWithoutConfirmation', '1', '-forcePopout', 'YES',
            '-automaticallyGetInfo', 'NO', '-NSQuitAlwaysKeepsWindows', 'NO']
    samples = {}
    with subprocess.Popen(args, env=env, stdout=subprocess.PIPE) as process:
        deadline = time.monotonic() + 75
        try:
            while process.poll() is None:
                if time.monotonic() > deadline:
                    sys.exit('Timed out waiting for game window')
                rows = subprocess.check_output(['ps', '-axo', 'pid=,rss=,time=,comm='], text=True)
                for row in rows.splitlines():
                    pid, rss, cpu, name = row.split(None, 3)
                    if int(pid) == process.pid or name == str(binary) + 'HelperApp':
                        peak = samples.get(pid, (0,))[0]
                        samples[pid] = (max(peak, int(rss)), cpu, Path(name).name)
                time.sleep(0.5)
            stdout = process.stdout.read()
        finally:
            if process.poll() is None:
                process.kill()
    for peak, cpu, name in samples.values():
        print(name, 'peak sampled RSS KiB', peak, 'CPU time', cpu)
    for line in stdout.splitlines():
        if line.startswith((b'PASS ', b'FAIL ', b'PHASE0 ')):
            print(line.decode())
    if home.name == "copy" and b"PASS existing game" not in stdout:
        sys.exit("Copied library was not reused")
    if process.returncode or b'PHASE0 PASS' not in stdout:
        sys.exit(f'Window test failed ({process.returncode})')


with tempfile.TemporaryDirectory(dir=app.parent) as tmp:
    root = Path(tmp).resolve()
    binary = isolated_copy(root)
    settings = preferences('org.openemu.OpenEmu')
    fresh = root/'fresh'
    (fresh/'Library').mkdir(parents=True)
    try:
        print('Fresh profile', flush=True)
        run(fresh, binary)
        # Copy only our fixture library. Never mutate a personal database or follow its external URLs.
        copied = root/'copy'
        shutil.copytree(fresh/'Library/Game', copied/'Library/Game')
        shutil.copytree(fresh/'States', copied/'States')
        shutil.rmtree(fresh)
        print('Copied profile', flush=True)
        run(copied, binary)
        if preferences('org.openemu.OpenEmu') != settings:
            sys.exit("The test changed the user's settings")
        print("PASS user's settings untouched")
    finally:
        subprocess.run(['launchctl', 'bootout', f'user/{os.getuid()}/{BROKER}'], stderr=subprocess.DEVNULL)
        subprocess.run(['defaults', 'delete', IDENTIFIER], stderr=subprocess.DEVNULL)

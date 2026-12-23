"""Collect test context without machine identifiers, game paths or input values."""
import json
import os
import plistlib
import subprocess
import sys
from pathlib import Path


def output(*args):
    return subprocess.check_output(args, text=True).strip()


app = Path(sys.argv[1]) / 'Contents'
plugins = app / 'PlugIns'
cores = {}
for bundle in sorted((plugins / 'Cores').glob('*.oecoreplugin')):
    info = plistlib.loads((bundle / 'Contents/Info.plist').read_bytes())
    cores[bundle.stem] = info.get('CFBundleShortVersionString') or info.get('CFBundleVersion', 'unknown')
displays = []
for gpu in json.loads(output('system_profiler', 'SPDisplaysDataType', '-json'))['SPDisplaysDataType']:
    for display in gpu.get('spdisplays_ndrvs', []):
        displays.append({key: display[key] for key in ('_name', '_spdisplays_resolution',
                         'spdisplays_pixelresolution', 'spdisplays_refresh-rate') if key in display})
print(json.dumps(dict(commit=output('git', 'rev-parse', 'HEAD'),
                      os=output('sw_vers', '-productVersion'), build=output('sw_vers', '-buildVersion'),
                      mac=output('sysctl', '-n', 'hw.model'), chip=output('sysctl', '-n', 'machdep.cpu.brand_string'),
                      displays=displays, controller=os.getenv('TEST_CONTROLLER', 'not recorded'),
                      firmware=os.getenv('TEST_FIRMWARE', 'not recorded'),
                      cores=cores, systems=len(list((plugins / 'Systems').glob('*.oesystemplugin')))),
                 indent=2))

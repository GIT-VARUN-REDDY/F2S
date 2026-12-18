"""Drive only Android System UI on this disposable emulator, with synthetic data."""
import re
import subprocess as sp
import time
import xml.etree.ElementTree as ET

def adb(*args):
    return sp.check_output(['adb', *args], text=True, timeout=35)

def expect(label, seconds=75):
    stop = time.monotonic() + seconds
    while time.monotonic() < stop:
        logs = adb('logcat', '-d', '-s', 'flutter')
        if 'PZ_SMOKE_FAIL' in logs:
            raise RuntimeError(next(line for line in logs.splitlines() if 'PZ_SMOKE_FAIL' in line))
        if ('PZ_SMOKE_' + label) in logs:
            return
        time.sleep(1)
    raise RuntimeError('No marker ' + label)

def sys_ui():
    adb('shell', 'uiautomator', 'dump', '/sdcard/pz-smoke.xml')
    return list(ET.fromstring(adb('shell', 'cat', '/sdcard/pz-smoke.xml')).iter('node'))

def tap_system(ids, labels, seconds=25, packages=None):
    if packages is None:
        packages = {'com.android.systemui', 'com.google.android.permissioncontroller'}
    deadline = time.monotonic() + seconds
    labels = {s.lower() for s in labels}
    seen = set()
    while time.monotonic() < deadline:
        for n in sys_ui():
            package = n.get('package')
            resource, name = n.get('resource-id', ''), n.get('text', '').strip().lower()
            if resource or name:
                seen.add((package or '', resource, name))
            if package not in packages:
                continue
            if resource in ids or name in labels:
                xy = [int(v) for v in re.findall(r'\d+', n.get('bounds', ''))]
                if len(xy) == 4 and xy[2] > xy[0] and xy[3] > xy[1]:
                    adb('shell', 'input', 'tap', str((xy[0]+xy[2])//2), str((xy[1]+xy[3])//2))
                    return
        time.sleep(.5)
    focus = '\n'.join(line for line in adb('shell', 'dumpsys', 'window').splitlines() if 'mCurrentFocus' in line or 'mFocusedApp' in line)
    flutter = adb('logcat', '-d', '-s', 'flutter')
    raise RuntimeError(f'No recognized Android control {labels}; UI: {sorted(seen)}; focus: {focus}; Flutter: {flutter[-2500:]}')

def grant():
    options = {'a single app', 'share one app', 'one app'}
    if any(n.get('package') == 'com.android.systemui' and n.get('text', '').strip().lower() in options for n in sys_ui()):
        tap_system(set(), options)
        tap_system(set(), {'entire screen', 'share entire screen', 'whole screen'})
    tap_system({'android:id/button1'}, {'start now', 'share', 'start sharing'})

def no_service():
    deadline = time.monotonic() + 10
    while time.monotonic() < deadline:
        if 'PairzeeProjectionService' not in adb('shell', 'dumpsys', 'activity', 'services', 'app.pairzee.pairzee'):
            return
        time.sleep(.5)
    raise RuntimeError('Projection foreground service leaked')

tap_system(set(), {'start synthetic projection test'}, seconds=60, packages={'app.pairzee.pairzee'})
expect('PROMPT_DENY')
tap_system({'android:id/button2'}, {'cancel', "don't allow", 'deny'})
expect('REJECTED_DENY')
no_service()
expect('PROMPT_LATE')
expect('REJECTED_LATE')
# The cancelled consent can still be granted in System UI; native must ignore it.
grant()
no_service()
for stage in ('HANGUP', 'LOCK'):
    expect('PROMPT_' + stage)
    grant()
    expect('CAPTURE_' + stage)
    if 'PairzeeProjectionService' not in adb('shell', 'dumpsys', 'activity', 'services', 'app.pairzee.pairzee'):
        raise RuntimeError('Capture had no typed foreground service')
    if stage == 'LOCK':
        adb('shell', 'input', 'keyevent', '223')  # KEYCODE_SLEEP, not a toggling Power button.
    expect('STOPPED_' + stage)
    no_service()
expect('PASS')
print('Pairzee projection smoke passed on emulator')

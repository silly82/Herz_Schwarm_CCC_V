"""Install as root on the Pi. Read the private header on stdin, never log it."""
from pathlib import Path
import os
import re
import sys
import subprocess
import uuid

os.umask(0o077)
src = sys.stdin.read()
password = re.search(r'^#define OTA_WIFI_PASS "([a-f0-9]{32})"',src,re.M)[1]
key = re.search(r'^#define OTA_KEY "([a-f0-9]{64})"',src,re.M)[1]
assert '#define OTA_WIFI_SSID "Herz-Schwarm-OTA"' in src
profile = Path('/etc/NetworkManager/system-connections/Herz-Schwarm-OTA.nmconnection')
env = Path('/etc/herz-schwarm-ota.env')
override = Path('/etc/systemd/system/herz-schwarm.service.d/ota.conf')
assert not any(p.exists() for p in (profile,env,override)), 'OTA already provisioned'
with profile.open('x') as f:
    f.write(f"""[connection]
id=Herz-Schwarm-OTA
uuid={uuid.uuid4()}
type=wifi
interface-name=wlan0
autoconnect=false

[wifi]
mode=ap
ssid=Herz-Schwarm-OTA
band=bg
channel=1
ap-isolation=1

[wifi-security]
key-mgmt=wpa-psk
proto=rsn;
psk={password}

[ipv4]
method=manual
address1=10.42.0.1/24
never-default=true

[ipv6]
method=disabled
""")
subprocess.run(['nmcli','connection','load',str(profile)],check=True)
env.write_text('HERZ_OTA_AP=1\nBADGE_OTA_KEY='+key+'\n')
override.parent.mkdir(exist_ok=True)
override.write_text('[Service]\nEnvironmentFile='+str(env)+'\n')
subprocess.run(['systemctl','daemon-reload'],check=True)

# -*- mode: python ; coding: utf-8 -*-
# The Bracky server window (server_gui.py). `py run.py` is the console version.
import os
from PyInstaller.utils.hooks import collect_all

# Resolve against the spec's folder, NOT the current directory: build.bat can be
# run from anywhere, and a cwd-relative check silently drops certs/assets.
HERE = SPECPATH
datas = [(os.path.join(HERE, d), d) for d in ('certs', 'assets', 'assets_ios', 'assets_plain',
                                              'shopicons', 'brand', 'site')
         if os.path.isdir(os.path.join(HERE, d))]
for need in ('certs', 'assets', 'brand'):
    if not os.path.isdir(os.path.join(HERE, need)):
        raise SystemExit(f'missing {need}/ next to the spec -- refusing to build a broken exe')
datas += [(os.path.join(HERE, 'game_master.bin'), '.')]
binaries = []
# Everything here is imported lazily somewhere, so list the lot.
hiddenimports = ['run', 'server', 'rpc', 'protocol', 'pb', 'sso', 'sso_bridge',
                 'places', 'admin', 'events', 'world', 'settings', 'gamedata', 'shop',
                 'helpcenter', 'datadir', 'webui', 'biomes', 'bracky_site',
                 'downloads_ui', 'leveling', 'poidownload', 'pois', 'fetch_osm_pois',
                 'fetch_pois_pbf', 'dns_redirect', 'gen_certs']
tmp_ret = collect_all('s2sphere')
datas += tmp_ret[0]; binaries += tmp_ret[1]; hiddenimports += tmp_ret[2]


a = Analysis(
    ['server_gui.py'],
    pathex=[],
    binaries=binaries,
    datas=datas,
    hiddenimports=hiddenimports,
    hookspath=[],
    hooksconfig={},
    runtime_hooks=[],
    excludes=[],
    noarchive=False,
    optimize=0,
)
pyz = PYZ(a.pure)

exe = EXE(
    pyz,
    a.scripts,
    a.binaries,
    a.datas,
    [],
    name='Start-Pokemon-GO-Server',
    debug=False,
    bootloader_ignore_signals=False,
    strip=False,
    upx=True,
    upx_exclude=[],
    runtime_tmpdir=None,
    console=False,
    icon=[p for p in (os.path.join(HERE, 'brand', 'bracky.ico'),) if os.path.exists(p)] or None,
    disable_windowed_traceback=False,
    argv_emulation=False,
    target_arch=None,
    codesign_identity=None,
    entitlements_file=None,
)

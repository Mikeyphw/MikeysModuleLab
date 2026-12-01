#!/usr/bin/env python3
"""Build the installation ZIP from a clean, tracked module/ inventory."""
import argparse, hashlib, pathlib, re, stat, subprocess, zipfile
ROOT = pathlib.Path(__file__).resolve().parents[1]
MODULE = ROOT / 'module'
REQUIRED = {'module.prop','customize.sh','service.sh','action.sh','uninstall.sh','skip_mount','settings.conf','control.sh','daemon.sh','lab.sh','modules/youtube_graphics/process.sh','modules/youtube_graphics/switcher.sh','modules/tmp_bridge/bridge.sh','modules/tmp_bridge/config.conf','webroot/index.html','webroot/app.js','webroot/style.css','webroot/config.mmrl.json','README.txt'}
FORBIDDEN = {'debug','disable','remove','bind.state','last.status','bridge.log','bridge.log.old'}
def inventory():
    raw = subprocess.check_output(['git','-C',str(ROOT),'ls-files','--stage','-z','--','module/'])
    entries = {}
    for row in raw.split(b'\0'):
        if not row: continue
        metadata, path = row.decode().split('\t',1)
        mode, oid, stage = metadata.split()
        name = path.removeprefix('module/')
        parts = pathlib.PurePosixPath(name).parts
        if stage != '0' or mode not in ('100644','100755') or any(x.startswith('.') or x in FORBIDDEN or x.endswith(('.log','.lock','.state')) for x in parts):
            raise ValueError(f'Invalid tracked module path/mode: {path}')
        p = MODULE / name
        if p.is_symlink() or not p.is_file() or any(x.is_symlink() for x in p.parents if x != MODULE.parent): raise ValueError(f'Not a regular file: {path}')
        data = p.read_bytes()
        staged = subprocess.check_output(['git','-C',str(ROOT),'cat-file','blob',oid])
        if data != staged: raise ValueError(f'Unstaged module changes: {path}')
        if name.endswith('.sh') and mode != '100755': raise ValueError(f'Script is not executable in Git: {path}')
        perms = 0o600 if name in ('settings.conf','modules/tmp_bridge/config.conf') else int(mode,8)&0o777
        entries[name]=(data,perms)
    if REQUIRED - entries.keys(): raise ValueError(f'Missing required module files: {REQUIRED-entries.keys()}')
    actual = {p.relative_to(MODULE).as_posix() for p in MODULE.rglob('*') if p.is_file() or p.is_symlink()}
    if actual != entries.keys(): raise ValueError(f'Untracked module files: {actual-entries.keys()}')
    return entries

def build(out):
    entries=inventory()
    props={}
    for line in entries['module.prop'][0].decode().splitlines():
        k,v=line.split('=',1)
        if k in props: raise ValueError('Duplicate module property')
        props[k]=v
    if props.get('id')!='mikeysmodulelab' or not re.fullmatch(r'[0-9]+\.[0-9]+\.[0-9]+(?:[-.][A-Za-z0-9]+)*',props.get('version','')) or not re.fullmatch(r'[1-9][0-9]*',props.get('versionCode','')): raise ValueError('Invalid module metadata')
    out.mkdir(parents=True,exist_ok=True)
    path=out/f'MikeysModuleLab-v{props["version"]}.zip'
    with zipfile.ZipFile(path,'w',compression=zipfile.ZIP_DEFLATED,compresslevel=9) as z:
        for name,(data,mode) in sorted(entries.items()):
            i=zipfile.ZipInfo(name,(2026,11,30,0,0,0)); i.create_system=3;i.external_attr=(stat.S_IFREG|mode)<<16;i.compress_type=zipfile.ZIP_DEFLATED
            z.writestr(i,data,compress_type=zipfile.ZIP_DEFLATED,compresslevel=9)
    with zipfile.ZipFile(path) as z:
        if z.testzip() or z.namelist()!=sorted(entries): raise ValueError('ZIP verification failed')
        for i in z.infolist():
            if z.read(i)!=entries[i.filename][0] or (i.external_attr>>16)&0o777 != entries[i.filename][1]: raise ValueError(f'ZIP mismatch: {i.filename}')
    digest=hashlib.sha256(path.read_bytes()).hexdigest()
    path.with_suffix('.zip.sha256').write_text(f'{digest}  {path.name}\n')
    print(f'{digest}  {path}');return path
if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('--out',type=pathlib.Path,default=ROOT/'dist');a=p.parse_args();build(a.out)

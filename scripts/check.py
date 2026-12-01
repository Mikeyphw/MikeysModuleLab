#!/usr/bin/env python3
"""Check actual ZIP contents, syntax and targeted behavior, no root required."""
import pathlib, tempfile, zipfile, subprocess, os, sys, shutil
from build import build, ROOT

def run(*args, **kw): subprocess.run(args,check=True,**kw)

def main():
    for command in ('busybox','node','git'):
        if not shutil.which(command): raise SystemExit(f'Missing required command: {command}')
    out=ROOT/'dist'; path=build(out)
    with tempfile.TemporaryDirectory() as temp:
        td=pathlib.Path(temp); second=build(td/'rebuild')
        if path.read_bytes()!=second.read_bytes(): raise RuntimeError('Nonreproducible ZIP')
        extracted=td/'module';extracted.mkdir()
        with zipfile.ZipFile(path) as z:
            for i in z.infolist():
                p=extracted/i.filename;p.parent.mkdir(parents=True,exist_ok=True);p.write_bytes(z.read(i));p.chmod((i.external_attr>>16)&0o777)
        for script in sorted(extracted.rglob('*.sh')): run('busybox','sh','-n',str(script))
        run('node','--check',str(extracted/'webroot/app.js'))
        run(sys.executable,'-m','unittest','discover','-s',str(ROOT/'tests'),'-v',env={**os.environ,'LAB_TEST_MODULE':str(extracted)})
    print('Module checks and reproducible ZIP build passed.')
if __name__=='__main__': main()

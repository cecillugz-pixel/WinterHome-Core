#!/usr/bin/env python3
"""One required gate for every local and CI build; no separate packaging bypass."""
from pathlib import Path
import os,shutil,subprocess,sys,tempfile
from validate import ROOT,load_mapping,validate

def checks(output=None):
    if not validate(output or ROOT/'dist/validation'):raise RuntimeError('Source validation failed')
    commands=[['-m','unittest','discover','-s','tests/architecture','-p','test_*.py']]
    commands += [[str(p.relative_to(ROOT))] for p in sorted((ROOT/'tests/modules').glob('*/test_*.py'))]
    commands += [['tools/audit.py'],['tools/phase2_audit.py']]
    commands += [[str(p.relative_to(ROOT))] for p in sorted((ROOT/'standalone').glob('*/tests/verify_*.py'))]
    for cmd in commands:subprocess.run([sys.executable,*cmd],cwd=ROOT,check=True)
    # Recreate game output paths in a temporary directory for the original bonus
    # and vehicle tests; those tests must not pass by reading abandoned exports.
    with tempfile.TemporaryDirectory(prefix='winterhome-regression-') as tmp:
        tmp=Path(tmp)
        for source,dest in load_mapping():
            p=tmp/'work'/dest;p.parent.mkdir(parents=True,exist_ok=True)
            shutil.copyfile(ROOT/source,p)
        (tmp/'checks').mkdir()
        shutil.copyfile(ROOT/'tests/modules/vehicles/ui_verification/translations.lua',tmp/'checks/translations.lua')
        runner=ROOT/'tests/modules/character/bonus_verification/run.py'
        for test in ['character/bonus_verification/contracts.lua','character/bonus_verification/ui.lua',
                     'vehicles/ui_verification/data.lua','vehicles/ui_verification/layout.lua',
                     'vehicles/ui_verification/storage.lua']:
            subprocess.run([sys.executable,str(runner),str(ROOT/'tests/modules'/test)],cwd=tmp,check=True)
    print('All required offline checks passed; native game acceptance is separate.',flush=True)

if __name__=='__main__':checks()

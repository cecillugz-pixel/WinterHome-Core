#!/usr/bin/env python3
"""Record an explicitly reviewed source change; does not run in CI/builds."""
import argparse,hashlib,json
from pathlib import Path
from validate import ROOT,WORKSHOP,load_mapping

def freeze(reason):
    version=(ROOT/'VERSION').read_text().strip()
    rows=[{'path':WORKSHOP+'/'+dest,'bytes':(ROOT/src).stat().st_size,
           'sha256':hashlib.sha256((ROOT/src).read_bytes()).hexdigest()} for src,dest in load_mapping()]
    target=ROOT/f'docs/release-{version}-current-manifest.json'
    data={'version':version,'source_delivery':reason,'files':sorted(rows,key=lambda r:r['path'])}
    target.write_text(json.dumps(data,indent=2,ensure_ascii=False)+'\n')
    print(target)

if __name__=='__main__':
    ap=argparse.ArgumentParser(description=__doc__);ap.add_argument('--reason',required=True)
    freeze(ap.parse_args().reason)

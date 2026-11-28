#!/usr/bin/env python3
"""Validate configured activity artwork independently of carousel membership."""
import argparse
import json
from pathlib import Path
import re
import struct

SLOTS={"image":(1200,597),"listImage":(324,96),"detailImage":(1168,165)}
MAX_PNG=2*1024*1024
NAME=re.compile(r"^[A-Za-z0-9_.-]+[.]png$",re.I)
SIGNATURE=b"\x89PNG\r\n\x1a\n"

def inspect(root:Path):
    root=root.resolve()
    if (root/'activities').is_dir():
        root=root/'activities'
    pictures=root/'images'
    slides=0
    names=set()
    for path in sorted((root/'definitions').glob('*.json')):
        doc=json.loads(path.read_text(encoding='utf-8'))
        if doc.get('visible') is False:
            continue
        images=doc.get('images') or {}
        carousel=doc.get('carousel') or {}
        if carousel.get('enabled'):
            if not images.get('image'):
                raise ValueError(f'{path}: carousel requires image')
            slides+=1
        for key,size in SLOTS.items():
            name=images.get(key)
            if name is None:
                continue
            if not isinstance(name,str) or not NAME.fullmatch(name) or '..' in name or len(name)>100:
                raise ValueError(f'{path}: {key} requires a safe PNG filename')
            data=(pictures/name).read_bytes()
            if len(data)>MAX_PNG:
                raise ValueError(f'{name}: {len(data)} bytes exceeds 2 MiB')
            if data[:8]!=SIGNATURE or data[12:16]!=b'IHDR':
                raise ValueError(f'{name}: invalid PNG header')
            actual=struct.unpack('>II',data[16:24])
            if actual!=size:
                raise ValueError(f'{name}: {actual} expected {size} for {key}')
            names.add(name)
    return slides,len(names)

if __name__=='__main__':
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument('root',type=Path)
    slides,pictures=inspect(ap.parse_args().root)
    print(f'PASS: {slides} selected slides, {pictures} correctly sized images')

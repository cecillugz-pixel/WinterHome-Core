#!/usr/bin/env python3
"""Validate the three independently authored banner PNG sizes before deployment."""
import argparse
import json
from pathlib import Path
import re
import struct

SLOTS={"image":(1200,525),"listImage":(324,96),"detailImage":(1168,165)}
MAX_PNG=512*1024
MAX_SLIDES=5
NAME=re.compile(r"^[A-Za-z0-9_.-]+[.]png$")
SIGNATURE=b"\x89PNG\r\n\x1a\n"


def inspect(root:Path):
    root=root.resolve()
    if (root/'activities/banners.json').exists():
        config=root/'activities/banners.json'
        pictures=root/'notices/images'
    else:
        config=root/'banners.json'
        pictures=root/'notices/images'
    doc=json.loads(config.read_text(encoding='utf-8'))
    slides=doc.get('slides')
    if not isinstance(slides,list) or len(slides)>MAX_SLIDES:
        raise ValueError('banners.slides must be an array of at most five entries')
    names=set()
    for i,slide in enumerate(slides,1):
        if not isinstance(slide,dict) or not slide.get('eventId'):
            raise ValueError(f'slide {i}: eventId required')
        for key,size in SLOTS.items():
            name=slide.get(key)
            if not isinstance(name,str) or not NAME.fullmatch(name) or '..' in name:
                raise ValueError(f'slide {i}: {key} requires a safe PNG filename')
            if name in names:
                raise ValueError(f'slide {i}: image {name} reused across slots/slides')
            names.add(name)
            path=pictures/name
            data=path.read_bytes()
            if len(data)>MAX_PNG:
                raise ValueError(f'{path}: {len(data)} bytes exceeds 512 KiB')
            if data[:8]!=SIGNATURE or data[12:16]!=b'IHDR':
                raise ValueError(f'{path}: invalid PNG header')
            actual=struct.unpack('>II',data[16:24])
            if actual!=size:
                raise ValueError(f'{path}: {actual} expected {size} for {key}')
    return len(slides),len(names)


def main():
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument('root',type=Path,help='MewrenActivityCenter directory or sample folder')
    args=ap.parse_args()
    count,pictures=inspect(args.root)
    print(f'PASS: {count} slide(s), {pictures} correctly sized independent PNG files')


if __name__=='__main__':
    main()

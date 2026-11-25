#!/usr/bin/env python3
"""Check appearance API declarations in a user-supplied PZ JAR (stdlib only)."""
import argparse,hashlib,io,json,struct,zipfile
from pathlib import Path

def declarations(raw):
    f=io.BytesIO(raw)
    def u(n):return int.from_bytes(f.read(n),'big')
    if u(4)!=0xCAFEBABE:raise ValueError('Not a Java class')
    f.read(4);cp=[None]*u(2);i=1
    sizes={3:4,4:4,5:8,6:8,7:2,8:2,9:4,10:4,11:4,12:4,15:3,16:2,17:4,18:4,19:2,20:2}
    while i<len(cp):
        tag=u(1)
        if tag==1:cp[i]=f.read(u(2)).decode('utf-8',errors='replace')
        else:f.read(sizes[tag])
        i+=2 if tag in (5,6) else 1
    f.read(6);f.read(2*u(2))
    def members():
        out=set()
        for _ in range(u(2)):
            access,name,desc=u(2),cp[u(2)],cp[u(2)]
            if access&1:out.add((name,desc))
            for _ in range(u(2)):f.read(2);f.read(u(4))
        return out
    members()
    return members()

def inspect(path):
    requirements={
      'zombie/core/skinnedmodel/visual/HumanVisual':{'getSkinTextureIndex','setSkinTextureIndex','getSkinColor','setSkinColor','getHairModel','setHairModel','getBodyVisuals'},
      'zombie/core/skinnedmodel/visual/ItemVisual':{'getHue','setHue','getTint','setTint','getBaseTexture','setBaseTexture','getTextureChoice','setTextureChoice','setItemType'},
      'zombie/characters/SurvivorDesc':{'getHumanVisual','setFemale','setWornItem'},
      'zombie/ui/UI3DModel':{'setCharacter','setSurvivorDesc'},
      'zombie/iso/objects/IsoMannequin':{'getHumanVisual','getMannequinScriptName','setMannequinScriptName','getWornItems','rotate'},
      'zombie/iso/IsoObject':{'getContainer','setForwardIsoDirection','getForwardIsoDirection','setHighlighted','setHighlightColor','setOutlineHighlight'},
      'zombie/inventory/ItemContainer':{'getParent','getContainingItem','getOutermostContainer','clear','AddItem'},
      'zombie/characters/WornItems/WornItems':{'get','size','clear','setItem'},
      'zombie/characters/WornItems/WornItem':{'getItem','getLocation'},
      'zombie/core/ImmutableColor':{'getRedFloat','getGreenFloat','getBlueFloat'},
    }
    records={}
    with zipfile.ZipFile(path) as z:
        for cls,needed in requirements.items():
            raw=z.read(cls+'.class');methods=declarations(raw);names={n for n,_ in methods}
            missing=needed-names
            if missing:raise ValueError(cls+' missing '+repr(missing))
            records[cls]={'sha256':hashlib.sha256(raw).hexdigest(),'methods':sorted([list(m) for m in methods]),
                          'last_stand_methods_present':sorted(names & {'getLastStandString','loadLastStandString','createLastStandItem'})}
    return {'jar_sha256':hashlib.sha256(Path(path).read_bytes()).hexdigest(),'classes':records,
            'native_game_tested':False}

if __name__=='__main__':
    ap=argparse.ArgumentParser(description=__doc__);ap.add_argument('--jar',required=True);ap.add_argument('--output',type=Path)
    a=ap.parse_args();r=inspect(a.jar)
    if a.output:a.output.parent.mkdir(parents=True,exist_ok=True);a.output.write_text(json.dumps(r,indent=2)+'\n')
    print(json.dumps({k:{'sha256':v['sha256'],'last_stand_methods_present':v['last_stand_methods_present']} for k,v in r['classes'].items()},indent=2))

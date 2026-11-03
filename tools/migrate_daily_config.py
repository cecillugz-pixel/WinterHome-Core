#!/usr/bin/env python3
"""Migrate supplied daily content to 7/3 rules; never copy or change player state."""
import argparse,json,shutil
from pathlib import Path

def migrate(source,dest,enable_bound=False):
    source=Path(source);dest=Path(dest)
    if source.resolve()==dest.resolve() or dest.exists():
        raise ValueError('Destination must be a new staging directory, never the running configuration')
    cfg=json.loads((source/'config.json').read_text(encoding='utf-8-sig'))
    if cfg.get('schemaVersion')!=1:raise ValueError('unsupported schema')
    dest.mkdir(parents=True)
    cfg['daily']['taskCount']=7;cfg['daily']['maxRewardClaims']=3
    report={'source_task_count':0,'enabled_bound_tasks':[],'copied_player_states':0,'preserved_exclusive_groups':True}
    for folder in ('definitions','texts'):
        (dest/folder).mkdir()
        for p in sorted((source/folder).iterdir()):
            if not p.is_file() or p.name.startswith('_'):continue
            if folder=='texts':shutil.copyfile(p,dest/folder/p.name);continue
            d=json.loads(p.read_text(encoding='utf-8-sig'))
            d.setdefault('rewards',{})['guildReputation']=20 if d['category']=='COMBAT' else 0
            if enable_bound and d['id'] in ('daily_craft_lantern','daily_craft_whistle'):
                if not d['objective'].get('recipes'):raise ValueError('missing recipe binding')
                d['enabled']=True;report['enabled_bound_tasks'].append(d['id'])
            report['source_task_count']+=1
            (dest/folder/p.name).write_text(json.dumps(d,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
    (dest/'config.json').write_text(json.dumps(cfg,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
    (dest/'migration-report.json').write_text(json.dumps(report,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
    return report
if __name__=='__main__':
    ap=argparse.ArgumentParser(description=__doc__);ap.add_argument('--source',type=Path,required=True);ap.add_argument('--dest',type=Path,required=True)
    ap.add_argument('--enable-bound-craft',action='store_true',help='Explicit operator choice to enable supplied lantern/whistle definitions')
    a=ap.parse_args();print(json.dumps(migrate(a.source,a.dest,a.enable_bound_craft),ensure_ascii=False,indent=2))

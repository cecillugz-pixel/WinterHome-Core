#!/usr/bin/env python3
"""Execute the user's one-mainline decision using a frozen, SHA-checked plan.

Dry run by default. Archives every original branch head as a tag before deleting
any branch. Refuses moved heads/new branches; reruns are safe after interruption.
"""
import argparse,json,os,urllib.error,urllib.parse,urllib.request
from pathlib import Path

ROOT=Path(__file__).resolve().parents[1]

def converge(api,plan,apply=False):
    heads={r['name']:r['commit']['sha'] for r in api('GET','branches?per_page=100')}
    expected={r['name']:r['sha'] for r in plan['branches']}
    if set(heads)-{'main'}-set(expected):raise RuntimeError('Unreviewed branch appeared; stopping')
    for name,sha in heads.items():
        if name!='main' and sha!=expected[name]:raise RuntimeError('Branch moved since audit: '+name)
    if apply:
        if os.environ.get('GITHUB_REF')!='refs/heads/main':raise RuntimeError('Run from main only')
        if heads.get('main')!=os.environ.get('GITHUB_SHA'):raise RuntimeError('main moved; rerun the latest checked commit')
    # Archive all first, even if some heads disappeared after a partial run.
    for row in plan['branches']:
        tag=plan['tag_prefix']+row['name'];q=urllib.parse.quote(tag,safe='/')
        ref=api('GET','git/ref/tags/'+q,missing=True)
        if ref and (ref['object']['sha']!=row['sha'] or ref['object']['type']!='commit'):
            raise RuntimeError('Archive tag conflicts: '+tag)
        if not ref and apply:api('POST','git/refs',{'ref':'refs/tags/'+tag,'sha':row['sha']})
        if apply:
            check=api('GET','git/ref/tags/'+q)
            if check['object']['sha']!=row['sha']:raise RuntimeError('Archive verification failed')
    # No conversation comments are sent. Close only audited, unchanged old PRs.
    for row in plan['pull_requests']:
        pr=api('GET','pulls/'+str(row['number']))
        if pr['state']=='open':
            if pr['head']['sha']!=row['head_sha']:raise RuntimeError('PR changed since audit')
            if apply:api('PATCH','pulls/'+str(row['number']),{'state':'closed'})
    for row in plan['branches']:
        name=row['name'];q=urllib.parse.quote(name,safe='/')
        ref=api('GET','git/ref/heads/'+q,missing=True)
        if not ref:continue
        if ref['object']['sha']!=row['sha']:raise RuntimeError('Branch moved; preserved: '+name)
        if apply:api('DELETE','git/refs/heads/'+q)
        print(('Archived and removed ' if apply else 'Would archive and remove ')+name)
    if apply:
        remaining=api('GET','branches?per_page=100')
        if {r['name']for r in remaining}!={'main'}:raise RuntimeError('Branch convergence incomplete')
        print('Verified: main is the only remaining branch; original heads are archive tags.')

def main():
    ap=argparse.ArgumentParser(description=__doc__);ap.add_argument('--apply',action='store_true');a=ap.parse_args()
    plan=json.loads((ROOT/'docs/maintenance/branch-convergence-20261114.json').read_text())
    repo=os.environ.get('GITHUB_REPOSITORY',plan['repository'])
    if repo!=plan['repository']:raise RuntimeError('Repository mismatch')
    token=os.environ['GH_TOKEN']
    def api(method,path,data=None,missing=False):
        request=urllib.request.Request('https://api.github.com/repos/'+repo+'/'+path,
          data=json.dumps(data).encode() if data is not None else None,method=method,
          headers={'Authorization':'Bearer '+token,'Accept':'application/vnd.github+json','Content-Type':'application/json'})
        try:
            with urllib.request.urlopen(request) as response:
                raw=response.read();return json.loads(raw) if raw else None
        except urllib.error.HTTPError as exc:
            if missing and exc.code==404:return None
            raise RuntimeError(method+' '+path+' HTTP '+str(exc.code)) from None
    converge(api,plan,a.apply)

if __name__=='__main__':main()

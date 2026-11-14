"""Protect the one-time ref cleanup against moved heads and interrupted runs."""
import copy,os,sys,unittest
from pathlib import Path
from unittest.mock import patch
sys.path.insert(0,str(Path(__file__).resolve().parents[2]/'tools'))
from converge_branches import converge

PLAN={'branches':[{'name':'old/a','sha':'a'},{'name':'old/b','sha':'b'}],
      'tag_prefix':'archive/','pull_requests':[{'number':1,'head_sha':'a'}]}
class API:
    def __init__(self):
        self.heads={'main':'m','old/a':'a','old/b':'b'};self.tags={};self.pr='open';self.ops=[]
    def __call__(self,method,path,data=None,missing=False):
        if method=='GET' and path.startswith('branches?'):return [{'name':n,'commit':{'sha':s}}for n,s in self.heads.items()]
        if method=='GET' and path.startswith('git/ref/'):
            kind,name=path[len('git/ref/'):].split('/',1);sha=(self.heads if kind=='heads' else self.tags).get(name)
            if sha:return {'object':{'sha':sha,'type':'commit'}}
            if missing:return None
            raise AssertionError('Missing '+path)
        if method=='POST':
            self.tags[data['ref'][len('refs/tags/'):]]=data['sha'];self.ops.append(('tag',data['sha']));return
        if path=='pulls/1':
            if method=='GET':return {'state':self.pr,'head':{'sha':'a'}}
            self.pr=data['state'];self.ops.append(('close',1));return
        if method=='DELETE':
            assert set(self.tags.values())=={'a','b'},'Never delete before ALL heads are archived'
            del self.heads[path[len('git/refs/heads/'):]];self.ops.append(('delete',path));return
        raise AssertionError((method,path))

class ConvergenceTests(unittest.TestCase):
    def apply(self,api):
        with patch.dict(os.environ,{'GITHUB_REF':'refs/heads/main','GITHUB_SHA':'m'}):converge(api,PLAN,True)
    def test_dry_run_mutates_nothing(self):
        a=API();converge(a,PLAN);self.assertEqual(a.ops,[])
    def test_archives_all_before_deleting_and_is_idempotent(self):
        a=API();self.apply(a);self.assertEqual(a.heads,{'main':'m'});self.assertEqual(a.pr,'closed')
        count=len(a.ops);self.apply(a);self.assertEqual(len(a.ops),count)
    def test_moved_branch_is_preserved_before_writes(self):
        a=API();a.heads['old/a']='new'
        with self.assertRaises(RuntimeError):self.apply(a)
        self.assertEqual(a.ops,[])
    def test_new_branch_stops_before_writes(self):
        a=API();a.heads['unexpected']='x'
        with self.assertRaises(RuntimeError):self.apply(a)
        self.assertEqual(a.ops,[])
    def test_moved_main_stops_before_writes(self):
        a=API();a.heads['main']='new'
        with self.assertRaises(RuntimeError):self.apply(a)
        self.assertEqual(a.ops,[])
    def test_conflicting_archive_stops_before_deletion(self):
        a=API();a.tags['archive/old/a']='other'
        with self.assertRaises(RuntimeError):self.apply(a)
        self.assertEqual(a.ops,[])
    def test_partial_previous_run_keeps_archived_history(self):
        a=API();a.tags['archive/old/a']='a';del a.heads['old/a'];self.apply(a)
        self.assertEqual(a.tags,{'archive/old/a':'a','archive/old/b':'b'})

if __name__=='__main__':unittest.main()

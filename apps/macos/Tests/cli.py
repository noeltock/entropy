"""Read-only contract checks on a completed Entropy scan."""
import json
import pathlib
import subprocess
import sys
exe = pathlib.Path(sys.argv[1] if len(sys.argv) == 2 else "build/Entropy.app/Contents/Helpers/entropy").resolve()
def check(*args, code=0, reason=None):
    p = subprocess.run([exe, *args], capture_output=True, text=True)
    obj = json.loads(p.stdout)
    assert p.returncode == code, (args,code,p.returncode,obj.get('error'),obj.get('message'))
    assert obj['ok'] == (code == 0)
    assert obj['schema_version'] == 1 and obj['executed'] is False
    if reason:
        assert obj['error'] == reason and 'items' not in obj and 'review_request' not in obj
    return obj
s = check('status', '--json')
run = str(s['run'])
items = check('list', '--run', run)['items']
protected = check('list', '--protected')['items']
available = check('list', '--reviewable')['items']
assert len(protected) == s['protected_count'] and len(available) == s['reviewable_count']
assert len(items) == len(available) + len(protected)
assert all(x['protected'] for x in protected)
assert all(not x['protected'] for x in available)
assert all('paths' not in x for x in items)
assert all('memory_bytes' not in x or 'occupied_bytes' not in x for x in items)
assert {x['id'] for x in s['recommendations']} == {x['id'] for x in available if x['recommended']}
for item in protected:
    if item['id']:
        check('plan', '--run', run, item['id'],code=5,reason='protected')
if available:
    a=available[0]['id']
    ids=[x['id'] for x in available]
    detail=check('show','--run',run,a)['item']
    assert detail['paths']
    plan=check('plan','--run',run,*ids)
    assert plan['requires_approval'] and plan['requires_live_recheck']
    assert run in plan['review_request'] and 'Do not delete' in plan['review_request']
    assert len(plan['items'])==len(ids) and plan['items'][0]==detail
    for row in plan['items']:
        assert row['paths'] and row['id'] in plan['review_request']
    check('plan','--run',run,a,a,code=2,reason='usage')
    held=next((x['id'] for x in protected if x['id']),None)
    if held: check('plan','--run',run,a,held,code=5,reason='protected')
check('plan','--run',str(s['run']-1),'E15',code=4,reason='stale_run')
check('list','--run',str(s['run']-1),code=4,reason='stale_run')
check('show','--run',run,'E9999999',code=4,reason='unknown_id')
for args in [('plan','E15'),('plan','--run',run,'-'),('plan','--run',run,'E1;echo'),('plan','--run',run,'E15','--force'),('clean',),('delete',),('list','--reviewable','--protected')]:
    check(*args,code=2,reason='usage')
print("Passed JSON, status, filters, show, plan, rejection cases and no partial selection",run,len(items),len(available),len(protected))

# Only the disposable test home may be used for session lifecycle fixtures.
import os
if 'ENTROPY_FIXTURE_HOME' in os.environ:
    home = pathlib.Path(os.environ['ENTROPY_FIXTURE_HOME'])
    scratch = home / 'scratch'
    scratch.mkdir()
    start = check('session', 'begin', str(scratch))['session']
    sid = start['id']
    assert 'folder' not in start and not start['cleanup_supported']
    (scratch / 'test').write_bytes(os.urandom(65536))
    observed = check('session', 'status', sid)['session']
    assert observed['delta_bytes'] > 0 and observed['finished'] is None
    end = check('session', 'finish', sid)['session']
    assert end['finished'] and end['delta_bytes'] == observed['delta_bytes']
    assert check('session', 'finish', sid)['session'] == end
    assert check('session', 'list')['sessions'][0] == end
    again = check('session', 'begin', str(scratch))['session']
    scratch.rename(home / 'saved')
    scratch.mkdir()
    replaced = check('session', 'finish', again['id'])['session']
    assert replaced['observation'] == 'replaced' and replaced['observed_bytes'] is None
    alias = home / 'alias'
    alias.symlink_to(scratch)
    for invalid in [home, alias, home.parent]:
        check('session','begin',str(invalid),code=3,reason='unavailable')
    print('PASS session identity, allocation, redaction and immutable finish')

"""Compare preserved local signing inputs with the fetched tree and Jamaica publisher snapshot."""
import csv, hashlib, json, os, subprocess, sys
from decimal import Decimal
from pathlib import Path
from zipfile import ZipFile
source='3f3fe29c8c41aad866792ae8ede7883cdce3726a'
release=Path(sys.argv[1]).resolve()
snapshot=json.loads(Path(sys.argv[2]).read_text())
def check(test,label):
    if not test:raise SystemExit('Verification failed for '+label)
def git(*args):
    return subprocess.check_output(['git',*args])
git('merge-base','--is-ancestor',source,'origin/prep/apple-2.0.4-46')
scope=['android','lib','packages','third_party','assets','pubspec.yaml','pubspec.lock']
manifest=json.loads((release/'verification/signed-inputs.json').read_text())
entries=git('ls-tree','-rz',source,'--',*scope).rstrip(b'\x00').split(b'\x00')
objects={row.split(b'\t',1)[1].decode():row.split(b'\t')[0].split()[2] for row in entries}
check(set(objects)==set(manifest),'file list')
with subprocess.Popen(['git','cat-file','--batch'],stdin=subprocess.PIPE,stdout=subprocess.PIPE) as proc:
    for path,oid in objects.items():
        proc.stdin.write(oid+b'\n')
        proc.stdin.flush()
        actual,kind,size=proc.stdout.readline().split()
        check(actual==oid and kind==b'blob','Git object')
        data=proc.stdout.read(int(size))
        check(proc.stdout.read(1)==b'\n','object length')
        check(hashlib.sha256(data).hexdigest()==manifest[path],path)
    proc.stdin.close()
check(not git('diff','--name-only',source,'--',*scope),'Android sources changed')
print('Preserved build input files match Git commit',source,len(objects))
aab=release/'grace-connect-2.0.4+46.aab'
check(hashlib.sha256(aab.read_bytes()).hexdigest()=='06e7ed4d9fa1d4f9790bd36fb23282b4b93ad46784153af8d8e641b53a77d94a','signed AAB digest')
with ZipFile(aab) as z:
    for abi in ['armeabi-v7a','arm64-v8a','x86_64']:
        code=z.read('base/lib/'+abi+'/libapp.so')
        check(all(b in code for b in [b'grace_participate',b'google-play-church-billing',b'one-month-free',b'quarterly',b'annual']),abi)
        check(b'license_status' not in code and b'License lab' not in code,abi+' internal client exclusion')
print('Signed artifact matches original upload digest and excludes the license lab')
prices=json.loads(git('show',source+':docs/apple/play-jm-usd.json'))
check(snapshot['mode']=='test','test mode')
output=[]
for r in snapshot['rows']:
    check(r['productId'].startswith('grace_connect_tier_'),'product')
    tier=r['productId'].removeprefix('grace_connect_')
    period={'monthly':'P1M','quarterly':'P3M','annual':'P1Y'}[r['id']]
    name=tier+'.'+r['id']
    check(period!='P1Y' or int(tier.split('_')[2])<=300,name)
    m=r['jm']
    price=Decimal(m.get('units',0))+Decimal(m.get('nanos',0))/1000000000
    check(price==Decimal(prices.pop(name)) and m['currencyCode']=='USD' and price>0,name+' price')
    check(r.get('jamaica') and r.get('jmTrial') and r['plan']==r['trial'] and r['plan'] in ('ACTIVE','DRAFT'),name+' eligibility')
    if r['plan']=='ACTIVE':check(r.get('ready'),name+' offer')
    output.append([r['productId'],r['id'],period,f'{price:.2f}','USD','JM',r['plan'],'one-month-free','P1M',r['trial'],'Hold' if r['plan']=='DRAFT' else 'Already active'])
check(not prices and len(output)==25,'catalogue coverage')
for state,key in [('ACTIVE','active'),('DRAFT','draft')]:
    count=sum(r[6]==state for r in output)
    check(snapshot[key]=={'plans':count,'trials':count},key+' durations and offer phases')
    print(state,count,'plans and eligible zero-price one-month offers')
with Path('docs/android/jamaica-plans.csv').open('w',newline='') as out:
    w=csv.writer(out,lineterminator='\n')
    w.writerow(['Product','Base plan','Period','Price','Currency','Market','Plan status','Offer','Free period','Offer status','Activation'])
    w.writerows(output)
print('All 25 Jamaica amounts match the prior Publisher snapshot exactly')

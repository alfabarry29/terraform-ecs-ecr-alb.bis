import os,sys,json,subprocess as sp,tempfile,shutil,collections,hashlib,re
from pathlib import Path as P
def check(ok,msg):
    if not ok:sys.exit("HOLD — "+msg)
repo=P.cwd()
baseline=json.loads((repo/"ci/trivy-baseline.json").read_text())
def git(*args):return sp.check_output(["git",*args],cwd=repo)
head="HEAD"
files=git("ls-tree","-r","--name-only",head).decode().splitlines()
def read(label,num):
    stem=d/(label+'-'+str(num))
    log=stem.with_suffix('.log').read_text(errors='replace')
    check(not re.search(r'\b(WARN|ERROR|FATAL)\b|falling back|fallback|using embedded',log,re.I),label+' diagnostics')
    doc=json.loads(stem.with_suffix('.json').read_bytes())
    rows=[]
    for target in doc['Results']:
        if target.get('Type')!='terraform':continue
        for m in target.get('Misconfigurations') or []:
            c=m.get('CauseMetadata') or {}
            code=m['ID']
            status=m.get('Status','FAIL')
            check(status in ('FAIL','PASS'),'review status '+str(status))
            resource=str(c.get('Resource',''))
            location=str(target.get('Target','')).replace('\\','/')
            for marker in ('/source/','/bootstrap/state/'):
                if marker in location:location=location.rsplit(marker,1)[-1]
            rows.append((code,status,m.get('Severity',''),resource,location))
    return sorted(rows)
def fingerprint(row):
    return hashlib.sha256(json.dumps(row,separators=(',',':')).encode()).hexdigest()
tool=shutil.which('trivy')
check(tool,'Trivy unavailable')
with tempfile.TemporaryDirectory() as t:
    temp=P(t)
    env=dict(PATH=os.environ['PATH'],HOME=t,TMPDIR=t,AWS_EC2_METADATA_DISABLED='true',AWS_CONFIG_FILE='/dev/null',AWS_SHARED_CREDENTIALS_FILE='/dev/null')
    version=sp.check_output([tool,'--version'],cwd=t,env=env,text=True).splitlines()[0]
    check(version.strip()=='Version: 0.77.0','review scanner version '+version)
    out=d=temp/'reports'
    out.mkdir()
    cache=temp/'cache'
    pin=baseline['bundle']
    offline=os.environ.get('QUALIFIED_CACHE')
    if offline:shutil.copytree(offline,cache)
    else:cache.mkdir()
    env.update(TRIVY_CACHE_DIR=str(cache),TRIVY_DISABLE_TELEMETRY='true')
    def digest():
        info=sp.check_output([tool,'--cache-dir',str(cache),'--version'],cwd=temp,env=env,text=True)
        m=re.search(r'(?im)^\s*Checks? Bundle:\s*Digest:\s*(sha256:[a-f0-9]{64})',info)
        check(m,'bundle digest unavailable')
        return m[1]
    def scan(label,cwd,seed=False):
        log=out/(label+'.log')
        report=out/(label+'.json')
        args=[tool,'config','--cache-dir',str(cache),'--disable-telemetry','--skip-version-check','--misconfig-scanners','terraform','--include-non-failures','--format','json','--output',str(report),'--exit-code','0']
        if not seed:args+=['--skip-check-update','--tf-vars','phase84.tfvars']
        with log.open('wb') as f:
            p=sp.run(args+['.'],cwd=cwd,env=env,stdout=f,stderr=f,timeout=480)
        text=log.read_text(errors='replace')
        flags=re.findall(r'\b(?:WARN|ERROR|FATAL)\b',text)
        hints=[s for s in ['embedded','fallback','falling back','timeout','denied','rate limit','no such file','unknown flag','certificate','not found','failed to download','too many requests'] if s in text.lower()]
        print(label,'exit',p.returncode,'flags',flags,'keywords',hints)
        check(p.returncode==0 and not flags and not re.search('falling back|fallback|using embedded',text,re.I) and report.exists(),'review '+label+' diagnostics')
        rows=[m for r in json.loads(report.read_bytes()).get('Results') or [] if r.get('Type')=='terraform' for m in r.get('Misconfigurations') or []]
        check(rows and all(re.fullmatch('[A-Za-z0-9_-]+',m['ID']) for m in rows),'empty or unexpected report')
        return sorted((m['ID'],m.get('Status','FAIL'),m.get('Severity',''),str((m.get('CauseMetadata') or {}).get('Resource',''))) for m in rows)
    if not offline:
        probe=temp/'probe'
        probe.mkdir()
        (probe/'main.tf').write_text('resource "aws_lb" "probe" {\n  internal = false\n  load_balancer_type = "application"\n}\n')
        check(any(x[:2]==('AWS-0052','FAIL') for x in scan('seed',probe,True)),'seed control')
    check(digest()==pin,'check bundle changed. Review required before scanning')
    src=temp/'source'
    src.mkdir()
    sp.run(['tar','-xf','-','-C',str(src)],input=git('archive','--format=tar',head),check=True)
    check(not any(p.is_symlink() for p in src.rglob('*')) and sorted(str(p.relative_to(src)) for p in src.rglob('*') if p.is_file())==sorted(files),'archive inventory')
    boot=temp/'bootstrap'
    shutil.move(src/'bootstrap',boot)
    demo=(src/'dev.tfvars').read_text()+'\nenvironment = "dev"\nnetwork_mode = "managed"\nmanaged_zone_ids = ["use1-az1","use1-az2"]\n'
    off='certificate = { mode = "disabled" }'
    check(demo.count(off)==1,'certificate input')
    tls=demo.replace(off,'certificate = { mode = "existing", hostname = "demo.example.com", arn = "arn:aws:acm:us-east-1:123456789012:certificate/00000000-0000-0000-0000-000000000001" }')
    training='''owner = "123456789012"
buckets = { nonproduction = "saliou-tfstate-training-example" }
roles = {
 dev = "arn:aws:iam::123456789012:role/SaliouTfStateWriter-dev"
 test = "arn:aws:iam::123456789012:role/SaliouTfStateWriter-test"
 staging = "arn:aws:iam::123456789012:role/SaliouTfStateWriter-staging"
}
training_access = { operator_arn = "arn:aws:iam::123456789012:user/Example", backup_bucket = "saliou-tfbackup-training-example" }
'''
    endpoints='outbound_mode = "endpoints"\n'
    key='arn:aws:kms:us-east-1:123456789012:key/22222222-2222-2222-2222-222222222222'
    keyed=tls.replace('input_profile = "dev"','input_profile = "test"').replace('environment = "dev"','environment = "test"')+endpoints
    check('input_profile = "test"' in keyed and 'environment = "test"' in keyed,'test profile')
    keyed+=f'cloudwatch_kms_key_arn = "{key}"\necr_kms_key_arn = "{key}"\n'
    scenarios=[('http-endpoints',src,demo+endpoints),('tls-endpoints',src,tls+endpoints),
               ('tls-single-nat',src,tls+'outbound_mode = "single_nat"\n'),
               ('tls-per-az',src,tls+'outbound_mode = "nat_per_az"\n'),
               ('tls-test-keys',src,keyed),('training',boot/'state',training)]
    cw=src/'modules/cloudwatch/main.tf'
    text=cw.read_text()
    absent,n=re.subn(r'(?m)^ +kms_key_id\s*=\s*var\.kms_key_arn *\n','',text)
    check(n==1,'CloudWatch control anchor')
    scenarios.append(('absent-key-control',src,tls+endpoints))
    results={}
    for label,cwd,values in scenarios:
        if label=='absent-key-control':cw.write_text(absent)
        (cwd/'phase84.tfvars').write_text(values)
        a=scan(label+'-1',cwd)
        check(digest()==pin,'bundle changed')
        rows=read(label,1)
        expected=baseline['fingerprints'][label]
        observed=sorted(map(fingerprint,rows))
        failures=collections.Counter(x[0] for x in rows if x[1]=='FAIL')
        print(label,len(rows),'records. Existing findings',dict(failures))
        if observed!=expected:
            print(label,'new or changed records',len(list((collections.Counter(observed)-collections.Counter(expected)).elements())))
            sys.exit('HOLD — review changed findings or coverage for '+label)
        results[label]=len(rows)
    check(set(results)==set(baseline['fingerprints']) and sum(results.values())==560,'scenario coverage')
    print('PASS — baseline matched. Existing findings remain open, including default CloudWatch and ECR customer keys.')

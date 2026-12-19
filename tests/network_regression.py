"""Run the complete mocked suite with python3 tests/network_regression.py.

Only a private temporary copy receives assertion outputs and negative cases.
The normal module interface and the caller's Terraform state stay untouched.
"""
import hashlib, json, os, re, shutil, subprocess, sys, tempfile
from pathlib import Path as P

def require(ok, message):
    if not ok:
        raise SystemExit(message)

def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

require(sys.argv[1:] in ([], ['--prepare-only']), 'Usage: network_regression.py [--prepare-only]')
src=P(__file__).resolve().parents[1]
run=P(tempfile.mkdtemp(prefix="network-review.",dir=os.getenv("NETWORK_TEST_LOG_DIR")))
print("Test logs",run,flush=True)
work=run/"source"
work.mkdir()
for p in [*src.glob("*.tf"),src/".terraform.lock.hcl",src/"terraform.tfvars",src/"dev.tfvars"]:
    shutil.copy(p,work/p.name)
for name in ("frontend","scripts","modules","tests"):
    shutil.copytree(src/name,work/name,ignore=shutil.ignore_patterns(".terraform","__pycache__","*.tfstate*"))
os.chdir(work)
# Only mocked assertions consume the ECS contracts.
ecs_views = P("modules/ecs/test_views.tf")
require(not ecs_views.exists(), "ECS test view conflict")
shutil.copyfile("tests/network_cases/ecs-views.tf.inc", ecs_views)
ecr_views = P("modules/ecr/test_views.tf")
require(not ecr_views.exists(), "ECR test view conflict")
shutil.copyfile("tests/network_cases/ecr-views.tf.inc", ecr_views)
net=P("modules/networking")
fixtures=P("tests/network_cases")
records=json.loads((fixtures/"cases.json").read_text())
# Expose the actual resources only inside the disposable test copy.
edge_views = P("modules/edge/test_views.tf")
require(not edge_views.exists(), "edge test view conflict")
addresses = ("aws_lb.app_alb", "aws_lb_target_group.app_tg",
             "aws_lb_listener.https", "aws_lb_listener.app_listener")
edge_views.write_text("".join('output "test_' + a.replace(".", "_") +
                              '" {\n  value = ' + a + '\n}\n' for a in addresses))
jobs=[]
for filename,names,neg in records:
    f=P(filename)
    if neg:
        origin=neg[2]
        header=P(origin).read_text().split('\nrun "')[0]
        block=(fixtures/(names[0]+".hcl")).read_text()
        f.write_text(header+"\n"+block)
        neg=neg[:2]
    else:
        extra=fixtures/(f.name+".inc")
        if extra.exists():
            header,*blocks=re.split(r'(?m)(?=^run ")',f.read_text().rstrip()+"\n\n"+extra.read_text())
            by_name={block.split('"')[1]:block.rstrip() for block in blocks}
            require(len(blocks)==len(by_name)==len(names),filename)
            f.write_text(header+"\n\n".join(by_name[n] for n in names)+"\n")
    raw=f.read_text()
    for address in addresses:
        raw = re.sub(r'(?<![\w.])' + re.escape(address) + r'\b',
                     'module.edge.test_' + address.replace('.', '_'), raw)
    require(not re.search(r'target\s*=\s*module.edge.test_', raw), 'invalid override')
    if f.name == 'transport.tftest.hcl':
        require('length(module.edge.test_aws_lb_listener_https) == 0' in raw, 'missing listener count')
    f.write_text(raw)
    require(sorted(re.findall(r'(?m)^run "(\w+)"',raw))==sorted(names),filename)
    require(re.findall(r'(?m)^  command\s*=\s*(\w+)',raw)==['plan']*len(names),filename)
    require(all('mock_provider "'+x+'"' in raw for x in ('aws','null')),filename)
    jobs.append((f,names,neg))
require(sum(len(n) for f,n,e in jobs)==179 and sum(bool(e) for f,n,e in jobs)==38,"case coverage")
messages=[next(e[1] for f,n,e in jobs if n==["missing_review"])]
mapping={"missing_review":0}
# Generate assertion access only in this disposable child module.
views=json.loads((fixtures/"views.json").read_text())
overlay=net/"test_views.tf"
require(not overlay.exists(),"test view conflict")
overlay.write_text("\n".join('output "'+k+'" {\n  value = '+v+'\n}\n' for k,v in views.items()))
def manifest():
    (run/'checksums.sha256').write_text(''.join(sha(p)+'  '+str(p.relative_to(run))+'\n' for p in sorted(run.rglob('*')) if p.is_file() and not p.is_symlink() and p.name!='checksums.sha256' and '.terraform' not in p.parts))
root_lock=work/'.terraform.lock.hcl'
iam_lock=work/'modules/iam/.terraform.lock.hcl'
aws=re.findall(rb'(?ms)^provider "registry\.terraform\.io/hashicorp/aws" \{.*?^\}\n',root_lock.read_bytes())
require(len(aws)==1 and b'"5.100.0"' in aws[0] and b'h1:' in aws[0], 'Unexpected AWS lock entry')
iam_lock.write_bytes(aws[0])
def verify_locks():
    require(sha(root_lock)==sha(src/'.terraform.lock.hcl') and iam_lock.read_bytes()==aws[0], 'Lockfile drift')
verify_locks()
print('IAM lock prepared with only the pinned AWS 5.100.0 entry',flush=True)
manifest()
if sys.argv[1:] == ['--prepare-only']: sys.exit(0)
env={k:v for k,v in os.environ.items() if not k.startswith(('TF_','AWS_','TERRAFORM_'))}
env.update(AWS_EC2_METADATA_DISABLED='true',AWS_SHARED_CREDENTIALS_FILE='/dev/null',AWS_CONFIG_FILE='/dev/null',CHECKPOINT_DISABLE='1',TF_IN_AUTOMATION='1')
def execute(label,args,cwd=work,check=True):
    print(label,flush=True)
    r=subprocess.run(args,cwd=cwd,env=env,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True)
    (run/(label+'.log')).write_text(r.stdout)
    if check and r.returncode: sys.exit(r.stdout[-1800:])
    return r
def matches(d,addr,msg):
    base=addr.split('[')[0]
    kind,t,n=('data' if '.data.' in base else 'resource',*base.split('.')[-2:])
    context=f'{kind} "{t}" "{n}"'
    summary='Resource '+('postcondition' if kind=='data' else 'precondition')+' failed'
    if d.get('summary')!=summary or d.get('detail','').strip()!=msg: return False
    actual=d.get('address')
    if actual and not re.fullmatch(re.escape(addr)+(r'(?:\[0\]|\["[^"]+"\])?' if '[' not in addr else ''),actual): return False
    loc=d.get('range') or {}
    for p in net.glob('network*.tf'):
        if loc.get('filename')!=p.as_posix(): continue
        source=p.read_text()
        if source.count('"'+msg+'"')!=1: return False
        prefix=source.split('"'+msg+'"')[0]
        owner=re.findall(r'(?m)^((?:resource|data) "\w+" "\w+") \{',prefix)[-1]
        line=len(prefix[:prefix.rindex('      condition ')].splitlines())+1
        return owner==context and loc.get('start',{}).get('line')==line and (d.get('snippet') or {}).get('context',context)==context
    return False
failures=[]
try:
    unit = execute('python',[sys.executable,'-m','unittest','discover','-s','tests'])
    require(re.search(r'Ran 15 tests? in ',unit.stdout) and re.search(r'(?m)^OK$',unit.stdout),'Python suite incomplete')
    require(shutil.which('terraform'),'Terraform unavailable on PATH')
    for label,cwd in [('root',work),('iam',work/'modules/iam')]:

        execute(label+'-init',['terraform','init','-backend=false','-input=false','-lockfile=readonly','-no-color'],cwd)
        verify_locks()
        execute(label+'-validate',['terraform','validate','-no-color'],cwd)
        if label=='iam': execute('iam-tests',['terraform','test','-no-color','-filter=tests/permissions.tftest.hcl'],cwd)
    for f,names,neg in jobs:
        r=execute(f.name,['terraform','test','-json','-filter='+str(f)],check=False)
        records=[json.loads(x) for x in r.stdout.splitlines() if x.strip()]
        errors=[x['diagnostic'] for x in records if x.get('diagnostic',{}).get('severity')=='error']
        runs=[x['test_run'] for x in records if x.get('type')=='test_run' and x['test_run'].get('progress')=='complete']
        if neg:
            addr,msg=neg
            wanted=[msg]
            if names==['bad_nat']: wanted.append(msg)
            if names==['mismatched_zones']: wanted.append(messages[mapping['missing_review']])
            ok=(len(runs)==1 and runs[0]['run']==names[0] and runs[0]['status'] in ('error','fail')
                and r.returncode==1 and sorted(d.get('detail','').strip() for d in errors)==sorted(wanted)
                and all(matches(d,addr,d['detail'].strip()) for d in errors))
        else:
            ok=(r.returncode==0 and not errors and sorted((x['run'],x['status']) for x in runs)==sorted((n,'pass') for n in names))
        if not ok:
            report=dict(file=str(f),exit=r.returncode,expected=neg,runs=[(x['run'],x['status']) for x in runs],errors=[(d.get('address'),d.get('summary'),d.get('detail','')[:250],d.get('range',{}).get('start',{}).get('line')) for d in errors])
            failures.append(report)
            (run/'unqualified.json').write_text(json.dumps(failures,indent=2))
            print('Unqualified:',report,flush=True)
            if not runs: sys.exit('No completed runs. Inspect '+str(run/(f.name+'.log')))
    if not failures: print('179 root cases accepted under the isolated harness',flush=True)
    edge_views.unlink()
    ecs_views.unlink()
    ecr_views.unlink()
    for suite in ['security_policy','security_mutations','transport_mutations','review_policy','remediation_controls','remediation_mutations','remediation_policy']:
        r=execute(suite,[sys.executable,'-u','tests/'+suite+'.py'],check=False)
        if r.returncode:
            failures.append(dict(suite=suite,exit=r.returncode))
            print('Unqualified',suite,r.stdout[-1100:],flush=True)
        else: print('Completed',suite,flush=True)
    (run/'results.json').write_text(json.dumps(dict(unqualified=failures,scope='isolated mocked tests only'),indent=2))
    require(not failures,'Unqualified checks. See '+str(run/'results.json'))
    print('Mocked suite complete. Stateful migration remains unverified.')
finally:
    verify_locks()
    os.chdir(run)
    shutil.rmtree(work)
    manifest()

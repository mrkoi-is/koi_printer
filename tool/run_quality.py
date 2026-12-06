#!/usr/bin/env python3
"""Run the local CI checks with fresh coverage and machine-readable exit evidence."""
import argparse,datetime,hashlib,json,os,shutil,subprocess,time
from coverage_start import start
from pathlib import Path
root=Path(__file__).resolve().parent.parent
p=argparse.ArgumentParser();p.add_argument('--repeat',type=int,default=1);p.add_argument('--output',default='build/quality');p.add_argument('--skip-static',action='store_true');args=p.parse_args()
if args.repeat<1:raise SystemExit('--repeat must be positive')
output=(root/args.output).resolve();output.mkdir(parents=True,exist_ok=True)
env=dict(os.environ);env['PUB_HOSTED_URL']='https://pub.dev'
records=[]
def run(name,command,cwd=root):
 start=time.time();log=output/(name+'.log')
 with log.open('w') as stream:result=subprocess.run(command,cwd=cwd,env=env,stdout=stream,stderr=subprocess.STDOUT)
 record={'name':name,'command':command,'cwd':str(cwd),'exitCode':result.returncode,'elapsedSeconds':round(time.time()-start,3),'log':str(log.relative_to(root)),'finishedUtc':datetime.datetime.now(datetime.timezone.utc).isoformat()}
 records.append(record);(output/'checks.json').write_text(json.dumps(records,indent=2)+'\n')
 print(f'{name}: exit={result.returncode}, {record["elapsedSeconds"]}s',flush=True)
 if result.returncode:raise SystemExit(result.returncode)
def snapshot():
 files=[]
 for name in ['koi_printer_command','koi_printer_connection','koi_printer','koi_printer_editor']:
  base=root/name
  for folder in ['lib','test']:
   files+=list((base/folder).rglob('*.dart'))
  files.append(base/'pubspec.yaml')
  files+=list((base/'assets').rglob('*')) if (base/'assets').exists() else []
  example=base/'example'
  if (example/'pubspec.yaml').is_file(): files.append(example/'pubspec.yaml')
  for folder in ['lib','test','bin']:
   files+=list((example/folder).rglob('*.dart'))
 files += [root/'pubspec.yaml',root/'pubspec.lock']
 files += list((root/'tool').glob('*.py'))
 files += list((root/'tool').glob('*.json'))
 return {str(f.relative_to(root)):hashlib.sha256(f.read_bytes()).hexdigest() for f in sorted(files) if f.is_file()}
run('dependencies',['flutter','pub','get','--enforce-lockfile'])
run('coverage-inventory',['python3','tool/generate_coverage_loaders.py'])
run('readme-examples',['python3','tool/generate_readme_compile_test.py'])
if not args.skip_static:
 run('format',['dart','format','--output=none','--set-exit-if-changed','koi_printer_command','koi_printer_connection','koi_printer','koi_printer_editor'])
 run('analyze',['flutter','analyze','--no-pub'])
 run('analyze-sdk-example',['flutter','analyze','--no-pub'],root/'koi_printer/example')
 run('analyze-other-examples',['flutter','analyze','--no-pub','koi_printer_editor/example/lib','koi_printer_connection/example/lib'])
 run('coverage-gate-contract',['python3','-m','unittest','tool.test_coverage_gate'])
initial=snapshot();(output/'source-sha256.json').write_text(json.dumps(initial,indent=2)+'\n')
for iteration in range(1,args.repeat+1):
 for package in ['koi_printer_command','koi_printer_connection','koi_printer','koi_printer_editor']:
  directory=root/package;coverage=directory/'coverage'
  start(directory)
  label=f'run{iteration}-{package}'
  if package=='koi_printer_command':
   run(label,['dart','test','--coverage=coverage/raw','--concurrency=1','--reporter=expanded'],directory)
   run(label+'-lcov',['dart','run','coverage:format_coverage','--lcov','--in=coverage/raw','--out=coverage/lcov.info','--packages=../.dart_tool/package_config.json','--report-on=lib'],directory)
  else:run(label,['flutter','test','--no-pub','--coverage','--concurrency=1','--reporter=expanded'],directory)
  run(label+'-gate',['python3',str(root/'tool/check_coverage.py'),str(directory)])
  shutil.copyfile(coverage/'lcov.info',output/(label+'.lcov'))
  shutil.copyfile(coverage/'summary.txt',output/(label+'-coverage.json'))
 run(f'run{iteration}-sdk-example',['flutter','test','--no-pub','--reporter=expanded'],root/'koi_printer/example')
 if snapshot()!=initial:raise SystemExit('Source changed during validation; evidence is stale')
print('All checks completed with unchanged source hashes.',flush=True)

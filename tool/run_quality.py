#!/usr/bin/env python3
"""Run the local CI checks with fresh coverage and machine-readable exit evidence."""
import argparse,datetime,hashlib,json,os,shutil,subprocess,time
from coverage_start import start
from pathlib import Path
root=Path(__file__).resolve().parent.parent
packages=['koi_printer_command','koi_printer_connection','koi_printer','koi_printer_editor']
p=argparse.ArgumentParser()
p.add_argument('--repeat',type=int,default=1)
p.add_argument('--output',default='build/quality')
p.add_argument('--skip-static',action='store_true')
p.add_argument('--offline',action='store_true',help='Restore dependencies from the local pub cache')
args=p.parse_args()
if args.repeat<1:raise SystemExit('--repeat must be positive')
output=(root/args.output).resolve();output.mkdir(parents=True,exist_ok=True)
env=dict(os.environ);env['PUB_HOSTED_URL']='https://pub.dev'
env['KOI_PRINTER_EVIDENCE_DIR']=str(output/'failures')
records=[]
def run(name,command,cwd=root):
 start=time.time();log=output/(name+'.log')
 with log.open('w') as stream:result=subprocess.run(command,cwd=cwd,env=env,stdout=stream,stderr=subprocess.STDOUT)
 record={'name':name,'command':command,'cwd':str(cwd),'exitCode':result.returncode,'elapsedSeconds':round(time.time()-start,3),'log':str(log.relative_to(root)),'finishedUtc':datetime.datetime.now(datetime.timezone.utc).isoformat()}
 records.append(record);(output/'checks.json').write_text(json.dumps(records,indent=2)+'\n')
 print(f'{name}: exit={result.returncode}, {record["elapsedSeconds"]}s',flush=True)
 if result.returncode:
  print('\n'.join(log.read_text(errors='replace').splitlines()[-100:]),flush=True)
  raise SystemExit(result.returncode)
def run_tests(label,command,directory):
 report=output/(label+'-events.jsonl')
 summary=output/(label+'-tests.json')
 report.unlink(missing_ok=True)
 summary.unlink(missing_ok=True)
 run(label,[*command,'--file-reporter=json:'+str(report)],directory)
 run(label+'-evidence',['python3','-B','tool/conformance/test_events.py',str(directory),str(report),str(summary)])
def snapshot():
 files=[]
 for name in packages:
  base=root/name
  for folder in ['lib','test','integration_test','tool']:
   files+=list((base/folder).rglob('*.dart'))
  files.append(base/'pubspec.yaml')
  files+=list((base/'assets').rglob('*')) if (base/'assets').exists() else []
  example=base/'example'
  if (example/'pubspec.yaml').is_file(): files.append(example/'pubspec.yaml')
  for folder in ['lib','test','bin','integration_test','tool']:
   files+=list((example/folder).rglob('*.dart'))
 files += [root/'pubspec.yaml',root/'pubspec.lock']
 files += list((root/'tool').glob('*.py'))
 files += list((root/'tool').glob('*.json'))
 files += list((root/'tool/benchmarks').glob('*.py'))
 for folder in ['mobile_stability','web_stability']:
  files += [f for f in (root/'tool'/folder).glob('*') if f.suffix in ('.py','.mjs','.cjs','.json')]
 files += [p for p in (root/'tool/conformance').rglob('*') if p.suffix in ('.dart','.py','.swift')]
 files += list((root/'docs/reviews/protocol-conformance').rglob('*.json'))
 files += [root/'tool/check_command_coverage.dart',root/'docs/remediation/0.3.0/public-command-index.json']
 return {str(f.relative_to(root)):hashlib.sha256(f.read_bytes()).hexdigest() for f in sorted(files) if f.is_file()}
run('dependencies',['flutter','pub','get','--enforce-lockfile']+(['--offline'] if args.offline else []))
run('coverage-inventory',['python3','tool/generate_coverage_loaders.py'])
run('readme-examples',['python3','tool/generate_readme_compile_test.py'])
initial=snapshot();(output/'source-sha256.json').write_text(json.dumps(initial,indent=2)+'\n')
run('protocol-evidence-contract',['python3','-B','-m','unittest','tool.test_protocol_conformance','tool.test_second'])
run('public-command-coverage',['dart','tool/check_command_coverage.dart',str(output/'catalog.json')])
run('protocol-vectors',['python3','-B','tool/protocol_conformance.py','--catalog',str(output/'catalog.json'),'--output',str(output/'protocol')])
run('protocol-second',['python3','-B','tool/check_second.py','all','--editor','--catalog',str(output/'catalog.json'),'--output',str(output/'second')])
if not args.skip_static:
 run('format',['dart','format','--output=none','--set-exit-if-changed','koi_printer_command','koi_printer_connection','koi_printer','koi_printer_editor','tool/check_command_coverage.dart','tool/conformance/observe.dart'])
 source_paths=[f'{package}/{folder}' for package in packages for folder in ['lib','test']]
 source_paths += ['koi_printer_editor/tool/verify_native_program_test.dart','koi_printer/tool/stability.dart','koi_printer/tool/stability']
 run('analyze',['flutter','analyze','--no-pub',*source_paths,'tool/check_command_coverage.dart','tool/conformance/observe.dart'])
 run('analyze-sdk-example',['flutter','analyze','--no-pub'],root/'koi_printer/example')
 run('analyze-other-examples',['flutter','analyze','--no-pub','koi_printer_editor/example/lib','koi_printer_connection/example/lib'])
 run('coverage-gate-contract',['python3','-m','unittest','tool.test_coverage_gate'])
 run('stability-verifier-contract',['python3','-m','unittest','tool.test_verify_stability'])
for iteration in range(1,args.repeat+1):
 for package in packages:
  directory=root/package;coverage=directory/'coverage'
  start(directory)
  label=f'run{iteration}-{package}'
  if package=='koi_printer_command':
   run_tests(label,['dart','test','--coverage=coverage/raw','--branch-coverage','--concurrency=1','--reporter=expanded'],directory)
   run(label+'-lcov',['dart','run','coverage:format_coverage','--lcov','--in=coverage/raw','--out=coverage/lcov.info','--packages=../.dart_tool/package_config.json','--report-on=lib'],directory)
  else:run_tests(label,['flutter','test','--no-pub','--coverage','--concurrency=1','--reporter=expanded'],directory)
  gate=['python3',str(root/'tool/check_coverage.py'),str(directory)]
  if package=='koi_printer_command':gate.append('--require-branches')
  run(label+'-gate',gate)
  shutil.copyfile(coverage/'lcov.info',output/(label+'.lcov'))
  shutil.copyfile(coverage/'summary.txt',output/(label+'-coverage.json'))
 run_tests(f'run{iteration}-sdk-example',['flutter','test','--no-pub','--concurrency=1','--reporter=expanded'],root/'koi_printer/example')
 if snapshot()!=initial:raise SystemExit('Source changed during validation; evidence is stale')
run('editor-web',['flutter','build','web','--no-pub','--no-web-resources-cdn','--target','example/lib/main.dart'],root/'koi_printer_editor')
if snapshot()!=initial:raise SystemExit('Source changed during validation; evidence is stale')
print('All checks completed with unchanged source hashes.',flush=True)

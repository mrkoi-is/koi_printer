import json,subprocess,tempfile,unittest,os
import sys
sys.path.insert(0,str(__import__("pathlib").Path(__file__).parent))
from coverage_start import start
from pathlib import Path
GATE=Path(__file__).with_name('check_coverage.py').resolve()
class CoverageGateTests(unittest.TestCase):
 def setUp(self):
  self.temp=tempfile.TemporaryDirectory();self.addCleanup(self.temp.cleanup);self.root=Path(self.temp.name)/'sample';(self.root/'lib').mkdir(parents=True);(self.root/'coverage').mkdir();(self.root/'lib/a.dart').write_text('class A {int value()=>1;}');start(self.root)
 def report(self,body):
  (self.root/'coverage/lcov.info').write_text('SF:lib/a.dart\n'+body+'\nend_of_record\n')
 def check(self,*args):return subprocess.run(['python3',str(GATE),str(self.root),*args],capture_output=True,text=True).returncode
 def test_old_lcov_fails(self):self.report('DA:1,1');os.utime(self.root/'coverage/lcov.info',(1,1));self.assertNotEqual(self.check(),0)
 def test_stale_report_fails(self):self.report('DA:1,1');(self.root/'lib/a.dart').write_text('class A {int value()=>2;}');self.assertNotEqual(self.check(),0)
 def test_unapproved_ignore_fails(self):
  (self.root/'lib/a.dart').write_text('// coverage:ignore-file\nclass A {int value()=>1;}');start(self.root);self.report('DA:1,1');self.assertNotEqual(self.check(),0)
 def test_missing_report_fails(self):self.assertNotEqual(self.check(),0)
 def test_zero_denominator_fails(self):self.report('LF:0\nLH:0');self.assertNotEqual(self.check(),0)
 def test_unloaded_business_library_fails(self):self.report('DA:1,1');(self.root/'lib/b.dart').write_text('class B {int value()=>2;}');self.assertNotEqual(self.check(),0)
 def test_percentage_uses_real_line_records(self):self.report('DA:1,1\nDA:2,0\nLF:100\nLH:100');self.assertNotEqual(self.check(),0)
 def test_complete_report_passes(self):self.report('DA:1,1');self.assertEqual(self.check(),0);self.assertEqual(json.loads((self.root/'coverage/summary.txt').read_text())['percent'],100)
 def test_required_branch_report_rejects_line_only_data(self):
  self.report('DA:1,1')
  self.assertNotEqual(self.check('--require-branches'),0)
 def test_branch_report_counts_zero_and_unexecuted_branches(self):
  self.report('DA:1,1\nBRDA:1,0,0,3\nBRDA:1,0,1,0\nBRDA:2,0,0,-')
  self.assertEqual(self.check('--require-branches'),0)
  branch=json.loads((self.root/'coverage/summary.txt').read_text())['branchCoverage']
  self.assertEqual((branch['hit'],branch['total']),(1,3))
  self.assertEqual(branch['files']['lib/a.dart']['uncoveredLines'],[1,2])
if __name__=='__main__':unittest.main()

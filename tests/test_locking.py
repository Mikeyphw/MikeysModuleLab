"""Exercise packaged lock paths with an Android-like close-on-exec boundary."""
import fcntl
import os
import pathlib
import re
import select
import shutil
import subprocess
import sys
import tempfile
import unittest

M = pathlib.Path(os.environ['LAB_TEST_MODULE'])
SHELL = ['busybox', 'sh']

class LockTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = pathlib.Path(self.temp.name)
        self.bin = self.root / 'bin'; self.bin.mkdir()
        self.module = self.root / 'module'; shutil.copytree(M, self.module)
        # Every external lock operation loses descriptors >2, as on mksh.
        # The actual kernel flock syscall, contention and release are tested.
        self.stub('flock', f'#!{sys.executable}\nimport fcntl,os,sys\nos.closerange(3,256)\ntry:\n fcntl.flock(int(sys.argv[-1]), fcntl.LOCK_EX | (fcntl.LOCK_NB if "-n" in sys.argv else 0))\nexcept OSError as e:\n print(e,file=sys.stderr);sys.exit(1)\n')
        sh=shutil.which('sh');self.assertIsNotNone(sh)
        self.stub('id', f'#!{sh}\nprintf "0\\n"\n')
        self.stub('getprop', f'#!{sh}\ncase "$1" in sys.boot_completed) echo 1;; debug.hwui.renderer) echo skiavk;; esac\n')
        self.stub('timeout', f'#!{sh}\nprintf "PID S NAME\\n1 S init\\n"\n')
        self.env = {**os.environ, 'PATH':str(self.bin)+':'+os.environ['PATH'], 'MODDIR':str(self.module)}
        # Substitute only the host paths/commands needed for this fixture.
        for rel in ['control.sh','daemon.sh','modules/tmp_bridge/bridge.sh']:
            p=self.module/rel; s=p.read_text(); self.assertEqual(s.count('PATH=/system/bin:/system/xbin'),1)
            p.write_text(s.replace('PATH=/system/bin:/system/xbin', 'PATH="$PATH"').replace('/system/bin/flock', str(self.root/'no-system-flock')).replace('/data/adb/magisk/busybox', str(self.root/'no-magisk-busybox')))
    def stub(self,name,text):
        p=self.bin/name;p.write_text(text);p.chmod(0o755)
    def shell(self,code):
        return subprocess.run([*SHELL,'-c',code],env=self.env,text=True,capture_output=True,timeout=5)
    def controller(self,*args):
        return subprocess.run([*SHELL,str(self.module/'control.sh'),*args],env=self.env,text=True,capture_output=True,timeout=5)
    def assert_ok(self,result):
        self.assertEqual(result.returncode,0,result.stderr+result.stdout)
    def test_debug_controller_and_real_status(self):
        debug=self.module/'modules/youtube_graphics/debug'
        self.assertFalse(debug.exists())
        self.assert_ok(self.controller('debug','on'));self.assertTrue(debug.exists())
        status=self.controller('ui-status');self.assert_ok(status);self.assertIn('debug=1\n',status.stdout);version=next(line for line in (self.module/'module.prop').read_text().splitlines() if line.startswith('version='));self.assertIn(version+'\n',status.stdout)
        self.assert_ok(self.controller('debug','off'));self.assertFalse(debug.exists())
        self.assert_ok(self.controller('youtube','off'));self.assertEqual((self.module/'settings.conf').read_text(),'01\n')
        self.assert_ok(self.controller('bridge','off'));self.assertEqual((self.module/'settings.conf').read_text(),'00\n')
        self.assert_ok(self.controller('all','on'));self.assertEqual((self.module/'settings.conf').read_text(),'11\n')
        self.assertIn('updateJson=https://', (self.module/'module.prop').read_text())
    def test_controller_respects_existing_lock(self):
        lock=self.module/'.control.lock'; debug=self.module/'modules/youtube_graphics/debug'
        with lock.open('w+') as f:
            fcntl.flock(f,fcntl.LOCK_EX)
            p=subprocess.Popen([*SHELL,str(self.module/'control.sh'),'debug','on'],env=self.env,stdout=subprocess.PIPE,stderr=subprocess.PIPE,text=True)
            try:
                with self.assertRaises(subprocess.TimeoutExpired):p.communicate(timeout=0.3)
                self.assertFalse(debug.exists())
                fcntl.flock(f,fcntl.LOCK_UN)
                out,err=p.communicate(timeout=5);self.assertEqual(p.returncode,0,out+err)
                self.assertTrue(debug.exists())
            finally:
                if p.poll() is None:p.kill();p.communicate()
    def test_old_descriptor_reproduces_bad_fd(self):
        r=self.shell('exec 8<> "$MODDIR/.old.lock"; flock -x 8')
        self.assertNotEqual(r.returncode,0);self.assertIn('Bad file descriptor',r.stderr)
    def test_packaged_daemon_and_bridge_lock_lifetime(self):
        daemon=(self.module/'daemon.sh').read_text()
        daemon_lock=daemon[daemon.index('exec 7<>'):daemon.index('bridge_tick=0')]
        bridge=(self.module/'modules/tmp_bridge/bridge.sh').read_text()
        bridge_lock=re.search(r'acquire_lock\(\) \{\n.*?\n\}',bridge,re.S).group()+'\nacquire_lock || exit 1\n'
        for script,lock in [(daemon_lock,'.daemon.lock'),(bridge_lock,'.bridge.flock')]:
            with self.subTest(lock=lock):
                # Hold the lock after the helper returns, and challenge it from
                # a fresh open description. No real mounts or system writes.
                # Daemon's nonblocking refusal returns 0, but never reaches HELD.
                code=script+'\nprintf "HELD\\n"\nread -r line\n'
                p=subprocess.Popen([*SHELL,'-c',code],env=self.env,stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=subprocess.PIPE,text=True)
                try:
                    ready,_,_=select.select([p.stdout],[],[],5);self.assertTrue(ready,'Lock acquisition did not reach readiness')
                    self.assertEqual(p.stdout.readline(),'HELD\n')
                    with (self.module/lock).open('r+') as f:
                        with self.assertRaises(BlockingIOError):fcntl.flock(f,fcntl.LOCK_EX|fcntl.LOCK_NB)
                    contender=self.shell(script+'\nprintf "HELD\\n"\n');self.assertNotIn('HELD',contender.stdout)
                    p.communicate('done\n',timeout=5);self.assertEqual(p.returncode,0)
                    with (self.module/lock).open('r+') as f:fcntl.flock(f,fcntl.LOCK_EX|fcntl.LOCK_NB)
                finally:
                    if p.poll() is None:p.kill();p.communicate()
    def test_bridge_mount_id_read_with_closed_high_fds(self):
        source=(self.module/'modules/tmp_bridge/bridge.sh').read_text()
        line=next(l.strip() for l in source.splitlines() if l.strip().startswith('mid=$(awk'))
        # Execute real awk while clearing inherited high descriptors.
        awk=shutil.which('awk');self.assertIsNotNone(awk)
        sh=shutil.which('sh');self.assertIsNotNone(sh)
        self.stub('awk',f'#!{sh}\nexec 6>&- 7>&- 8>&- 9>&-\nexec {awk} \"$@\"\n')
        r=self.shell('DST="$MODDIR"; exec 9< "$DST"; '+line+'; printf "%s" "$mid"')
        self.assert_ok(r)
        fd=os.open(self.module,os.O_RDONLY)
        try: expected=re.search(r'^mnt_id:\s*(\d+)',pathlib.Path(f'/proc/self/fdinfo/{fd}').read_text(),re.M).group(1)
        finally:os.close(fd)
        self.assertEqual(r.stdout,expected)

if __name__=='__main__':unittest.main()

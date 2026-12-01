import os, pathlib, subprocess, unittest, tempfile, json
M=pathlib.Path(os.environ['LAB_TEST_MODULE'])
PKG='com.google.android.youtube'
class ModuleTests(unittest.TestCase):
    def shell(self,code,**env):
        p=subprocess.run(['busybox','sh','-c',code],env={**os.environ,'MODDIR':str(M),**env},capture_output=True,text=True)
        self.assertEqual(p.returncode,0,p.stderr+p.stdout);return p.stdout.strip()
    def probe(self,listing,rc=0):
        return self.shell('''timeout(){ printf '%s\\n' "$LISTING"; return "$SCAN_RC"; }; . "$MODDIR/modules/youtube_graphics/process.sh"; yt_probe; rc=$?; printf '%s|%s|%s|%s|%s' "$rc" "$yt_running" "$yt_count" "$yt_pids" "$yt_main_pids"''',LISTING=listing,SCAN_RC=str(rc))
    def test_probe_cases(self):
        header='PID S NAME\n'; base='1 S init\n'
        cases=[(base,0,'1|no|0||'),(base+f'12 S {PKG}',0,'0|yes|1|12|12'),(base+f'12 S {PKG}:service',0,'0|yes|1|12|'),(base+f'12 S {PKG}\n13 R {PKG}:service',0,'0|yes|2|12,13|12'),(base+f'12 Z {PKG}\n13 X {PKG}:service',0,'1|no|0||'),(base+f'12 S {PKG}.fake',0,'1|no|0||'),(base+'bad row',0,'2|unknown|0||'),('',0,'2|unknown|0||'),(base,124,'2|unknown|0||'),(base+f'12 S {PKG}\n12 S {PKG}',0,'0|yes|1|12|12')]
        for listing,rc,expected in cases:
            with self.subTest(listing=listing,rc=rc):self.assertEqual(self.probe(header+listing,rc),expected)
    def test_renderer_absence_and_failure(self):
        code=''' . "$MODDIR/modules/youtube_graphics/switcher.sh"; report(){ :; }; getprop(){ printf skiagl; }; set_renderer(){ printf '%s\\n' "$1"; }; probe(){ return "$rc"; }; owned=1; rc=1; step; [ "$owned:$missing" = 1:1 ] || exit 1; rc=2; step; [ "$owned:$missing" = 1:0 ] || exit 2; rc=1; step; [ "$owned" = 1 ] || exit 3; step; [ "$owned" = 0 ] || exit 4'''
        self.assertEqual(self.shell(code),'skiavk')
    def test_external_renderer_not_overridden(self):
        self.assertEqual(self.shell('''. "$MODDIR/modules/youtube_graphics/switcher.sh"; owned=1; getprop(){ printf other; }; report(){ :; }; set_renderer(){ exit 99; }; restore; printf '%s' "$owned"'''),'0')
    def test_renderer_restart_and_rollback(self):
        with tempfile.TemporaryDirectory() as t:
            state=pathlib.Path(t)/'renderer';state.write_text('skiavk')
            code=''' . "$MODDIR/lab.sh"; . "$MODDIR/modules/youtube_graphics/switcher.sh"; report(){ :; }; foreground_user(){ echo 0; }; getprop(){ cat "$RENDERER"; }; setprop(){ printf '%s' "$2" > "$RENDERER"; }; timeout(){ shift; if [ "$2" = force-stop ]; then echo stop >> "$RENDERER.calls"; return 0; fi; echo start >> "$RENDERER.calls"; echo "Status: $RESULT"; }; switch_to_gl 0; rc=$?; printf '%s|%s|%s' "$rc" "$owned" "$(cat "$RENDERER")"'''
            for result,expected in [('ok','0|1|skiagl'),('timeout','1|0|skiavk')]:
                state.write_text('skiavk');calls=pathlib.Path(str(state)+'.calls');calls.write_text('')
                self.assertEqual(self.shell(code,RENDERER=str(state),RESULT=result),expected);self.assertEqual(calls.read_text(),'stop\nstart\n')
    def test_settings_and_description(self):
        with tempfile.TemporaryDirectory() as t:
            root=pathlib.Path(t);(root/'module.prop').write_bytes((M/'module.prop').read_bytes())
            for s,desc in [('00','OFF | Termux /tmp Bridge: OFF'),('01','OFF | Termux /tmp Bridge: ON'),('10','ON | Termux /tmp Bridge: OFF'),('11','ON | Termux /tmp Bridge: ON')]:
                output=self.shell('''. "$SOURCE/lab.sh"; write_settings "$SETTING" && update_description && grep '^description=' "$MODDIR/module.prop"''',SOURCE=str(M),MODDIR=t,SETTING=s);self.assertIn(desc,output)
            self.assertEqual(self.shell('''. "$SOURCE/lab.sh"; printf garbage > "$MODDIR/settings.conf"; read_settings; rc=$?; printf '%s:%s' "$rc" "$settings"''',SOURCE=str(M),MODDIR=t),'1:00')
    def test_bridge_defaults_and_manifest(self):
        text=(M/'modules/tmp_bridge/config.conf').read_text();self.assertIn('ALLOW_NONEMPTY=0',text)
        self.assertEqual((M/'settings.conf').read_text().strip(),'11');self.assertTrue((M/'skip_mount').exists())
    def test_webui(self):
        subprocess.run(['node',str(pathlib.Path(__file__).with_name('webui.cjs')),str(M/'webroot/app.js')],check=True)
if __name__=='__main__':unittest.main()

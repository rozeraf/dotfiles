#!/usr/bin/env python3
"""Drive an isolated Zen instance over Marionette to test chrome CSS (userChrome).

Subcommands:
  js        run chrome-context JS (from stdin) in an already running test instance
  ctrltab   start a throwaway profile with zen/chrome/custom.css, open N tabs,
            open the Ctrl+Tab panel, print its geometry and save a screenshot

Your main Zen is never touched: the test instance uses its own profile in
<repo>/.scratch/zen-test-profile and a separate Marionette port.
"""
import argparse
import json
import os
import shutil
import signal
import socket
import subprocess
import sys
import time
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
SCRATCH = REPO / ".scratch"
PROFILE = SCRATCH / "zen-test-profile"
CUSTOM_CSS = REPO / "zen" / "chrome" / "custom.css"
NOCTALIA_CSS = Path.home() / ".cache/noctalia/zen-browser/zen-userChrome.css"
PORT = 2829

PREFS = {
    "toolkit.legacyUserProfileCustomizations.stylesheets": True,
    "marionette.port": PORT,
    "browser.ctrlTab.sortByRecentlyUsed": True,
    "browser.ctrlTab.maxPreviews": 12,
    "browser.shell.checkDefaultBrowser": False,
    "zen.welcome-screen.seen": True,
    "browser.aboutwelcome.enabled": False,
    "browser.sessionstore.resume_from_crash": False,
    "datareporting.policy.dataSubmissionEnabled": False,
}

COLORS = ["#c0392b", "#2980b9", "#27ae60", "#8e44ad", "#d35400", "#16a085",
          "#2c3e50", "#f39c12", "#7f8c8d", "#e84393", "#6c5ce7", "#00b894"]

MEASURE_JS = """
const p = document.getElementById("ctrlTab-panel");
const pv = document.getElementById("ctrlTab-previews");
const R = e => { const b = e.getBoundingClientRect(); return [Math.round(b.x), Math.round(b.y), Math.round(b.width), Math.round(b.height)]; };
return { state: p.state, panelScreen: [p.screenX, p.screenY], panel: R(p), plate: R(pv),
  cards: [...pv.children].filter(c => !c.hidden).map(R) };
"""


class Marionette:
    def __init__(self, port):
        self.sock = socket.create_connection(("127.0.0.1", port), timeout=30)
        self.buf = b""
        self.mid = 0
        self._recv()  # server hello
        self.cmd("WebDriver:NewSession", {"capabilities": {}})
        err = self.cmd("Marionette:SetContext", {"value": "chrome"})[2]
        if err:
            sys.exit(f"chrome context refused: {err.get('message')}\n"
                     "start Zen with MOZ_REMOTE_ALLOW_SYSTEM_ACCESS=1")

    def _recv(self):
        while b":" not in self.buf:
            self.buf += self.sock.recv(65536)
        n, rest = self.buf.split(b":", 1)
        n = int(n)
        while len(rest) < n:
            rest += self.sock.recv(65536)
        self.buf = rest[n:]
        return json.loads(rest[:n])

    def cmd(self, name, params):
        self.mid += 1
        data = json.dumps([0, self.mid, name, params]).encode()
        self.sock.sendall(str(len(data)).encode() + b":" + data)
        while True:
            r = self._recv()
            if isinstance(r, list) and r[1] == self.mid:
                return r

    def js(self, script):
        _, _, err, res = self.cmd("WebDriver:ExecuteScript", {"script": script, "args": []})
        if err:
            raise RuntimeError(err.get("message"))
        return res.get("value")

    def close(self):
        self.cmd("WebDriver:DeleteSession", {})
        self.sock.close()


def port_open(port):
    try:
        socket.create_connection(("127.0.0.1", port), timeout=1).close()
        return True
    except OSError:
        return False


def wait_port(port, timeout=20):
    end = time.time() + timeout
    while time.time() < end:
        if port_open(port):
            return
        time.sleep(0.3)
    sys.exit(f"Marionette did not come up on port {port}")


def make_profile():
    shutil.rmtree(PROFILE, ignore_errors=True)
    (PROFILE / "chrome").mkdir(parents=True)
    (PROFILE / "user.js").write_text(
        "".join(f"user_pref({json.dumps(k)}, {json.dumps(v)});\n" for k, v in PREFS.items()))
    imports = [p for p in (NOCTALIA_CSS, CUSTOM_CSS) if p.exists()]
    (PROFILE / "chrome" / "userChrome.css").write_text(
        "".join(f'@import "{p}";\n' for p in imports))


def cmd_js(args):
    m = Marionette(args.port)
    try:
        print(json.dumps(m.js(sys.stdin.read()), ensure_ascii=False, indent=1))
    finally:
        m.close()


def cmd_ctrltab(args):
    SCRATCH.mkdir(exist_ok=True)
    make_profile()
    env = dict(os.environ, MOZ_REMOTE_ALLOW_SYSTEM_ACCESS="1")
    zen = subprocess.Popen(
        [args.binary, "--new-instance", "--no-remote", "--profile", str(PROFILE),
         "--marionette", "about:blank"],
        env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
    try:
        wait_port(PORT)
        time.sleep(1.5)
        m = Marionette(PORT)
        urls = args.url or [
            "data:text/html," + f"<meta charset=utf-8><title>Test tab {i + 1} — длинный заголовок вкладки</title>"
            f"<body style='background:{c};color:white;font:60px sans-serif'>Tab {i + 1}</body>"
            .replace("#", "%23")
            for i, c in enumerate((COLORS * 4)[:args.tabs])
        ]
        m.js(f"""
            const p = Services.scriptSecurityManager.getSystemPrincipal();
            for (const u of {json.dumps(urls)}) gBrowser.selectedTab = gBrowser.addTab(u, {{triggeringPrincipal: p}});
        """)
        time.sleep(2)
        # visit every tab so it lands in the MRU list and gets a thumbnail
        for i in reversed(range(len(urls) + 1)):
            m.js(f"gBrowser.selectedTab = gBrowser.tabs[{i}];")
            time.sleep(0.25)
        m.js("ctrlTab.open();")
        time.sleep(0.8)
        # without real key events nothing is focused; emulate one Tab press
        m.js("ctrlTab.advanceFocus(true);")
        time.sleep(0.4)
        print(json.dumps(m.js(MEASURE_JS), indent=1))
        shot = Path(args.out).resolve()
        subprocess.run(["niri", "msg", "action", "screenshot-screen", "-p", "false",
                        "--path", str(shot)], check=False)
        time.sleep(0.8)
        print(f"screenshot: {shot}")
        m.close()
        if args.keep:
            # stay in the foreground: some launchers kill the process group once we exit
            print(f"running (pid {zen.pid}); JS: zen/scripts/zen-test.py js < file.js; Ctrl+C to stop",
                  flush=True)
            # zen-browser is a wrapper that may exit early, so watch the Marionette port instead
            while port_open(PORT):
                time.sleep(1)
    except KeyboardInterrupt:
        pass
    finally:
        try:
            os.killpg(zen.pid, signal.SIGTERM)
        except ProcessLookupError:
            pass


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    j = sub.add_parser("js", help="run chrome-context JS from stdin (use 'return' for a result)")
    j.add_argument("--port", type=int, default=PORT)
    j.set_defaults(func=cmd_js)
    c = sub.add_parser("ctrltab", help="screenshot and measure the Ctrl+Tab panel")
    c.add_argument("--tabs", type=int, default=10, help="test tabs to open (default 10)")
    c.add_argument("--out", default=str(SCRATCH / "ctrltab.png"), help="screenshot path")
    c.add_argument("--keep", action="store_true", help="keep the test instance running until Ctrl+C")
    c.add_argument("--binary", default="zen-browser", help="Zen executable (e.g. a copy with autoconfig)")
    c.add_argument("--url", action="append", help="open this URL instead of colored test pages (repeatable)")
    c.set_defaults(func=cmd_ctrltab)
    args = ap.parse_args()
    args.func(args)


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""Run in a logged-in Apple silicon macOS session. Only a temporary test app is updated."""
import http.server
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import tempfile
import threading
import time
import uuid


ROOT = Path(__file__).resolve().parents[1]
ZIP = "AgentHQ-Mac-arm64.zip"
ARCHIVE = f"/releases/download/v1.6/{ZIP}"
FEED = "/releases/latest/download/appcast.xml"


class FixtureServer(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        path = self.path.partition("?")[0]
        self.server.requests.append(path)
        if path not in self.server.assets:
            return self.send_error(404)
        payload = self.server.assets[path]
        if self.server.fail_once and path == ARCHIVE:
            self.server.fail_once = False
            return self.send_error(404)
        self.send_response(200)
        self.send_header("Content-Type", "application/xml" if path.endswith(".xml") else "application/zip")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)


def run(*args):
    return subprocess.check_output(args, text=True).strip()


def exercise_installer(work, server, kit, identifier, *, retry_case):
    app = work / "InstallerHarness.app"
    contents = app / "Contents"
    executable = contents / "MacOS/InstallerHarness"
    executable.parent.mkdir(parents=True)
    run("ditto", "--noextattr", "--norsrc", kit / "Sparkle.framework",
        contents / "Frameworks/Sparkle.framework")
    run("xcrun", "swiftc", "-swift-version", "5", "-parse-as-library", "-D", "INSTALLER_TEST",
        "-module-cache-path", os.getenv("SWIFT_MODULECACHE_PATH", str(work / "modules")),
        "-F", contents / "Frameworks", "-framework", "Sparkle",
        "-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks",
        ROOT / "Source/ReleaseChecker.swift", ROOT / "Source/UpdateMonitor.swift",
        ROOT / "Source/UpdateInstaller.swift", ROOT / "Tests/InstallerHarness.swift", "-o", executable)
    public_key = run(executable, "--test-key")
    sign = (kit / "bin/sign_update", "--ed-key-file", work / "test.key")
    base = f"http://127.0.0.1:{server.server_port}"
    info = contents / "Info.plist"
    settings = plistlib.loads((ROOT / "Info.plist").read_bytes())

    def build(version, number):
        settings.update(
            CFBundleIdentifier=identifier, CFBundleExecutable="InstallerHarness",
            CFBundleName="InstallerHarness", CFBundleDisplayName="InstallerHarness",
            CFBundleShortVersionString=version, CFBundleVersion=number,
            TestReleasesURL=base + "/releases", SUFeedURL=base + FEED, SUPublicEDKey=public_key,
            NSAppTransportSecurity={"NSAllowsLocalNetworking": True})
        info.write_bytes(plistlib.dumps(settings))
        run("codesign", "--force", "--sign", "-", "--timestamp=none", app)

    build("1.6", "7")
    run("ditto", "--noextattr", "--norsrc", "-c", "-k", "--keepParent", app, ZIP)
    archive = Path(ZIP).read_bytes()
    signature = run(*sign, "-p", ZIP)
    feed = Path("appcast.xml")
    xml = f"""<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel><title>Fixture</title><sparkle:bundleIdentifier>{identifier}</sparkle:bundleIdentifier>
    <item><title>Fixture 1.6</title>
      <sparkle:version>7</sparkle:version><sparkle:shortVersionString>1.6</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>13.0</sparkle:minimumSystemVersion>
      <sparkle:hardwareRequirements>arm64</sparkle:hardwareRequirements>
      <enclosure url="{base}{ARCHIVE}" length="{len(archive)}" sparkle:edSignature="{signature}"
                 type="application/octet-stream"/>
    </item>
  </channel>
</rss>"""

    def sign_feed(body):
        feed.write_text(body)
        run(*sign, feed)
        return feed.read_bytes()

    signed = sign_feed(xml)
    build("1.5", "6")

    def attempt(label, xml, payload, expected, download, retry=False):
        server.requests = []
        server.fail_once = retry
        server.assets = {FEED: xml, ARCHIVE: payload}
        result = work / "result"
        subprocess.run([executable] + (["--retry"] if retry else []), check=True, timeout=70)
        for _ in range(300):  # Sparkle launches the new process after its predecessor exits.
            if result.exists():
                break
            time.sleep(0.1)
        message = result.read_text() if result.exists() else "no relaunch"
        print(f"{label}: {message}", flush=True)
        assert message.startswith(expected), message
        assert FEED in server.requests and (ARCHIVE in server.requests) == download, server.requests
        assert server.requests.count(FEED) == (2 if retry else 1), server.requests
        version = plistlib.loads(info.read_bytes())["CFBundleShortVersionString"]
        assert version == ("1.6" if expected == "relaunched" else "1.5"), version
        run("codesign", "--verify", "--deep", "--strict", app)
        result.unlink()

    if retry_case:
        attempt("Signed update after one failed download and retry", signed, archive, "relaunched", True, retry=True)
        assert server.requests.count(ARCHIVE) == 2, server.requests
        return

    # Even a properly signed feed must match the release the user approved.
    different = sign_feed(xml.replace(">1.6<", ">1.7<"))
    attempt("Different version", different, archive, "rejected:", False)
    wrong_bundle = sign_feed(xml.replace(identifier, "local.agenthq.other"))
    attempt("Different bundle", wrong_bundle, archive, "rejected:", False)
    # Keep both altered downloads parseable and the same length as the original.
    attempt("Modified feed", signed.replace(b"Fixture", b"Fikture"), archive, "rejected:", False)
    changed = bytearray(archive)
    changed[10] ^= 1  # ZIP local-header timestamp
    attempt("Modified ZIP", signed, changed, "rejected:", True)


def run_case(kit, *, retry_case):
    identifier = "local.agenthq.installertest." + uuid.uuid4().hex
    with tempfile.TemporaryDirectory(prefix="InstallerHarness.") as temp:
        work = Path(temp).resolve()
        os.chdir(work)
        with http.server.ThreadingHTTPServer(("127.0.0.1", 0), FixtureServer) as server:
            threading.Thread(target=server.serve_forever, daemon=True).start()
            try:
                exercise_installer(work, server, kit, identifier, retry_case=retry_case)
            finally:
                server.shutdown()
                os.chdir(ROOT)
                # Sparkle also writes preferences and caches for this run's unique test bundle.
                subprocess.run(["defaults", "delete", identifier], stderr=subprocess.DEVNULL)
                (Path.home() / "Library/Preferences" / f"{identifier}.plist").unlink(missing_ok=True)
                shutil.rmtree(Path.home() / "Library/Caches" / identifier, ignore_errors=True)


if __name__ == "__main__":
    kit = Path(run(ROOT / "BuildTools/fetch-sparkle.sh"))
    # A Sparkle helper may still be shutting down after the corrupted ZIP.
    # Give the next installation its own bundle ID, app directory and server.
    run_case(kit, retry_case=False)
    run_case(kit, retry_case=True)

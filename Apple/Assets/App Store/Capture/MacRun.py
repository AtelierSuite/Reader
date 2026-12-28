import argparse
import base64
import hashlib
import os
from pathlib import Path
from shlex import quote, join
import shutil
import subprocess
import sys
import tempfile
import time
import uuid


def output(args, **kwargs):
    return subprocess.check_output(args, **kwargs).decode().strip()


def vm(command, payload=None, wait=45):
    marker = "__atelier_exit="
    vm_command = f"( {command} ); printf '\\n{marker}%s' \"$?\""
    for attempt in range(5):
        try:
            proc = subprocess.run(["prlctl", "exec", "macOS", "--current-user", vm_command],
                                  input=payload, capture_output=True, timeout=wait)
            out = proc.stdout.decode(errors="replace")
            if marker in out:
                content, status = out.rsplit(marker, 1)
                if int(status.strip().splitlines()[0]) != 0:
                    raise RuntimeError(f"Guest failed running {command}: {proc.stderr.decode()} {content}")
                return content.strip()
            error = proc.stderr.decode()
        except subprocess.TimeoutExpired:
            error = f"Guest timed out running {command}"
        if attempt < 4:
            time.sleep(1)
    raise RuntimeError(error)


def upload(file, target):
    expected = output(["md5", "-q", file])
    with file.open("rb") as source:
        index = 0
        while chunk := source.read(1024 * 1024):
            piece = quote(f"{target}.{index:06}")
            digest = hashlib.md5(chunk).hexdigest()
            for attempt in range(3):
                try:
                    remote = vm(f"cat > {piece} && md5 -q {piece}", chunk)
                    if remote == digest:
                        break
                except (subprocess.CalledProcessError, subprocess.TimeoutExpired):
                    if attempt == 2:
                        raise
            else:
                raise ValueError(f"Failed to send part {index} of {file.name}")
            index += 1
    path = quote(target)
    result = vm(f"cat {path}.[0-9]* > {path} && md5 -q {path}", wait=120)
    if result != expected:
        raise ValueError("The guest archive did not match the host copy")
    vm(f"unlink {path}.000000" if index == 1 else f"for part in {path}.[0-9]*; do unlink \"$part\"; done")


def archive(root, names, guest):
    with tempfile.TemporaryDirectory(prefix="AtelierMac-") as temporary:
        payload = Path(temporary) / "payload.tgz"
        subprocess.run(["tar", "-C", root, "-czf", payload, *names],
                       env=dict(os.environ, COPYFILE_DISABLE="1"), check=True)
        upload(payload, guest)


def download(remote, output_path):
    source = quote(remote)
    expected = vm(f"md5 -q {source}")
    if len(expected) != 32:
        raise ValueError(f"Missing screenshot {remote}")
    data = base64.b64decode(vm(f"base64 -i {source}", wait=60))
    if hashlib.md5(data).hexdigest() != expected or not data.startswith(b"\x89PNG"):
        raise ValueError("Screenshot bytes were changed in transit")
    output_path.write_bytes(data)


class MacSession:
    def __init__(self, app, build):
        self.app = app
        self.build = build
        self.run = str(uuid.uuid4()).upper()
        self.tool = None
        self.package = None
        self.active = False
        self.guard = Path("/tmp/folio-parallels-vm.lock")
        self.owner = f"Atelier-{app}-{self.run}"

    def __enter__(self):
        if self.app == "Folio":
            subprocess.run([Path(__file__).resolve().parents[3] / "App/Scripts/mac-vm.sh", "acquire", self.owner],
                           check=True)
        else:
            self.guard.mkdir()
            (self.guard / "owner").write_text(self.owner + "\n")
        try:
            self.install()
        except BaseException:
            self.release()
            raise
        return self

    def release(self):
        marker = self.guard / "owner"
        if not self.guard.is_symlink() and not marker.is_symlink() and marker.read_text().strip() == self.owner:
            marker.unlink()
            self.guard.rmdir()

    def __exit__(self, *errors):
        try:
            self.close_window()
        finally:
            self.release()

    def install(self):
        if vm("whoami") != "kei":
            raise RuntimeError("The macOS VM must be signed into its test account")
        self.home = vm('printf "%s" "$HOME"')
        if self.home != "/Users/kei":
            raise ValueError("Unexpected VM home")
        self.folder = f"{self.home}/Downloads/{self.run}"
        self.tool = self.folder + "/MacWindow"
        self.package = f"/Applications/{self.app} Screenshots {self.run}.app"
        vm("mkdir -p " + quote(self.folder) + " && test ! -e " + quote(self.package))
        product = self.app + ".app"
        item = self.build / product
        marker = output(["plutil", "-extract", "AtelierScreenshotBuild", "raw", item / "Contents/Info.plist"])
        identifier = output(["plutil", "-extract", "CFBundleIdentifier", "raw", item / "Contents/Info.plist"])
        if marker != "true" or identifier != "com.tsubuzaki.AtelierScreenshots." + self.app:
            raise ValueError("Build the isolated screenshot target before installing")
        print(f"Installing {self.package}", flush=True)
        archive(self.build, [product, "MacWindow"], self.folder + "/app.tgz")
        package = quote(self.package)
        vm(f"cd {quote(self.folder)} && tar xzf app.tgz && unlink app.tgz && test ! -e {package} && "
           f"mv -n {quote(product)} {package} && xattr -cr {package} && xattr -cr MacWindow && "
           f"codesign --verify --deep --strict {package}", wait=120)

    def stage(self, source, lang):
        folder = self.folder + "/" + lang
        vm("mkdir -p " + quote(folder))
        if any(source.iterdir()):
            archive(source, ["."], folder + "/samples.tgz")
            vm(f"cd {quote(folder)} && tar xzf samples.tgz && unlink samples.tgz", wait=120)
        return folder

    def close_window(self):
        if self.active:
            vm(join([self.tool, self.package, "quit"]))
            self.active = False

    def capture(self, shot, lang, arguments, document, mode, result):
        ticket = str(uuid.uuid4()).upper()
        remote = f"{self.folder}/{ticket}"
        command = ["open", "-n", "--stdout", remote + ".out", "--stderr", remote + ".log", "-a", self.package]
        if document:
            if not document.startswith(self.folder + "/") or ".." in Path(document).parts:
                raise ValueError("Documents must be generated in this session")
            command.append(document)
        command += ["--args"]
        command += ["-AppleLanguages", f"({lang})", "-AppleLocale", {"en": "en_US", "ja": "ja_JP"}[lang],
                    "-ApplePersistenceIgnoreState", "YES", "-NSQuitAlwaysKeepsWindows", "NO",
                    "-AtelierCaptureRoot", self.run, "-AtelierCaptureID", ticket,
                    "-HidesAllTips", "YES", "-ScreenshotMode", "YES", *arguments]
        print(f"Capturing {lang}/{shot}", flush=True)
        self.active = True
        vm(f"if [[ ! -e {remote}.out ]]; then {join(command)}; fi")
        deadline = time.monotonic() + 30
        while time.monotonic() < deadline:
            if vm(f"test ! -f {remote}.out || awk '/^ATELIER listening {ticket}/ {{print}}' {remote}.out"):
                break
            time.sleep(1)
        else:
            raise RuntimeError("Missing window listener in isolated app")
        script = """
            ObjC.import("AppKit")
            function run(args) {
                const apps = $.NSRunningApplication.runningApplicationsWithBundleIdentifier(args[0])
                for (let index = 0; index < apps.count; index++) {
                    const item = apps.objectAtIndex(index)
                    if (ObjC.unwrap(item.bundleURL.path) === args[1] && item.finishedLaunching) {
                        Application("System Events").applicationProcesses.whose({unixId: item.processIdentifier})[0].frontmost = true
                        return "front"
                    }
                }
                return "wait"
            }
        """
        identifier = "com.tsubuzaki.AtelierScreenshots." + self.app
        deadline = time.monotonic() + 30
        while time.monotonic() < deadline:
            if vm(join(["osascript", "-l", "JavaScript", "-e", script, identifier, self.package])) == "front":
                break
            time.sleep(1)
        else:
            raise TimeoutError("The application did not launch")
        if "-AtelierWaitForStage" in arguments:
            print("Waiting for native controls", flush=True)
            deadline = time.monotonic() + 45
            while time.monotonic() < deadline:
                if vm(f"awk '/^ATELIER staged/ {{print}}' {remote}.out"):
                    break
                time.sleep(1)
            else:
                raise TimeoutError("The app did not report the requested scene")
        listing = vm(join([self.tool, self.package, mode]))
        entries = [tuple(int(number) for number in row.split()) for row in listing.splitlines() if row]
        number, left, top, width, height = entries[0]
        if number <= 0 or width < 380 or height < 420:
            raise ValueError("Unexpected window geometry")
        local = result / (shot + ".png")
        captures = [number]
        if mode in ("sheet", "popover") or (mode == "auto" and len(entries) > 1):
            panel, panel_left, panel_top, _, _ = entries[1]
            if panel <= 0 or panel == number:
                raise ValueError("Unexpected sheet window")
            captures.append(panel)
        requested = captures[0] | (captures[1] << 32 if len(captures) > 1 else 0)
        vm(f"notifyutil -s com.tsubuzaki.AtelierScreenshots.{ticket} {requested}")
        deadline = time.monotonic() + 30
        while time.monotonic() < deadline:
            status = vm(f"awk '/^ATELIER (ready|failed)/ {{print}}' {remote}.out")
            if status == "ATELIER ready":
                break
            if status:
                raise RuntimeError(status)
            time.sleep(1)
        else:
            raise TimeoutError("The requested window did not respond")
        for index in range(len(captures)):
            path = f"{remote}.{index}.png"
            vm(f"awk '/^ATELIER image-{index} / {{print $3;exit}}' {remote}.out | base64 -D > {path}")
            download(path, local if index == 0 else result / (shot + "-sheet.png"))
        if len(captures) == 2:
            (result / (shot + "-sheet.txt")).write_text(f"{panel_left-left} {panel_top-top} {width}\n")
        self.close_window()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("languages", nargs="*", choices=["en", "ja"])
    parser.add_argument("--data", required=True, type=Path)
    parser.add_argument("--build", required=True, type=Path)
    args = parser.parse_args()
    base = Path(__file__).resolve().parent.parent
    root = Path(os.environ.get("SCREENSHOT_ROOT", base))
    ids = [row.split("\t")[1] for row in output([base / "compose.swift", "--list", "Mac"]).splitlines()]
    only = set(filter(None, os.getenv("ONLY", "").split(",")))
    if len(ids) != 8 or set(ids) != set(SCENES) or not only.issubset(SCENES):
        raise ValueError("Mac staging does not match compose.swift")
    with MacSession(APP, args.build) as session:
        for lang in args.languages or ["en", "ja"]:
            folder = session.stage(args.data / lang, lang)
            destination = root / "Raw/Mac" / lang
            destination.mkdir(exist_ok=True, parents=True)
            for shot in ids:
                if only and shot not in only:
                    continue
                def localized(english, japanese):
                    return english if lang == "en" else japanese
                options, document, mode = SCENES[shot](localized, folder)
                with tempfile.TemporaryDirectory(prefix="AtelierRaw-") as temporary:
                    result = Path(temporary)
                    session.capture(shot, lang, options, document, mode, result)
                    for part in result.iterdir():
                        shutil.copy2(part, destination / part.name)


APP = "Reader"
def view(feed, article=None, collapse=False, style=None):
    def stage(text, folder):
        language = Path(folder).name
        local = Path(os.environ["ATELIER_SEED_ROOT"]) / language / "ids.tsv"
        ids = dict(line.split("\t") for line in local.read_text().splitlines())
        if feed is None or feed == "bookmarks":
            token = feed or "allContent"
        elif ":" in feed:
            token = feed.split(":", 1)[0] + ":" + ids[feed]
        else:
            token = "feed:" + ids[feed]
        options = ["-ScreenshotRun", Path(folder).parent.name, "-ScreenshotLanguage", language,
                   "-Bookmarks.DefaultFoldersCreated", "YES", "-DebugShowLocation", token,
                   "-DebugWindowSize", "1220x752", "-AtelierWaitForStage", "YES"]
        if article is not None:
            options += ["-DebugSelectContent", ids["article:" + article]]
        if collapse:
            options += ["-DebugCollapseSidebar", "YES"]
        else:
            options += ["-DebugShowSidebar", "YES"]
        if style:
            key = token.replace("list:", "list.").replace("bookmarkFolder:", "bookmarks.folder.")
            options += ["-Display.Style." + key, style]
        return options, folder, "main"
    return stage


SCENES = {
    "01-more-than-rss": view(None, "engineering-railgun"),
    "02-media": view("after-hours"),
    "03-reader": view("kronos", "schale-open-house", True),
    "04-bookmarks": view("bookmarks", style="magazine"),
    "05-list": view("list:Millennium", "pixel-art"),
    "06-videos": view("list:Videos", collapse=True, style="video"),
    "07-status": view("network-status", "momotalk-delays"),
    "08-later": view("bookmarkFolder:book.closed", "ramen-review", style="feed")
}


if __name__ == "__main__":
    main()

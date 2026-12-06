#!/usr/bin/env python3
"""
SoundBridge AI - first-time setup and setup check for Windows, macOS and Linux.

This is NOT a setuptools script. It prepares a fresh clone so the API server,
the audio listener and the Flutter app can run, and on later runs it confirms
that everything is still in place (and repairs what is not).

    python setup.py              set up whatever is missing, then verify
    python setup.py --check      only report the status; change nothing
    python setup.py --force      recreate both virtual environments
    python setup.py --yes        answer "yes" to every prompt (unattended)

Optional:
    --skip-model     do not check or download the Vosk speech model
    --skip-flutter   do not check Flutter or run "flutter pub get"
    --skip-system    do not check system libraries (PortAudio, ffmpeg)
    --python PATH    use this Python 3.11-3.13 interpreter for the venvs

Steps:
  1. Find a Python 3.11-3.13 interpreter for the virtual environments.
  2. Check system libraries: PortAudio (needed to build PyAudio on macOS and
     Linux) and, optionally, ffmpeg (only for retraining from MP3 files).
  3. Create flask_api/venv and python_listener/venv and install the pinned
     requirements. A venv is updated when its packages differ from the pins.
  4. Download and extract the Vosk speech model (about 1.8 GB) if missing.
  5. Check the trained sound classifier in python_listener/models/.
  6. Self-test: import every package, initialise the SQLite database, load the
     classifier and count the microphones.
  7. Run "flutter pub get" for the app if the Flutter SDK is installed.

The script itself only uses the standard library and runs on Python 3.8+.
"""

import argparse
import json
import os
import platform
import shutil
import socket
import subprocess
import sys
import time
import urllib.request
import zipfile

ROOT = os.path.dirname(os.path.abspath(__file__))
API_DIR = os.path.join(ROOT, "flask_api")
LST_DIR = os.path.join(ROOT, "python_listener")
APP_DIR = os.path.join(ROOT, "flutter_app")
STATE_DIR = os.path.join(ROOT, ".soundbridge")
STATE_FILE = os.path.join(STATE_DIR, "setup_py.json")
LOG_FILE = os.path.join(STATE_DIR, "setup_py.log")

MODEL_NAME = "vosk-model-en-us-0.22"
MODEL_DIR = os.path.join(ROOT, MODEL_NAME)
MODEL_URL = "https://alphacephei.com/vosk/models/{}.zip".format(MODEL_NAME)
MODEL_ZIP = os.path.join(ROOT, MODEL_NAME + ".zip")
MODEL_MARKERS = {"am", "conf", "graph", "ivector"}
MODEL_DISK_NEEDED_GB = 5.0   # 1.8 GB zip + 2.9 GB extracted
MODEL_RAM_NEEDED_GB = 8.0    # peaks at about 7.5 GB while loading

PY_MIN = (3, 11)
PY_MAX = (3, 13)  # numba 0.61 supports up to 3.13; scikit-learn 1.8 needs 3.11+

IS_WIN = os.name == "nt"
IS_MAC = sys.platform == "darwin"
IS_LINUX = sys.platform.startswith("linux")
RERUN = "Run: python setup.py" if IS_WIN else "Run: python3 setup.py"

# Each venv: (label, directory, self-test code run with the venv's python in that directory)
API_TEST = (
    "import eventlet, flask, flask_socketio, flask_cors, app; app.init_db(); "
    "print('SBCHECK api', app.socketio.async_mode)"
)
LST_TEST = (
    "import pyaudio, vosk, requests, numpy, librosa, sklearn\n"
    "from sound_classifier import SoundClassifier\n"
    "c = SoundClassifier()\n"
    "trained = int(isinstance(c.model.classes_[0], str))\n"
    "p = pyaudio.PyAudio()\n"
    "n = sum(1 for i in range(p.get_device_count())"
    " if p.get_device_info_by_index(i).get('maxInputChannels', 0) > 0)\n"
    "p.terminate()\n"
    "print('SBCHECK listener', trained, n)\n"
)
VENVS = [
    ("API server", API_DIR, "import flask, flask_socketio, flask_cors, eventlet"),
    ("Audio listener", LST_DIR, "import pyaudio, vosk, requests, numpy, librosa, sklearn, joblib"),
]


# ---------------------------------------------------------------------------
# Output helpers (ASCII only, so every console can print them)
# ---------------------------------------------------------------------------
_USE_COLOR = sys.stdout.isatty() and (not IS_WIN or os.environ.get("WT_SESSION") or os.environ.get("TERM"))
if IS_WIN:
    os.system("")  # enables ANSI escape handling in the Windows console


def _c(code, text):
    return "\033[{}m{}\033[0m".format(code, text) if _USE_COLOR else text


class Report:
    def __init__(self):
        self.ok, self.warn, self.fail = [], [], []

    def good(self, msg):
        self.ok.append(msg)
        print("  " + _c("32", "[ OK ]") + " " + msg)

    def warning(self, msg, hint=None):
        self.warn.append(msg)
        print("  " + _c("33", "[WARN]") + " " + msg)
        if hint:
            for line in hint.splitlines():
                print("         " + line)

    def error(self, msg, hint=None):
        self.fail.append(msg)
        print("  " + _c("31", "[FAIL]") + " " + msg)
        if hint:
            for line in hint.splitlines():
                print("         " + line)

    @staticmethod
    def info(msg):
        print("  " + _c("36", "  .. ") + " " + msg)


R = Report()
ARGS = None


def step(n, total, title):
    print("\n" + _c("1", "[{}/{}] {}".format(n, total, title)))


def log(text):
    os.makedirs(STATE_DIR, exist_ok=True)
    with open(LOG_FILE, "a", encoding="utf-8", errors="replace") as f:
        f.write(text if text.endswith("\n") else text + "\n")


def ask(question, default_yes=False):
    if ARGS.yes:
        return True
    if ARGS.check or not sys.stdin or not sys.stdin.isatty():
        return False
    suffix = " [Y/n] " if default_yes else " [y/N] "
    try:
        answer = input("         " + question + suffix).strip().lower()
    except EOFError:
        return False
    if not answer:
        return default_yes
    return answer in ("y", "yes")


def run(cmd, cwd=None, capture=False, timeout=None):
    """Run a command, logging its output. Returns (returncode, output)."""
    log("$ " + " ".join(cmd) + ("   (in {})".format(cwd) if cwd else ""))
    try:
        proc = subprocess.run(
            cmd, cwd=cwd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
            stdin=subprocess.DEVNULL, timeout=timeout,
        )
    except (OSError, subprocess.TimeoutExpired) as exc:
        log("  -> {}".format(exc))
        return 1, str(exc)
    out = proc.stdout.decode("utf-8", errors="replace")
    log(out)
    return proc.returncode, out


def tail(text, lines=12):
    return "\n".join(text.strip().splitlines()[-lines:])


def gb(n_bytes):
    return n_bytes / (1024 ** 3)


# ---------------------------------------------------------------------------
# 1. Python interpreter
# ---------------------------------------------------------------------------
def python_version(exe):
    code, out = run([exe, "-c", "import sys; print('%d.%d.%d' % sys.version_info[:3]); print(sys.executable)"],
                    timeout=30)
    if code != 0:
        return None, None
    lines = out.strip().splitlines()
    if len(lines) < 2:
        return None, None
    try:
        ver = tuple(int(x) for x in lines[-2].split("."))
    except ValueError:
        return None, None
    return ver, lines[-1].strip()


def find_python():
    candidates = []
    if ARGS.python:
        candidates.append([ARGS.python])
    candidates.append([sys.executable])
    minors = list(range(PY_MAX[1], PY_MIN[1] - 1, -1))
    if IS_WIN and shutil.which("py"):
        candidates += [["py", "-3.{}".format(m)] for m in minors]
    for m in minors:
        exe = shutil.which("python3.{}".format(m))
        if exe:
            candidates.append([exe])
    extra_dirs = []
    if IS_WIN:
        local = os.environ.get("LOCALAPPDATA", "")
        pf = os.environ.get("ProgramFiles", r"C:\Program Files")
        for m in minors:
            extra_dirs += [os.path.join(local, "Programs", "Python", "Python3{}".format(m), "python.exe"),
                           os.path.join(pf, "Python3{}".format(m), "python.exe")]
    else:
        for m in minors:
            extra_dirs += ["/opt/homebrew/bin/python3.{}".format(m), "/usr/local/bin/python3.{}".format(m),
                           "/Library/Frameworks/Python.framework/Versions/3.{}/bin/python3".format(m)]
    candidates += [[p] for p in extra_dirs if os.path.isfile(p)]
    for name in ("python3", "python"):
        exe = shutil.which(name)
        if exe:
            candidates.append([exe])

    seen = set()
    for cand in candidates:
        if len(cand) == 1:
            ver, exe = python_version(cand[0])
        else:  # "py -3.x" launcher: resolve to the real executable
            code, out = run(cand + ["-c", "import sys; print(sys.executable)"], timeout=30)
            if code != 0:
                continue
            ver, exe = python_version(out.strip().splitlines()[-1])
        if not ver or exe in seen:
            continue
        seen.add(exe)
        if PY_MIN <= ver[:2] <= PY_MAX:
            return exe, ver
        if ARGS.python and cand == [ARGS.python]:
            R.warning("--python {} is Python {}.{}, outside {}.{}-{}.{}".format(
                ARGS.python, ver[0], ver[1], PY_MIN[0], PY_MIN[1], PY_MAX[0], PY_MAX[1]))
    return None, None


def python_install_hint():
    if IS_WIN:
        return ("Install Python 3.13:  winget install -e --id Python.Python.3.13\n"
                "or download it from https://www.python.org/downloads/ , then run this again.")
    if IS_MAC:
        return "Install Python 3.13:  brew install python@3.13   (or https://www.python.org/downloads/)"
    return ("Install Python 3.13 and venv with your package manager, e.g.\n"
            "  Ubuntu/Debian: sudo apt install python3.13 python3.13-venv python3.13-dev\n"
            "  (older Ubuntu: sudo add-apt-repository ppa:deadsnakes/ppa first)\n"
            "  Fedora: sudo dnf install python3.13 python3.13-devel\n"
            "  Arch: sudo pacman -S python")


def step_python():
    exe, ver = find_python()
    if not exe:
        R.error("No Python {}.{}-{}.{} found (the pinned packages need it).".format(
            PY_MIN[0], PY_MIN[1], PY_MAX[0], PY_MAX[1]), python_install_hint())
        if IS_WIN and shutil.which("winget") and ask("Install Python 3.13 with winget now?"):
            code, out = run(["winget", "install", "-e", "--id", "Python.Python.3.13",
                             "--accept-package-agreements", "--accept-source-agreements"])
            if code == 0:
                R.info("Python installed. Open a new terminal and run this script again.")
            else:
                R.error("winget could not install Python", tail(out))
        return None
    R.good("Python {}.{}.{} - {}".format(ver[0], ver[1], ver[2], exe))
    return exe


# ---------------------------------------------------------------------------
# 2. System libraries
# ---------------------------------------------------------------------------
def portaudio_present():
    if IS_WIN:
        return True  # PyAudio ships Windows wheels with PortAudio included
    if shutil.which("pkg-config"):
        code, _ = run(["pkg-config", "--exists", "portaudio-2.0"])
        if code == 0:
            return True
    header_dirs = ["/usr/include", "/usr/local/include", "/opt/homebrew/include",
                   "/opt/local/include", "/usr/include/x86_64-linux-gnu"]
    if IS_MAC and shutil.which("brew"):
        code, out = run(["brew", "--prefix", "portaudio"])
        if code == 0:
            header_dirs.insert(0, os.path.join(out.strip(), "include"))
    return any(os.path.isfile(os.path.join(d, "portaudio.h")) for d in header_dirs)


def linux_install_cmd(packages):
    """packages: dict manager -> list of packages. Returns the command list or None."""
    for mgr, cmd in (("apt-get", ["sudo", "apt-get", "install", "-y"]),
                     ("dnf", ["sudo", "dnf", "install", "-y"]),
                     ("pacman", ["sudo", "pacman", "-S", "--needed", "--noconfirm"]),
                     ("zypper", ["sudo", "zypper", "install", "-y"])):
        if shutil.which(mgr) and mgr in packages:
            return cmd + packages[mgr]
    return None


def offer_install(cmd, what):
    if not cmd:
        return False
    R.info("Install command: " + " ".join(cmd))
    if ask("Run it now to install {}?".format(what)):
        print()
        code = subprocess.call(cmd)  # interactive: sudo may ask for a password
        print()
        return code == 0
    return False


def step_system():
    if ARGS.skip_system:
        R.info("Skipped (--skip-system)")
        return
    # PortAudio: required to build PyAudio on macOS/Linux
    if portaudio_present():
        R.good("PortAudio available" + (" (bundled with the PyAudio wheel)" if IS_WIN else ""))
    else:
        if IS_MAC:
            cmd = ["brew", "install", "portaudio"] if shutil.which("brew") else None
            hint = "Install Homebrew (https://brew.sh) then: brew install portaudio"
        else:
            cmd = linux_install_cmd({
                "apt-get": ["portaudio19-dev", "python3-dev", "build-essential"],
                "dnf": ["portaudio-devel", "python3-devel", "gcc"],
                "pacman": ["portaudio", "base-devel"],
                "zypper": ["portaudio-devel", "python3-devel", "gcc"],
            })
            hint = "Install the PortAudio development package (e.g. portaudio19-dev on Debian/Ubuntu)."
        if not ARGS.check and offer_install(cmd, "PortAudio") and portaudio_present():
            R.good("PortAudio installed")
        else:
            R.error("PortAudio development files not found - PyAudio cannot be built.", hint)

    # ffmpeg: optional, only used when retraining the classifier from MP3s
    if shutil.which("ffmpeg"):
        R.good("ffmpeg available (used only to retrain the sound classifier)")
    elif IS_WIN:
        R.good("ffmpeg not needed on Windows (MP3 decoding uses Media Foundation)")
    else:
        if IS_MAC:
            hint = "brew install ffmpeg"
        else:
            cmd = linux_install_cmd({"apt-get": ["ffmpeg"], "dnf": ["ffmpeg"],
                                     "pacman": ["ffmpeg"], "zypper": ["ffmpeg"]})
            hint = " ".join(cmd) if cmd else "Install ffmpeg with your package manager."
        R.warning("ffmpeg not found - only needed to retrain the classifier from MP3 files "
                  "(train_classifier.py).", hint)


# ---------------------------------------------------------------------------
# 3. Virtual environments
# ---------------------------------------------------------------------------
def venv_python(dir_):
    if IS_WIN:
        return os.path.join(dir_, "venv", "Scripts", "python.exe")
    return os.path.join(dir_, "venv", "bin", "python")


# Run inside a venv: compares installed versions with the "name==version" pins.
PIN_CHECK = r"""
import sys
from importlib import metadata
bad = []
for line in open("requirements.txt", encoding="utf-8"):
    line = line.split("#", 1)[0].strip()
    if "==" not in line:
        continue
    name, want = (x.strip() for x in line.split("==", 1))
    try:
        got = metadata.version(name)
    except metadata.PackageNotFoundError:
        got = "missing"
    if got != want:
        bad.append("%s %s (wants %s)" % (name, got, want))
print("; ".join(bad))
sys.exit(1 if bad else 0)
"""


def venv_status(dir_, import_check):
    """Returns (state, detail): state is 'ok', 'missing', 'stale' or 'broken'."""
    py = venv_python(dir_)
    if not os.path.isfile(py):
        return "missing", "no venv"
    ver, _ = python_version(py)
    if not ver or not (PY_MIN <= ver[:2] <= PY_MAX):
        return "broken", "venv python is {}".format(".".join(map(str, ver)) if ver else "not runnable")
    code, out = run([py, "-c", PIN_CHECK], cwd=dir_, timeout=120)
    if code != 0:
        return "stale", "packages differ from requirements.txt: " + tail(out, 1)
    code, out = run([py, "-c", import_check], cwd=dir_, timeout=300)
    if code != 0:
        return "broken", tail(out, 3)
    return "ok", "Python {}.{}.{}".format(*ver)


def build_venv(label, dir_, base_python, recreate):
    venv_dir = os.path.join(dir_, "venv")
    py = venv_python(dir_)
    if recreate and os.path.isdir(venv_dir):
        R.info("Removing old {}".format(os.path.relpath(venv_dir, ROOT)))
        shutil.rmtree(venv_dir, ignore_errors=True)
        if os.path.isdir(venv_dir):
            R.error("Could not delete {} - close programs using it and retry.".format(venv_dir))
            return False
    if not os.path.isfile(py):
        R.info("Creating {}".format(os.path.relpath(venv_dir, ROOT)))
        code, out = run([base_python, "-m", "venv", venv_dir])
        if code != 0 or not os.path.isfile(py):
            hint = tail(out)
            if IS_LINUX:
                hint += "\nOn Debian/Ubuntu install the venv module: sudo apt install python3.X-venv"
            R.error("Could not create the {} virtual environment.".format(label), hint)
            return False
    R.info("Installing {} packages (first time takes several minutes)...".format(label))
    pip = [py, "-m", "pip", "--disable-pip-version-check", "--no-input"]
    run(pip + ["install", "--upgrade", "pip", "wheel"], timeout=600)
    code, out = run(pip + ["install", "-r", "requirements.txt"], cwd=dir_, timeout=3600)
    if code != 0:
        hint = tail(out)
        if "portaudio" in out.lower():
            hint += "\nPyAudio needs the PortAudio development files - see step 2."
        R.error("pip install failed for {} (full output in {}).".format(label, os.path.relpath(LOG_FILE, ROOT)),
                hint)
        return False
    return True


def step_venvs(base_python):
    all_ok = True
    for label, dir_, import_check in VENVS:
        rel = os.path.relpath(os.path.join(dir_, "venv"), ROOT)
        state, detail = venv_status(dir_, import_check)
        if state == "ok" and not ARGS.force:
            R.good("{} environment ready - {} ({})".format(label, rel, detail))
            continue
        if ARGS.check:
            R.error("{} environment {}: {} - {}".format(label, state, rel, detail),
                    RERUN)
            all_ok = False
            continue
        if not base_python:
            R.error("{} environment {} and no suitable Python to build it.".format(label, state))
            all_ok = False
            continue
        if state != "ok":
            R.info("{} environment {}: {}".format(label, state, detail))
        recreate = ARGS.force or state == "broken"
        if build_venv(label, dir_, base_python, recreate):
            state, detail = venv_status(dir_, import_check)
            if state == "ok":
                R.good("{} environment ready - {} ({})".format(label, rel, detail))
                continue
            R.error("{} environment still not usable: {}".format(label, detail))
        all_ok = False
    return all_ok


# ---------------------------------------------------------------------------
# 4. Vosk speech model
# ---------------------------------------------------------------------------
def model_path():
    """Mirrors AudioListener._resolve_model_path: accepts one level of nesting."""
    if not os.path.isdir(MODEL_DIR):
        return None
    if set(os.listdir(MODEL_DIR)) & MODEL_MARKERS:
        return MODEL_DIR
    for sub in os.listdir(MODEL_DIR):
        cand = os.path.join(MODEL_DIR, sub)
        if os.path.isdir(cand) and set(os.listdir(cand)) & MODEL_MARKERS:
            return cand
    return None


def total_ram_gb():
    try:
        if IS_WIN:
            import ctypes

            class MEMSTAT(ctypes.Structure):
                _fields_ = [("dwLength", ctypes.c_ulong), ("dwMemoryLoad", ctypes.c_ulong),
                            ("ullTotalPhys", ctypes.c_ulonglong), ("ullAvailPhys", ctypes.c_ulonglong),
                            ("ullTotalPageFile", ctypes.c_ulonglong), ("ullAvailPageFile", ctypes.c_ulonglong),
                            ("ullTotalVirtual", ctypes.c_ulonglong), ("ullAvailVirtual", ctypes.c_ulonglong),
                            ("ullAvailExtendedVirtual", ctypes.c_ulonglong)]
            st = MEMSTAT()
            st.dwLength = ctypes.sizeof(MEMSTAT)
            ctypes.windll.kernel32.GlobalMemoryStatusEx(ctypes.byref(st))
            return gb(st.ullTotalPhys)
        if IS_MAC:
            return gb(int(subprocess.check_output(["sysctl", "-n", "hw.memsize"]).strip()))
        with open("/proc/meminfo") as f:
            for line in f:
                if line.startswith("MemTotal:"):
                    return int(line.split()[1]) / (1024 ** 2)
    except Exception:
        pass
    return None


def download(url, dest):
    """Download with resume support and a progress line."""
    have = os.path.getsize(dest) if os.path.exists(dest) else 0
    req = urllib.request.Request(url, headers={"User-Agent": "soundbridge-setup"})
    if have:
        req.add_header("Range", "bytes={}-".format(have))
    with urllib.request.urlopen(req, timeout=60) as resp:
        if have and resp.status != 206:
            have = 0  # server ignored the range; start over
        total = resp.length + have if resp.length else None
        mode = "ab" if have else "wb"
        done, start, last = have, time.time(), 0.0
        with open(dest, mode) as f:
            while True:
                chunk = resp.read(1 << 20)
                if not chunk:
                    break
                f.write(chunk)
                done += len(chunk)
                now = time.time()
                if now - last > 0.5:
                    last = now
                    speed = (done - have) / max(now - start, 1e-6) / (1 << 20)
                    pct = " {:5.1f}%".format(100.0 * done / total) if total else ""
                    sys.stdout.write("\r         {:.2f} GB{}  {:.1f} MB/s   ".format(gb(done), pct, speed))
                    sys.stdout.flush()
    sys.stdout.write("\n")
    if total and done < total:
        raise IOError("download incomplete ({} of {} bytes)".format(done, total))


def download_with_retries(url, dest, max_stalls=5):
    """The model server often drops long transfers; resume until done or no progress is made."""
    stalls = 0
    while True:
        before = os.path.getsize(dest) if os.path.exists(dest) else 0
        try:
            download(url, dest)
            return True
        except KeyboardInterrupt:
            raise
        except Exception as exc:
            after = os.path.getsize(dest) if os.path.exists(dest) else 0
            stalls = 0 if after > before else stalls + 1
            log("download interrupted at {} bytes: {}".format(after, exc))
            if stalls >= max_stalls:
                R.error("Model download failed: {}".format(exc), "Run this again - the download resumes.")
                return False
            R.info("Connection dropped at {:.2f} GB - resuming...".format(gb(after)))
            time.sleep(min(2 * (stalls + 1), 10))


def step_model():
    if ARGS.skip_model:
        R.info("Skipped (--skip-model)")
        return True
    ram = total_ram_gb()
    if ram is not None:
        if ram < MODEL_RAM_NEEDED_GB:
            R.warning("This machine has {:.1f} GB RAM; {} needs about 7.5 GB while loading.".format(ram, MODEL_NAME),
                      "Close other programs before starting the listener, or use a smaller Vosk model.")
        else:
            R.good("{:.1f} GB RAM (the speech model needs about 7.5 GB while loading)".format(ram))

    path = model_path()
    if path:
        R.good("Speech model found - {}".format(os.path.relpath(path, ROOT)))
        return True
    if ARGS.check:
        R.error("Speech model {} not found in the project root.".format(MODEL_NAME), RERUN)
        return False

    zip_ok = os.path.isfile(MODEL_ZIP) and zipfile.is_zipfile(MODEL_ZIP)
    if not zip_ok:
        free = gb(shutil.disk_usage(ROOT).free)
        if free < MODEL_DISK_NEEDED_GB:
            R.error("Only {:.1f} GB free disk space; the model needs about {:.0f} GB.".format(
                free, MODEL_DISK_NEEDED_GB))
            return False
        R.warning("Speech model {} not found.".format(MODEL_NAME))
        if not ask("Download it now from alphacephei.com? (about 1.8 GB)", default_yes=True):
            R.error("Speech model missing.",
                    "Download {} and extract it into {}".format(MODEL_URL, ROOT))
            return False
        if not download_with_retries(MODEL_URL, MODEL_ZIP):
            return False
        if not zipfile.is_zipfile(MODEL_ZIP):
            R.error("The downloaded file is not a valid zip. Delete {} and retry.".format(MODEL_ZIP))
            return False

    R.info("Extracting {}.zip (takes a few minutes)...".format(MODEL_NAME))
    try:
        with zipfile.ZipFile(MODEL_ZIP) as zf:
            root_real = os.path.realpath(ROOT)
            for member in zf.namelist():  # refuse paths that escape the project folder
                target = os.path.realpath(os.path.join(ROOT, member))
                if not (target == root_real or target.startswith(root_real + os.sep)):
                    raise IOError("unsafe path in zip: " + member)
            zf.extractall(ROOT)
    except Exception as exc:
        R.error("Could not extract the model: {}".format(exc), "Delete {} and run this again.".format(MODEL_ZIP))
        return False
    path = model_path()
    if not path:
        R.error("Extraction finished but no model files were found in {}.".format(MODEL_DIR))
        return False
    os.remove(MODEL_ZIP)
    R.good("Speech model installed - {}".format(os.path.relpath(path, ROOT)))
    return True


# ---------------------------------------------------------------------------
# 5 + 6. Classifier and self-tests
# ---------------------------------------------------------------------------
def step_classifier(listener_ready):
    models = os.path.join(LST_DIR, "models")
    need = ["sound_classifier.joblib", "sound_scaler.joblib"]
    if all(os.path.isfile(os.path.join(models, n)) for n in need):
        R.good("Trained classifier files present - python_listener/models/")
        return
    sounds = os.path.join(LST_DIR, "sounds")
    has_audio = os.path.isdir(sounds) and any(
        f.lower().endswith((".mp3", ".wav", ".ogg", ".flac"))
        for _, _, files in os.walk(sounds) for f in files)
    if ARGS.check or not listener_ready or not has_audio:
        R.warning("Trained classifier missing - the listener will fall back to a placeholder model.",
                  "Put training audio in python_listener/sounds/<category>/ and run\n"
                  "python_listener/train_classifier.py with the listener venv.")
        return
    if ask("Trained classifier missing. Train it now from python_listener/sounds/?", default_yes=True):
        R.info("Training (a few minutes)...")
        code, out = run([venv_python(LST_DIR), "train_classifier.py"], cwd=LST_DIR, timeout=3600)
        if code == 0:
            R.good("Classifier trained")
        else:
            R.error("Training failed", tail(out))


def step_selftest(venvs_ok):
    if not os.path.isfile(venv_python(API_DIR)) or not os.path.isfile(venv_python(LST_DIR)):
        R.error("Self-test skipped - the virtual environments are not ready.")
        return
    code, out = run([venv_python(API_DIR), "-c", API_TEST], cwd=API_DIR, timeout=300)
    if code == 0 and "SBCHECK api" in out:
        mode = out.split("SBCHECK api", 1)[1].split()[0]
        R.good("API server loads, database ready - flask_api/data/soundbridge.db (async_mode={})".format(mode))
    else:
        R.error("API server self-test failed", tail(out))

    code, out = run([venv_python(LST_DIR), "-c", LST_TEST], cwd=LST_DIR, timeout=300)
    marker = [l for l in out.splitlines() if l.startswith("SBCHECK listener")]
    if code != 0 or not marker:
        R.error("Listener self-test failed", tail(out))
        return
    _, _, trained, mics = marker[-1].split()
    if trained == "1":
        R.good("Listener packages load, trained sound classifier loaded")
    else:
        R.warning("Trained classifier could not be loaded - a placeholder model will be used.",
                  "Check that scikit-learn matches the version that saved models/*.joblib (1.8.0).")
    if mics == "0":
        hint = None
        if IS_MAC:
            hint = "macOS: allow microphone access for your terminal in System Settings > Privacy & Security."
        elif IS_LINUX:
            hint = "Linux: check that your user can access audio devices (e.g. the 'audio' group)."
        R.warning("No microphone input device found. Connect one before using SoundBridge AI.", hint)
    else:
        R.good("{} microphone input device(s) found".format(mics))


# ---------------------------------------------------------------------------
# 7. Flutter app
# ---------------------------------------------------------------------------
def find_flutter():
    exe = shutil.which("flutter")
    if exe:
        return exe
    home = os.path.expanduser("~")
    names = ["flutter.bat"] if IS_WIN else ["flutter"]
    dirs = [os.environ.get("FLUTTER_ROOT", ""), os.path.join(home, "flutter"),
            os.path.join(home, "development", "flutter"), os.path.join(home, "dev", "flutter"),
            os.path.join(home, "snap", "flutter", "common", "flutter")]
    if IS_WIN:
        dirs += [os.path.join(os.environ.get("SystemDrive", "C:") + os.sep, "flutter"),
                 os.path.join(os.environ.get("LOCALAPPDATA", ""), "flutter")]
    else:
        dirs += ["/opt/flutter", "/usr/local/flutter", "/opt/homebrew/Caskroom/flutter"]
    for d in dirs:
        for n in names:
            p = os.path.join(d, "bin", n)
            if d and os.path.isfile(p):
                return p
    return None


def step_flutter():
    if ARGS.skip_flutter:
        R.info("Skipped (--skip-flutter)")
        return
    if not os.path.isfile(os.path.join(APP_DIR, "pubspec.yaml")):
        R.warning("flutter_app/pubspec.yaml not found - skipping the app.")
        return
    flutter = find_flutter()
    if not flutter:
        R.warning("Flutter SDK not found - needed only to build or run the app.",
                  "Install it from https://docs.flutter.dev/get-started/install and add flutter/bin to PATH.")
        return
    R.good("Flutter SDK - {}".format(flutter))
    pkg_config = os.path.join(APP_DIR, ".dart_tool", "package_config.json")
    lock = os.path.join(APP_DIR, "pubspec.lock")
    fresh = (os.path.isfile(pkg_config) and os.path.isfile(lock)
             and os.path.getmtime(pkg_config) >= os.path.getmtime(lock)
             and os.path.getmtime(pkg_config) >= os.path.getmtime(os.path.join(APP_DIR, "pubspec.yaml")))
    if fresh and not ARGS.force:
        R.good("App packages already fetched")
        return
    if ARGS.check:
        R.warning("App packages not fetched yet.", "Run: cd flutter_app && flutter pub get")
        return
    R.info("Running flutter pub get...")
    cmd = [flutter, "pub", "get"]
    if IS_WIN and flutter.lower().endswith(".bat"):
        cmd = ["cmd.exe", "/c"] + cmd
    code, out = run(cmd, cwd=APP_DIR, timeout=900)
    if code == 0:
        R.good("App packages ready")
    else:
        R.warning("flutter pub get failed (the API and listener are not affected).", tail(out))


# ---------------------------------------------------------------------------
# Summary
# ---------------------------------------------------------------------------
def lan_ip():
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        s.connect(("10.255.255.255", 1))  # no packet is sent; picks the outbound interface
        return s.getsockname()[0]
    except OSError:
        return None
    finally:
        s.close()


def api_port():
    cfg = os.path.join(ROOT, "soundbridge.config")
    if os.path.isfile(cfg):
        with open(cfg, encoding="utf-8", errors="replace") as f:
            for line in f:
                if line.strip().startswith("API_PORT="):
                    return line.split("=", 1)[1].strip() or "5000"
    return "5000"


def print_next_steps():
    act = r"venv\Scripts\activate" if IS_WIN else "source venv/bin/activate"
    port = api_port()
    print("\n" + _c("1", "Next steps"))
    if IS_WIN:
        print("  Start everything with:  start.bat")
        print("  Or one terminal each:")
    else:
        print("  Start each part in its own terminal:")
    print("    1) cd flask_api && {} && python app.py".format(act))
    print("    2) cd python_listener && {} && python audio_listener.py".format(act))
    print("    3) cd flutter_app && flutter run")
    ip = lan_ip()
    if ip:
        print("\n  On the phone app, set the server to {}:{} (same WiFi network).".format(ip, port))
    if IS_LINUX:
        print("  If a firewall is active, allow TCP port {} (e.g. sudo ufw allow {}/tcp).".format(port, port))
    elif IS_MAC:
        print("  If macOS asks whether Python may accept incoming connections, choose Allow.")
    elif IS_WIN:
        print("  start.bat adds the Windows Firewall rule for port {} on its first run.".format(port))


def save_state(ok):
    os.makedirs(STATE_DIR, exist_ok=True)
    state = {
        "ok": ok,
        "time": time.strftime("%Y-%m-%dT%H:%M:%S"),
        "platform": platform.platform(),
        "warnings": R.warn,
        "failures": R.fail,
    }
    with open(STATE_FILE, "w", encoding="utf-8") as f:
        json.dump(state, f, indent=2)


def main():
    global ARGS
    parser = argparse.ArgumentParser(
        description="Set up SoundBridge AI on Windows, macOS or Linux, or check an existing setup.")
    parser.add_argument("--check", action="store_true", help="only report the status; change nothing")
    parser.add_argument("--force", action="store_true", help="recreate both virtual environments")
    parser.add_argument("--yes", "-y", action="store_true", help="answer yes to every prompt")
    parser.add_argument("--skip-model", action="store_true", help="do not check or download the Vosk model")
    parser.add_argument("--skip-flutter", action="store_true", help="do not check Flutter / run pub get")
    parser.add_argument("--skip-system", action="store_true", help="do not check PortAudio / ffmpeg")
    parser.add_argument("--python", metavar="PATH", help="Python 3.11-3.13 interpreter to build the venvs with")
    ARGS = parser.parse_args()

    if ARGS.check and ARGS.force:
        parser.error("--check and --force cannot be combined")
    if not os.path.isfile(os.path.join(API_DIR, "app.py")) or not os.path.isfile(
            os.path.join(LST_DIR, "audio_listener.py")):
        print("Run this from the SoundBridge AI project folder (flask_api/ and python_listener/ not found).")
        return 2

    os.makedirs(STATE_DIR, exist_ok=True)
    log("\n===== setup.py {} on {} =====".format(" ".join(sys.argv[1:]), platform.platform()))

    print(_c("1", "\nSoundBridge AI setup") + ("  (check only)" if ARGS.check else ""))
    print("  {} | {}".format(platform.platform(), ROOT))
    total = 7

    step(1, total, "Python interpreter")
    base_python = step_python()

    step(2, total, "System libraries")
    step_system()

    step(3, total, "Python virtual environments")
    venvs_ok = step_venvs(base_python)

    step(4, total, "Speech recognition model")
    step_model()

    step(5, total, "Sound classifier")
    step_classifier(venvs_ok)

    step(6, total, "Self-test")
    if venvs_ok:
        step_selftest(venvs_ok)
    else:
        R.info("Skipped - fix the virtual environment errors above first.")

    step(7, total, "Flutter app")
    step_flutter()

    ok = not R.fail
    save_state(ok)
    print()
    if ok:
        print(_c("32;1", "Setup complete") + " - {} checks passed, {} warning(s).".format(len(R.ok), len(R.warn)))
        print_next_steps()
    else:
        print(_c("31;1", "Setup incomplete") + " - {} problem(s):".format(len(R.fail)))
        for f in R.fail:
            print("  - " + f)
        print("  Details: {}".format(os.path.relpath(LOG_FILE, ROOT)))
    return 0 if ok else 1


if __name__ == "__main__":
    try:
        sys.exit(main())
    except KeyboardInterrupt:
        print("\nInterrupted.")
        sys.exit(130)

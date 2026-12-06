# SoundBridge AI

> Real-time audio transcription and environmental sound awareness for hearing-impaired users — fully offline, over local WiFi.

SoundBridge AI listens to the environment through a microphone, transcribes speech and classifies sounds (alarms, knocks, doorbells, emergencies), and streams the results to one or more Flutter mobile apps in real time. Every alert triggers a distinct haptic vibration pattern so users know what is happening without hearing it. No internet connection is required — everything runs on your local network.

---

## Features

- **Offline-first** — no cloud, no internet; all processing runs on local hardware
- **Real-time transcription** — Vosk offline ASR (<500 ms utterance-to-display latency)
- **7 sound categories** — speech, alarm, doorbell, knock, emergency, background noise, other
- **Distinct haptic patterns** — per-sound vibration patterns with configurable intensity and per-type enable/disable
- **Multi-client** — 10+ Flutter devices can receive the same stream simultaneously
- **SQLite conversation history** — every session is saved locally; browsable and exportable
- **Export formats** — plain text (.txt), subtitles (.srt), PDF (.pdf)
- **Accessible UI** — adjustable font size, dark mode, high-contrast mode

---

## Architecture

```
┌─────────────────────────────────────────┐
│      PYTHON LISTENER  (python_listener/)│
│                                         │
│  Microphone → PyAudio → Vosk ASR        │
│                      → Sound Classifier │
│                      → HTTP POST event  │
└────────────────┬────────────────────────┘
                 │ HTTP POST /api/audio_event
                 ▼
┌─────────────────────────────────────────┐
│      FLASK API SERVER  (flask_api/)     │
│                                         │
│  Event buffer (100 events, in-memory)   │
│  WebSocket broadcast → all clients      │
│  REST endpoints for status & history    │
└────────────────┬────────────────────────┘
                 │ WebSocket (socket.io)
                 ▼
┌─────────────────────────────────────────┐
│      FLUTTER APP  (flutter_app/)        │
│                                         │
│  Live event feed + transcription view   │
│  Haptic feedback per sound type         │
│  SQLite conversation storage            │
│  Export: TXT / SRT / PDF               │
└─────────────────────────────────────────┘
```

---

## Prerequisites

**Server / PC (runs the Python Listener + Flask API)** — Windows, macOS or Linux
- Python 3.11, 3.12 or 3.13 (the pinned packages need it)
- About 8 GB RAM (the Vosk model peaks at ~7.5 GB while loading) and ~5 GB free disk
- A microphone (USB or built-in)
- macOS / Linux only: PortAudio development files to build PyAudio (`setup.py` checks for them and offers to install them)
- Local WiFi network

**Mobile device**
- Android device (or emulator)
- Flutter SDK ≥ 3.0 to build the app
- Same WiFi network as the server

**Vosk speech model** — `vosk-model-en-us-0.22` (2.88 GB). Not stored in git;
`setup.py` (or `start.bat`) downloads and extracts it into the project root.

---

## Installation

```bash
git clone git@github.com:astra-vlabs/hearing_assist_system.git
cd hearing_assist_system
python setup.py          # Windows   (use "py setup.py" if "python" is not on PATH)
python3 setup.py         # macOS / Linux
```

`setup.py` uses only the Python standard library and is safe to re-run: the first run
sets everything up, and later runs confirm that the setup is still complete and repair
whatever is missing. It:

1. Finds a Python 3.11–3.13 interpreter (on Windows it can install one with `winget`).
2. Checks system libraries: PortAudio (macOS/Linux) and, optionally, ffmpeg (only for retraining).
3. Creates `flask_api/venv` and `python_listener/venv` and installs the pinned requirements;
   a venv is updated whenever its packages differ from `requirements.txt`.
4. Downloads the Vosk model (about 1.8 GB, resumable) if it is missing; warns if RAM is low.
5. Checks the trained sound classifier in `python_listener/models/`.
6. Self-tests the imports, initialises the SQLite database, loads the classifier and counts microphones.
7. Runs `flutter pub get` if the Flutter SDK is installed.

| Option | Effect |
|---|---|
| `--check` | Only report the status; change nothing. Exit code 0 = ready, 1 = something is missing. |
| `--force` | Recreate both virtual environments. |
| `--yes` | Answer yes to every prompt (unattended install). |
| `--skip-model`, `--skip-flutter`, `--skip-system` | Skip that step. |
| `--python PATH` | Build the venvs with this interpreter. |

The log is written to `.soundbridge/setup_py.log`.

On **Windows** you can instead double-click `start.bat`, which performs its own setup on
first run and then launches the API, the listener and the app (`start.bat --help` lists its options).

---

## Running the System

Start each component in a separate terminal from the project root.

**Terminal 1 — Flask API**
```bash
cd flask_api
source venv/bin/activate        # Windows: venv\Scripts\activate
python app.py
# Server starts on 0.0.0.0:5000
```

**Terminal 2 — Python Listener**
```bash
cd python_listener
source venv/bin/activate
python audio_listener.py
# Lists available microphones, then begins capture
```

**Terminal 3 — Flutter App**
```bash
cd flutter_app
flutter pub get
flutter run
```

After the Flutter app launches, open **Connection Settings** (the WiFi icon on the home screen) and enter the server's local IP address (e.g. `192.168.1.100`) and port (`5000`).

---

## Configuration

### Flask API

| Environment variable | Default | Description |
|---|---|---|
| `HOST` | `0.0.0.0` | Interface to bind to |
| `PORT` | `5000` | Port to listen on |
| `SECRET_KEY` | `soundbridge_secret` | Flask session secret |

```bash
HOST=192.168.1.100 PORT=8080 python app.py
```

### Python Listener

Edit the `config` dict at the bottom of `audio_listener.py`:

| Key | Default | Description |
|---|---|---|
| `device_index` | `None` (system default) | Microphone device index (run the script to list available devices) |
| `model_path` | `../vosk-model-en-us-0.22` | Path to Vosk model |
| `api_url` | `http://localhost:5000/api/audio_event` | Flask API endpoint |
| `sound_threshold` | `0.1` | Minimum amplitude (0–1) to trigger processing |
| `event_cooldown` | `0.5` | Minimum seconds between events |

### Flutter App

All settings are accessible from the app UI:
- **Connection Settings** — server IP and port
- **Display Settings** — font size (12–32 pt), dark mode, high contrast
- **Haptic Settings** — global intensity (0–100%), per-sound-type enable/disable, pattern preview buttons

---

## API Reference

### `GET /api/status`
```json
{
  "status": "running",
  "uptime_seconds": 3600,
  "connected_clients": 2,
  "buffered_events": 47
}
```

### `GET /api/recent_events?limit=10&type=speech&urgency=high`
```json
{
  "events": [ { "event_id": "...", "type": "speech", "message": "Hello", "urgency": "normal", "confidence": 0.92, "timestamp": "..." } ],
  "total": 1,
  "filtered_by": { "type": "speech", "urgency": "high" }
}
```

### `POST /api/audio_event`

Request body:
```json
{
  "event_id": "1716100305123_speech",
  "timestamp": "2025-05-19T06:51:45",
  "type": "speech",
  "message": "The meeting starts at nine",
  "urgency": "normal",
  "confidence": 0.88
}
```

Response: `{ "status": "ok", "event_id": "..." }`

---

## Haptic Patterns

| Sound type | Urgency | Vibration pattern | Repeats |
|---|---|---|---|
| `emergency` | high | 300ms–100ms–300ms–100ms–500ms | Yes (until dismissed) |
| `alarm` | high | 200ms–100ms–200ms–100ms–200ms | Yes (until dismissed) |
| `doorbell` | normal | 200ms–300ms–200ms | No |
| `knock` | normal | 150ms–200ms–150ms | No |
| `speech` | normal | 80ms pulse (optional, off by default) | No |
| `background_noise` | low | None (visual indicator only) | — |
| `other` | normal | 150ms pulse | No |

Alarm and emergency alerts flash a banner on screen; dismissing it cancels the repeating vibration.

---

## Deployment Options

**Raspberry Pi 4 (classroom / home)**
Connect a USB microphone to a Pi 4 (4 GB RAM minimum). Run the Python Listener and Flask API as background services. All students' phones connect over classroom WiFi.

**Desktop / laptop (personal use)**
Run all three components on a single laptop. Create a mobile hotspot from the laptop so your phone can connect without a router.

**Dedicated server (office / institution)**
Run the Listener and API on a server connected to the organisation's WiFi. Supports 10+ simultaneous mobile clients.

---

## Vosk Model

The system uses `vosk-model-en-us-0.22`, a large (2.88 GB) accurate US English model with the following benchmark results:

| Test set | WER |
|---|---|
| LibriSpeech test-clean | 5.69% |
| TED-LIUM | 6.05% |
| Callcenter | 29.78% |

Other Vosk models (including smaller/faster ones) can be used by changing `model_path` in `audio_listener.py`.

---

## Sound Classifier

`python_listener/sound_classifier.py` loads a **RandomForest** model trained by
`train_classifier.py` on 88 librosa features (MFCC mean/std, spectral centroid, rolloff,
ZCR, RMS). The trained model ships in `python_listener/models/`. It predicts
`alarm`, `doorbell`, `knock`, `emergency` and `other`; speech is detected by Vosk.
The training clips are not committed — see `python_listener/sounds/README.md` to retrain.

---

## Known Limitations

- **Sound classifier accuracy** — trained on a small set of clips; more labeled audio improves it
- **Single-threaded audio** — the Python Listener processes one audio chunk at a time
- **No authentication** — WebSocket and REST API are open; intended for trusted local networks only

---

## Project Structure

```
hearing_assist_system/
├── vosk-model-en-us-0.22/     # Vosk model (download separately)
├── flask_api/
│   ├── app.py                 # Flask + socket.io server, SQLite conversation history
│   └── requirements.txt
├── python_listener/
│   ├── audio_listener.py      # Audio capture, VAD, event dispatch
│   ├── sound_classifier.py    # RandomForest sound classification
│   ├── train_classifier.py    # Trains models/ from sounds/<category>/
│   ├── models/                # Trained classifier (joblib)
│   ├── sounds/                # Training audio (not committed)
│   └── requirements.txt
├── flutter_app/
│   └── lib/
│       ├── main.dart
│       ├── config/app_config.dart
│       ├── models/            # AudioEvent, Conversation
│       ├── screens/           # Home, Settings, Haptic, Display, History, Connection
│       ├── services/          # SocketService, DatabaseService, FeedbackService, ApiService
│       └── widgets/           # EventFeed, AlertIndicator
├── setup.py                   # Cross-platform first-time setup / setup check
├── start.bat                  # Windows one-click setup + launcher
├── soundbridge.config         # start.bat settings
├── setup.sh                   # Legacy Linux/macOS setup (superseded by setup.py)
└── README.md
```

---

## License

No license has been chosen yet, so all rights are reserved by the author. Add a
`LICENSE` file to allow others to use, modify or redistribute the code.

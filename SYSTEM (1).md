# SYSTEM.md

**SoundBridge AI System Architecture Blueprint**

A three-component, offline-first distributed system for real-time audio detection and transcription targeting hearing-impaired users. All communication is over local WiFi — no cloud dependency.

---

## 1. System Vision

SoundBridge AI is a **distributed assistive system** that provides:
1. **Real-time speech-to-text transcription** with speaker identification
2. **Environmental sound awareness** through haptic feedback
3. **Offline-first operation** over local WiFi (no internet required)
4. **Multi-client support** (multiple mobile devices viewing same transcription)

**Architecture Philosophy:** Heavy processing happens on a dedicated edge device (Raspberry Pi, local PC, edge server). Mobile apps are lightweight UI clients that display transcriptions and provide haptic feedback.

**Target Users:** Hearing-impaired individuals in homes, classrooms, offices, or any environment with local WiFi infrastructure.

**Design Philosophy:** Distributed processing, offline-capable, privacy-respecting (no cloud), affordable (commodity hardware).

---

## 2. System Architecture Overview

### 2.1 Three-Component Architecture

```
┌─────────────────┐
│   MICROPHONE    │ (USB mic, laptop mic, Pi mic)
└────────┬────────┘
         │ Audio Stream
         ▼
┌─────────────────────────────────────────┐
│      PYTHON LISTENER                    │
│   (Audio Processor / ML Engine)         │
│                                         │
│  ├─ Audio Capture (PyAudio)            │
│  ├─ Voice Activity Detection           │
│  ├─ Speech Recognition (Vosk)          │
│  ├─ Sound Classification (scikit-learn)│
│  └─ Event Generation                   │
└────────┬────────────────────────────────┘
         │ HTTP POST (Audio Events)
         ▼
┌─────────────────────────────────────────┐
│         FLASK API SERVER                │
│   (Coordination / WebSocket Hub)        │
│                                         │
│  ├─ Event Buffering (100 events)       │
│  ├─ WebSocket Broadcasting             │
│  ├─ REST API (status, queries)         │
│  └─ Client Connection Management       │
└────────┬────────────────────────────────┘
         │ WebSocket (Real-time Events)
         ▼
┌─────────────────────────────────────────┐
│      FLUTTER MOBILE APP(S)              │
│     (UI Client / Haptic Output)         │
│                                         │
│  ├─ Real-time Transcription Display    │
│  ├─ Haptic Feedback Generation         │
│  ├─ Local SQLite Storage               │
│  ├─ Conversation Export (PDF/DOCX)     │
│  └─ Settings & Configuration           │
└─────────────────────────────────────────┘
```

**Data Flow:**
```
[Microphone] → [Python Listener] --HTTP POST--> [Flask API] --WebSocket--> [Flutter App(s)]
```

**Key Insight:** The mobile app is **not** running neural networks. It's a lightweight client for display, haptics, and local storage only.

---

## 3. Component Specifications

### 3.1 Component 1: Python Listener (Audio Processor)

**Location:** `python_listener/`  
**Language:** Python 3.7+  
**Role:** Heavy ML processing, audio capture, event generation

#### Responsibilities

1. **Audio Capture**
   - Capture from system microphone via PyAudio
   - 16 kHz sampling rate, mono channel
   - Continuous circular buffer (3-second window)

2. **Voice Activity Detection (VAD)**
   - Amplitude threshold: 0.1
   - Event cooldown: 0.5 seconds
   - Prevents duplicate event floods

3. **Speech Recognition**
   - **Engine:** Vosk (offline ASR model)
   - **Model:** `vosk-model-small-en-us-0.15` or larger
   - **Output:** Transcribed text + confidence score
   - **Latency Target:** <500ms from utterance end

4. **Environmental Sound Classification**
   - **Engine:** RandomForest (scikit-learn)
   - **Features:** 10 audio features (amplitude, energy, spectral variation, ZCR, etc.)
   - **Categories:** alarm, knock, doorbell, speech, background noise, etc.
   - **Training:** Requires real-world labeled audio data (current model is placeholder)

5. **Event Generation**
   - Package results into JSON audio events
   - POST to Flask API via HTTP
   - Include: event_id, timestamp, type, message, urgency, confidence

#### Technical Stack

- **PyAudio** - Audio I/O
- **Vosk** - Offline speech recognition
- **NumPy** - Audio signal processing
- **scikit-learn / joblib** - Sound classification
- **librosa** - Feature extraction (optional enhancement)
- **requests** - HTTP client for posting events

#### Configuration

- Microphone device ID (auto-detect or manual config)
- Vosk model path (hardcoded, should be configurable)
- Flask API endpoint URL (default: `http://localhost:5000`)
- VAD threshold and cooldown settings
- Sound classifier model path

#### Performance Targets

| Metric | Target |
|--------|--------|
| Audio Capture Latency | <50ms |
| ASR Inference (per utterance) | <500ms |
| Sound Classification | <100ms |
| CPU Usage (idle) | <10% |
| CPU Usage (active speech) | <40% |
| Memory Usage | <500MB |

#### Known Limitations (Current Implementation)

- Sound classifier trained on dummy data (not production-ready)
- Vosk model path is hardcoded
- Single-threaded processing (no parallel audio + classification)
- No dynamic model loading (all models loaded at startup)

---

### 3.2 Component 2: Flask API Server (Coordination Hub)

**Location:** `flask_api/`  
**Language:** Python / Flask  
**Role:** Event buffering, WebSocket broadcasting, client management

#### Responsibilities

1. **Event Ingestion**
   - `POST /api/audio_event` - Receive events from Python Listener
   - Validate JSON schema
   - Append to in-memory event buffer (max 100 events)

2. **WebSocket Broadcasting**
   - flask-socketio for WebSocket support
   - Broadcast every incoming event to all connected clients
   - Namespace: default (`/`)

3. **Event Buffering**
   - In-memory ring buffer (last 100 events)
   - No persistence (events lost on restart)
   - Query via `GET /api/recent_events?limit=10&type=speech`

4. **Client Management**
   - Track connected WebSocket clients
   - Provide client count via `GET /api/status`
   - Handle client disconnections gracefully

5. **REST API Endpoints**
   - `GET /api/status` - Server health, uptime, client count
   - `GET /api/recent_events` - Query buffered events with filters
   - `POST /api/audio_event` - Ingest new event

#### Technical Stack

- **Flask** - Web framework
- **flask-socketio** - WebSocket support
- **flask-cors** - CORS enabled (all origins)
- **Python collections.deque** - Circular buffer

#### Configuration

- Port: 5000 (configurable via environment variable)
- CORS: Open to all origins (should restrict in production)
- Buffer size: 100 events (configurable)
- WebSocket ping interval: 25 seconds

#### API Schemas

**Audio Event Schema (POST /api/audio_event):**
```json
{
  "event_id": "unique_timestamp_type",
  "timestamp": "2025-05-19T06:51:45",
  "type": "speech|alarm|knock|other",
  "message": "Transcribed text or sound description",
  "urgency": "high|normal|low",
  "confidence": 0.95,
  "received_at": "2025-05-19T06:51:46"
}
```

**Status Response (GET /api/status):**
```json
{
  "status": "running",
  "uptime_seconds": 3600,
  "connected_clients": 2,
  "buffered_events": 47
}
```

**Recent Events Response (GET /api/recent_events?limit=5&type=speech):**
```json
{
  "events": [
    { "event_id": "...", "timestamp": "...", "type": "speech", "message": "..." },
    { ... }
  ],
  "total": 5,
  "filtered_by": "type=speech"
}
```

#### Performance Targets

| Metric | Target |
|--------|--------|
| Event Ingestion Latency | <10ms |
| WebSocket Broadcast Latency | <20ms |
| Concurrent Clients Supported | 10+ |
| Memory Usage | <100MB |

#### Known Limitations (Current Implementation)

- Event buffer is in-memory only (lost on restart)
- No authentication (open WebSocket)
- CORS open to all origins (security risk)
- No rate limiting on `/api/audio_event` endpoint

---

### 3.3 Component 3: Flutter Mobile App (UI Client)

**Location:** `flutter_app/`  
**Language:** Dart / Flutter  
**Role:** Lightweight UI, haptic output, local storage, export

#### Responsibilities

1. **WebSocket Client**
   - Connect to Flask API WebSocket
   - Listen for real-time audio events
   - Reconnect on disconnection (with exponential backoff)

2. **Real-time Transcription Display**
   - Scrollable text area showing live transcriptions
   - Auto-scroll to latest utterance
   - Speaker color-coding (if speaker ID available)
   - Timestamp display (optional toggle)

3. **Haptic Feedback**
   - Generate vibration patterns based on event type and urgency
   - Different patterns for: speech, alarm, doorbell, knock, emergency
   - Directional vibration (if supported by device hardware)
   - User-configurable intensity and enable/disable per category

4. **Local Storage (SQLite)**
   - Save conversations with timestamps
   - Store utterances with speaker info
   - Store sound events
   - No ML processing, just data persistence

5. **Conversation Export**
   - Export to PDF (formatted with timestamps)
   - Export to DOCX (Microsoft Word)
   - Export to TXT (plain text)
   - Export to SRT (subtitle format)

6. **Settings & Configuration**
   - Flask API connection settings (IP, port)
   - Display settings (font size, theme, contrast)
   - Haptic settings (intensity, enable/disable patterns)
   - Notification preferences

#### Technical Stack

- **Flutter 3.16+** - Cross-platform framework
- **Provider** - State management
- **socket_io_client** - WebSocket client
- **sqflite** - SQLite database
- **shared_preferences** - Settings persistence
- **vibration** - Haptic feedback
- **pdf** / **printing** - PDF export
- **path_provider** - File system access

#### State Management

**AppConfig (ChangeNotifier):**
- API host/port settings
- Display preferences
- Haptic preferences
- Connection status

**SocketService:**
- WebSocket lifecycle management
- Event listening and parsing
- Reconnection logic

**FeedbackService:**
- Haptic pattern generation
- Vibration intensity control
- Per-event-type pattern mapping

#### UI Screens

```
Flutter App
├── Home / Transcription Screen
│   ├── Connection indicator (connected/disconnected)
│   ├── Live transcription area (scrollable)
│   ├── Sound event banner notifications
│   └── Settings button
├── Connection Settings Screen
│   ├── API host IP address input
│   ├── API port input
│   ├── Test connection button
│   └── Connection status indicator
├── Display Settings Screen
│   ├── Font size slider
│   ├── Theme selector
│   ├── Show timestamps toggle
│   └── High contrast mode toggle
├── Haptic Settings Screen
│   ├── Master enable toggle
│   ├── Global intensity slider
│   ├── Per-sound-type enable toggles
│   └── Pattern preview buttons
├── Conversation History Screen
│   ├── List of saved conversations
│   ├── Search and filter
│   └── Export button per conversation
└── Export Dialog
    ├── Format selection (PDF/DOCX/TXT/SRT)
    ├── Include options (timestamps, sound events)
    └── Share button
```

#### Haptic Pattern Encoding

| Event Type | Urgency | Vibration Pattern | Duration |
|------------|---------|-------------------|----------|
| `speech` | normal | Single short pulse | 100ms |
| `alarm` | high | Triple rapid pulse (200-100-200-100-200) | 800ms, repeat |
| `doorbell` | normal | Double medium pulse (200-300-200) | 700ms |
| `knock` | normal | Double short pulse (150-200-150) | 500ms |
| `emergency` | high | Continuous strong pulse | Until acknowledged |
| `background_noise` | low | No vibration (visual only) | - |

#### Performance Targets

| Metric | Target |
|--------|--------|
| WebSocket Connection Time | <2 seconds |
| Event Display Latency | <50ms after receiving |
| Haptic Response Time | <20ms after event |
| Database Write (utterance) | <10ms |
| UI Frame Rate | 60 fps (16ms per frame) |
| Memory Usage | <150MB |
| Battery Drain | <5% per hour (idle listening) |

#### Known Limitations (Current Implementation)

- Default API host hardcoded to `192.168.1.100:5000` (should auto-discover)
- No authentication for WebSocket connection
- No end-to-end encryption (local WiFi only)
- Single conversation per session (no multi-session management)

---

## 4. System Objectives

### 4.1 Functional Objectives

| Objective | Target | Component Responsible |
|-----------|--------|----------------------|
| **Speech Transcription Accuracy** | ≥90% word accuracy | Python Listener (Vosk) |
| **Transcription Latency** | <500ms utterance-to-display | Python Listener + Flask + Flutter |
| **Sound Recognition Accuracy** | ≥85% classification | Python Listener (scikit-learn) |
| **Haptic Pattern Discrimination** | ≥85% user recognition | Flutter (haptic patterns) |
| **Multi-Client Support** | 10+ simultaneous viewers | Flask API (WebSocket) |
| **Offline Operation** | 100% local WiFi, no internet | All components |
| **Event History** | Last 100 events queryable | Flask API (buffer) |
| **Conversation Export** | PDF, DOCX, TXT, SRT | Flutter (local export) |

### 4.2 Non-Functional Objectives

- **Reliability:** 99% uptime for Flask API (continuous operation)
- **Scalability:** Support 10+ mobile clients without degradation
- **Privacy:** No data leaves local network (offline-first)
- **Accessibility:** WCAG 2.1 Level AA compliance in Flutter UI
- **Ease of Setup:** One-command deployment (`./setup.sh`)
- **Hardware Requirements:** Run on Raspberry Pi 4 (4GB RAM minimum)

---

## 5. Deployment Architecture

### 5.1 Physical Deployment Options

**Option A: Raspberry Pi (Classroom/Home)**
```
┌─────────────────────────────────────┐
│      Raspberry Pi 4 (4GB RAM)       │
│                                     │
│  ├─ Python Listener (background)   │
│  ├─ Flask API (port 5000)          │
│  └─ USB Microphone                 │
└──────────┬──────────────────────────┘
           │ Local WiFi Network
           ▼
    ┌──────────────────┐
    │  Mobile Devices  │
    │  (Flutter Apps)  │
    └──────────────────┘
```

**Option B: Dedicated Server (Office/Institution)**
```
┌─────────────────────────────────────┐
│    Local Server / Desktop PC        │
│                                     │
│  ├─ Python Listener (background)   │
│  ├─ Flask API (port 5000)          │
│  └─ Professional Microphone         │
└──────────┬──────────────────────────┘
           │ Organization WiFi
           ▼
    ┌──────────────────┐
    │  Multiple Mobile │
    │  Devices (10+)   │
    └──────────────────┘
```

**Option C: Laptop (Personal Use)**
```
┌─────────────────────────────────────┐
│         User's Laptop               │
│                                     │
│  ├─ Python Listener (foreground)   │
│  ├─ Flask API (localhost:5000)     │
│  └─ Built-in Microphone             │
└──────────┬──────────────────────────┘
           │ Laptop Hotspot / Home WiFi
           ▼
    ┌──────────────────┐
    │   User's Phone   │
    │  (Flutter App)   │
    └──────────────────┘
```

### 5.2 Network Configuration

**Local WiFi Requirements:**
- All components on same subnet (e.g., 192.168.1.x)
- No internet required (completely offline)
- Flask API accessible via local IP (e.g., `http://192.168.1.100:5000`)
- WebSocket port 5000 open on server firewall

**IP Address Configuration:**
- Server: Static IP recommended (e.g., 192.168.1.100)
- Mobile clients: DHCP (dynamic) acceptable
- Mobile apps configured with server IP address

**Firewall Rules (Server):**
- Allow incoming TCP 5000 (HTTP + WebSocket)
- No other ports required

---

## 6. Data Flow Diagrams

### 6.1 Context Diagram (Level 0)

```
┌─────────────────┐
│ Hearing-Impaired│──── Speaks into ────────┐
│      User       │     Microphone           │
└─────────────────┘                          │
                                             │
┌─────────────────┐                          │
│   Microphone    │──── Audio Stream ────────┤
│   Hardware      │                          │
└─────────────────┘                          │
                                        ┌────▼─────┐
┌─────────────────┐                     │          │
│  Mobile Device  │◄── WebSocket ───────┤ Sound    │
│  (Viewing/      │    Events           │ Bridge   │
│   Haptics)      │                     │ AI System│
└─────────────────┘                     │   (0)    │
                                        │          │
┌─────────────────┐                     │          │
│  Local WiFi     │◄── Uses ────────────┤          │
│  Network        │                     └──────────┘
└─────────────────┘
```

### 6.2 Level 1 Data Flow Diagram

```
                    ┌───────────────┐
                    │  Microphone   │
                    │   Hardware    │
                    └───────┬───────┘
                            │ Audio Stream
                            ▼
                    ┌───────────────┐
                    │               │
                    │ 1.0 Capture & │
                    │ Process Audio │
                    │ (Python)      │
                    │               │
                    └───┬───────┬───┘
                        │       │
             ASR Result │       │ Sound Detection
                        │       │
                        ▼       ▼
                    ┌───────────────┐
                    │               │
                    │ 2.0 Coordinate│
                    │ & Broadcast   │
                    │ Events (Flask)│
                    │               │
                    └───────┬───────┘
                            │ WebSocket Events
                            ▼
    ┌───────────────────────┴──────────────────────┐
    │                                               │
    ▼                                               ▼
┌───────────┐                                  ┌────────────┐
│           │                                  │            │
│ 3.0 Display│                                 │ 4.0 Generate│
│ & Store   │                                  │   Haptic   │
│ (Flutter) │                                  │  Feedback  │
│           │                                  │  (Flutter) │
└───┬───────┘                                  └────────────┘
    │
    │ Conversation Data
    ▼
┌─────────────────┐
│  D1 SQLite DB   │
│  (Local Mobile) │
│  - Conversations│
│  - Utterances   │
│  - Sound Events │
└─────────────────┘
```

### 6.3 Level 2 - Process 1.0 (Capture & Process Audio)

```
From Microphone
      │
      │ Raw Audio (16kHz)
      ▼
┌──────────────────┐
│  1.1 Capture     │
│  Audio Stream    │
│  (PyAudio)       │
└────┬─────────────┘
     │ Audio Buffer
     ▼
┌──────────────────┐
│  1.2 Apply VAD   │
│  (Threshold +    │
│   Cooldown)      │
└────┬─────────────┘
     │ Speech Segments
     ▼
┌──────────────────┐        ┌─────────────────┐
│  1.3 Transcribe  │───────►│  Vosk ASR Model │
│  Speech (Vosk)   │ Use    │  (Offline)      │
└────┬─────────────┘        └─────────────────┘
     │ Transcribed Text
     ▼
┌──────────────────┐        ┌─────────────────┐
│  1.4 Classify    │───────►│ RandomForest    │
│  Environmental   │ Use    │ Sound Classifier│
│  Sounds          │        │ (scikit-learn)  │
└────┬─────────────┘        └─────────────────┘
     │ Sound Type + Confidence
     ▼
┌──────────────────┐
│  1.5 Generate    │────────► To Flask API
│  Audio Event JSON│          (HTTP POST)
└──────────────────┘
```

---

## 7. Success Metrics

### 7.1 Technical Metrics

- [ ] ASR accuracy ≥90% on test set
- [ ] Sound classification ≥85% on labeled dataset
- [ ] End-to-end latency <650ms (speech → display)
- [ ] Flask API uptime ≥99% (24/7 operation)
- [ ] Support 10+ concurrent mobile clients
- [ ] Battery drain <5% per hour (mobile app idle)

### 7.2 User Metrics

- [ ] Haptic pattern recognition ≥85% (user study)
- [ ] Task completion rate ≥90% (UAT)
- [ ] User satisfaction rating ≥4/5
- [ ] Setup time <30 minutes (non-technical users)
- [ ] Mobile app crashes <1% of sessions

---

**Document Version:** 2.0  
**Last Updated:** 2025-05-04  
**Architecture:** Distributed (Python + Flask + Flutter)  
**Maintained By:** SoundBridge AI Development Team

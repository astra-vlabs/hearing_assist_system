# Hearing Assistance System Architecture

## System Overview

This system is designed to help hearing-impaired individuals, particularly students, detect critical auditory cues in real-time. The architecture consists of three main components that work together to provide a seamless experience:

1. **Python Listener (PC-based)**: Captures and processes audio input
2. **Flask API (Local Server)**: Acts as a communication bridge
3. **Flutter Mobile App**: Provides user interface and feedback mechanisms

## Component Details and Data Flow

### 1. Python Listener
- **Location**: Runs on a PC or Raspberry Pi in the classroom/lecture hall
- **Primary Functions**:
  - Continuous audio capture from the environment
  - Sound classification (speech, alarms, knocks, etc.)
  - Speech-to-text conversion using offline models
  - Sound urgency determination
- **Technical Implementation**:
  - Uses PyAudio for audio capture
  - Implements offline speech recognition with Vosk
  - Uses simple machine learning for sound classification
  - Communicates with Flask API via HTTP requests on local network

### 2. Flask API
- **Location**: Runs on the same PC as the Python Listener or a separate device on the local network
- **Primary Functions**:
  - Receives processed audio data from Python Listener
  - Broadcasts data to connected mobile devices
  - Maintains connection with multiple clients
  - Stores recent transcriptions temporarily
- **Technical Implementation**:
  - RESTful API endpoints for receiving data
  - WebSocket for real-time data broadcasting
  - Local network operation (no internet required)
  - Simple authentication for device pairing

### 3. Flutter Mobile App
- **Location**: User's mobile device
- **Primary Functions**:
  - Connects to Flask API over local WiFi
  - Displays real-time transcriptions
  - Provides haptic feedback (vibrations)
  - Visual alerts through LED notifications
  - Customization options for alerts and display
- **Technical Implementation**:
  - HTTP and WebSocket clients for API communication
  - Local storage for settings and preferences
  - Vibration pattern generation based on sound type
  - Text display with customizable formatting

## Data Format and Communication

### Audio Event JSON Format
```json
{
  "event_id": "unique_identifier",
  "timestamp": "2025-05-19T06:51:45",
  "type": "speech|alarm|knock|other",
  "message": "Transcribed text or sound description",
  "urgency": "high|normal|low",
  "confidence": 0.95
}
```

### Communication Flow
1. Python Listener captures and processes audio
2. Processed data is sent to Flask API via HTTP POST
3. Flask API broadcasts to all connected Flutter clients via WebSockets
4. Flutter app receives data and provides appropriate feedback

## Offline Capabilities

### Network Requirements
- All components operate on a local WiFi network
- No internet connection required for core functionality
- Devices must be on the same subnet for discovery

### Offline Speech Recognition
- Uses Vosk for offline speech-to-text conversion
- Pre-downloaded language models stored locally
- Optimized for classroom vocabulary

### Local Data Storage
- Recent transcriptions cached on mobile device
- User preferences stored locally
- No cloud dependencies

## System Robustness Features

### Connection Management
- Automatic reconnection if connection drops
- Buffering of messages during connection interruptions
- Device pairing through QR codes

### Performance Considerations
- Optimized audio processing to reduce latency
- Prioritization of critical sounds
- Battery optimization for mobile devices

### Error Handling
- Graceful degradation when components fail
- Clear user feedback for system status
- Logging for troubleshooting

## Deployment Architecture

```
[Classroom Environment]
    |
    v
[Python Listener (PC)] <---Local Network---> [Flutter Mobile App]
    |                                              ^
    v                                              |
[Flask API Server] -------------------------------+
```

This architecture ensures all components can function in an offline environment while maintaining robust communication between the listener system and the mobile device.

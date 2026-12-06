# Flutter App Structure for Hearing Assistance System

This directory contains the Flutter mobile application for the Hearing Assistance System.

## Project Structure

```
flutter_app/
├── lib/
│   ├── main.dart                 # App entry point
│   ├── config/                   # Configuration files
│   │   └── app_config.dart       # App configuration
│   ├── models/                   # Data models
│   │   └── audio_event.dart      # Audio event model
│   ├── screens/                  # App screens
│   │   ├── home_screen.dart      # Main screen
│   │   ├── settings_screen.dart  # Settings screen
│   │   └── connection_screen.dart # Connection setup screen
│   ├── services/                 # Services
│   │   ├── api_service.dart      # API communication service
│   │   ├── socket_service.dart   # WebSocket service
│   │   └── feedback_service.dart # Haptic and visual feedback service
│   ├── utils/                    # Utility functions
│   │   └── network_utils.dart    # Network utilities
│   └── widgets/                  # Reusable widgets
│       ├── transcription_view.dart # Live transcription display
│       └── alert_indicator.dart  # Visual alert indicator
└── pubspec.yaml                  # Flutter dependencies
```

## Key Features

1. **Real-time Transcription Display**
   - Shows live transcription of speech
   - Customizable text size and contrast

2. **Multi-sensory Alerts**
   - Vibration patterns for different sound types
   - Visual LED indicators for different alert levels
   - Color-coded urgency levels

3. **Offline Operation**
   - Works on local WiFi without internet
   - Stores recent transcriptions locally
   - Automatic reconnection if connection drops

4. **Customization Options**
   - Adjust vibration intensity
   - Configure LED colors and patterns
   - Set priority for different sound types

## Implementation Notes

- Uses WebSockets for real-time communication
- Implements haptic feedback via Flutter's HapticFeedback
- Uses local storage for settings persistence
- Supports both light and dark themes

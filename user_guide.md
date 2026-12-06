# Hearing Assistance System - User Guide

## System Overview

The Hearing Assistance System is designed to help hearing-impaired individuals detect critical auditory cues in real-time. The system consists of three main components:

1. **Python Listener**: Captures and processes audio from the environment
2. **Flask API**: Acts as a communication bridge between components
3. **Flutter Mobile App**: Provides user interface and multisensory feedback

## Installation and Setup

### Prerequisites

- PC or Raspberry Pi with microphone for the Python Listener
- Mobile device for the Flutter app
- Local WiFi network (no internet required)
- Python 3.7+ installed on the PC/Raspberry Pi
- Flutter development environment (for building the app)

### Setup Instructions

1. Clone or extract the project files to your desired location
2. Run the setup script to prepare the environment:
   ```
   chmod +x setup.sh
   ./setup.sh
   ```
3. The setup script will:
   - Create necessary directories
   - Set up Python virtual environments
   - Install required dependencies
   - Download the Vosk speech recognition model

## Running the System

### 1. Start the Flask API Server

```bash
cd flask_api
source venv/bin/activate
python app.py
```

The API server will start on port 5000 by default. Note the IP address of your machine, as you'll need it for the Flutter app.

### 2. Start the Python Listener

```bash
cd python_listener
source venv/bin/activate
python audio_listener.py
```

The listener will display available audio input devices. You can select the appropriate device by modifying the `device_index` in the configuration.

### 3. Configure and Run the Flutter App

1. Build and install the Flutter app on your mobile device
2. Open the app and go to Connection Settings
3. Enter the IP address of your PC/Raspberry Pi and port 5000
4. Test the connection
5. Once connected, the app will start receiving audio events

## System Features

### Python Listener

- Captures audio from the environment
- Classifies sounds into categories (speech, alarm, knock, other)
- Performs offline speech-to-text conversion
- Sends processed data to the Flask API

### Flask API

- Receives audio events from the Python Listener
- Broadcasts events to connected Flutter apps in real-time
- Stores recent events for retrieval
- Operates entirely on the local network (no internet required)

### Flutter Mobile App

- Displays real-time transcriptions of speech
- Provides visual alerts for different sound types
- Delivers haptic feedback through vibration patterns
- Offers customization options for feedback and display

## Customization Options

The Flutter app provides several customization options:

- **Feedback Settings**: Control vibration intensity and haptic feedback
- **Visual Settings**: Adjust text size, enable dark mode, and high contrast
- **Alert Types**: Choose which sound types trigger alerts

## Troubleshooting

### Connection Issues

- Ensure all devices are on the same local network
- Check that the IP address and port are correct in the Flutter app
- Verify that no firewall is blocking the connection

### Audio Detection Issues

- Check that the correct audio input device is selected
- Adjust the sound threshold in the Python listener if needed
- Ensure the microphone is positioned appropriately

### Flutter App Issues

- Restart the app if it becomes unresponsive
- Check connection settings if events are not being received
- Ensure vibration is enabled on your device for haptic feedback

## Extending the System

The system is designed to be modular and extensible:

- **Python Listener**: Add new sound classification models or improve speech recognition
- **Flask API**: Add new endpoints or data storage capabilities
- **Flutter App**: Enhance the UI or add new feedback mechanisms

## Offline Operation

All components are designed to work offline on a local network:

- Speech recognition uses the Vosk offline model
- Communication happens over local WiFi
- No cloud services or internet connection required

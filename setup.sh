#!/bin/bash

# Setup script for Hearing Assistance System
# Vosk model must already be present at ./vosk-model-en-us-0.22 — it is NOT downloaded here.

set -e

echo "Setting up Hearing Assistance System..."

# Verify Vosk model is present
MODEL_PATH="./vosk-model-en-us-0.22"
if [ ! -d "$MODEL_PATH" ]; then
    echo ""
    echo "ERROR: Vosk model not found at $MODEL_PATH"
    echo "Download it from https://alphacephei.com/vosk/models and extract it to the project root."
    echo "Expected path: $MODEL_PATH"
    echo ""
    exit 1
fi
echo "Vosk model found at $MODEL_PATH"

# Create required directories
mkdir -p flask_api/data
mkdir -p flutter_app/assets/images
mkdir -p flutter_app/assets/sounds

# Setup Python listener virtual environment
echo ""
echo "Setting up Python listener..."
cd python_listener
python3 -m venv venv
source venv/bin/activate
pip install --upgrade pip -q
pip install -r requirements.txt
deactivate
cd ..

# Setup Flask API virtual environment
echo ""
echo "Setting up Flask API..."
cd flask_api
python3 -m venv venv
source venv/bin/activate
pip install --upgrade pip -q
pip install -r requirements.txt
deactivate
cd ..

echo ""
echo "Setup complete!"
echo ""
echo "To start the system:"
echo ""
echo "  1. Start the Flask API (in one terminal):"
echo "     cd flask_api && source venv/bin/activate && python app.py"
echo ""
echo "  2. Start the Python Listener (in another terminal):"
echo "     cd python_listener && source venv/bin/activate && python audio_listener.py"
echo ""
echo "  3. Build and run the Flutter app:"
echo "     cd flutter_app && flutter pub get && flutter run"
echo ""
echo "Note: Update the server IP in the Flutter app's Connection Settings to match your PC's IP address."

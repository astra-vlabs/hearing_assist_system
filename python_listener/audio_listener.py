#!/usr/bin/env python3
"""
Audio Listener for SoundBridge AI
Captures audio, classifies sounds, and performs offline speech recognition via Vosk.

Usage:
    python audio_listener.py                  # default microphone
    python audio_listener.py --device 15      # specific device index
    python audio_listener.py --threshold 0.02 # adjust volume sensitivity
    python audio_listener.py --debug          # show live audio levels
"""

import argparse
import json
import os
import sys
import time

import numpy as np
import pyaudio
import requests
from vosk import KaldiRecognizer, Model

from sound_classifier import SoundClassifier

# Model is at the project root — one level up from this file
DEFAULT_MODEL_PATH = os.path.join(os.path.dirname(__file__), "..", "vosk-model-en-us-0.22")

DEFAULT_CONFIG = {
    "sample_rate": 16000,
    "channels": 1,
    "chunk_size": 4096,           # larger chunk = more audio context per Vosk call
    "api_url": "http://localhost:5000/api/audio_event",
    "model_path": DEFAULT_MODEL_PATH,
    "sound_threshold": 0.02,      # lowered from 0.1 — works for quiet laptop mics
    "event_cooldown": 0.5,
    "device_index": None,
    "debug": False,
}

URGENCY_MAP = {
    "alarm": "high",
    "emergency": "high",
    "doorbell": "normal",
    "knock": "normal",
    "speech": "normal",
    "background_noise": "low",
    "other": "normal",
}


class AudioListener:

    @staticmethod
    def _resolve_model_path(path: str) -> str:
        """Find the actual Vosk model directory, handling double-nested extraction."""
        if not os.path.exists(path):
            raise FileNotFoundError(
                f"Vosk model directory not found at {path}\n"
                "Download from https://alphacephei.com/vosk/models and extract to the project root."
            )
        marker_dirs = {"am", "conf", "graph", "ivector"}
        contents = set(os.listdir(path))
        if contents & marker_dirs:
            return path
        subdirs = [d for d in contents if os.path.isdir(os.path.join(path, d))]
        for sub in subdirs:
            candidate = os.path.join(path, sub)
            if set(os.listdir(candidate)) & marker_dirs:
                print(f"Note: model found inside nested folder '{sub}' — using {candidate}")
                return candidate
        raise FileNotFoundError(
            f"No Vosk model files found in {path} or its immediate subdirectories.\n"
            "Ensure the model was extracted correctly from the downloaded zip."
        )

    def __init__(self, config=None):
        self.config = dict(DEFAULT_CONFIG)
        if config:
            self.config.update(config)

        model_path = self._resolve_model_path(os.path.abspath(self.config["model_path"]))

        print(f"Loading Vosk model from {model_path} ...")
        try:
            self.model = Model(model_path)
        except Exception as exc:
            # Vosk reports every load failure, including out-of-memory, the same way
            raise RuntimeError(
                "Vosk could not load the speech model. The usual cause is too little free "
                "memory: vosk-model-en-us-0.22 needs about 7.5 GB while loading and 5.3 GB "
                "once running. Close other programs and try again. A damaged or incomplete "
                "model download fails the same way."
            ) from exc
        self.recognizer = KaldiRecognizer(self.model, self.config["sample_rate"])
        self.recognizer.SetWords(True)  # include word-level timing in results

        self.audio = pyaudio.PyAudio()
        self.sound_classifier = SoundClassifier()

        self.is_running = False
        self.stream = None
        self.last_event_time = 0

        print("AudioListener initialised.")

    def start(self):
        if self.is_running:
            print("Already running.")
            return

        device_index = self.config["device_index"]
        sample_rate = self.config["sample_rate"]

        # Verify the chosen device supports the requested sample rate
        if device_index is not None:
            info = self.audio.get_device_info_by_index(device_index)
            native_rate = int(info["defaultSampleRate"])
            if native_rate != sample_rate:
                print(f"Warning: device [{device_index}] native rate is {native_rate} Hz; "
                      f"requesting {sample_rate} Hz (OS will resample).")

        try:
            self.stream = self.audio.open(
                format=pyaudio.paInt16,
                channels=self.config["channels"],
                rate=sample_rate,
                input=True,
                frames_per_buffer=self.config["chunk_size"],
                input_device_index=device_index,
            )
        except OSError as exc:
            print(f"\nFailed to open audio stream: {exc}")
            print("Try a different --device index from the list above.")
            sys.exit(1)

        self.is_running = True
        threshold = self.config["sound_threshold"]
        debug = self.config["debug"]
        print(f"Audio capture started (threshold={threshold}, debug={debug}) — press Ctrl+C to stop.\n")

        # start.bat waits for this file before starting the memory-hungry app build
        ready_file = os.environ.get("SB_LISTENER_READY_FILE")
        if ready_file:
            with open(ready_file, "w") as f:
                f.write(str(os.getpid()))

        try:
            self._process_loop()
        except KeyboardInterrupt:
            print("\nStopped by user.")
        finally:
            self.stop()

    def stop(self):
        if not self.is_running:
            return
        self.is_running = False
        if self.stream:
            self.stream.stop_stream()
            self.stream.close()
            self.stream = None
        self.audio.terminate()
        print("Audio capture stopped.")

    def _process_loop(self):
        cooldown = self.config["event_cooldown"]
        threshold = self.config["sound_threshold"]
        debug = self.config["debug"]
        bar_chars = 30
        # How many seconds of growing partial text before we flush it as a speech event
        PARTIAL_FLUSH_SECS = 4.0

        partial_started_at: float | None = None  # when the current partial began
        last_partial_text = ""

        while self.is_running:
            data = self.stream.read(self.config["chunk_size"], exception_on_overflow=False)
            audio_data = np.frombuffer(data, dtype=np.int16)
            level = float(np.abs(audio_data).mean() / 32768.0)

            # CRITICAL: feed every chunk to Vosk — skipping any chunk breaks ASR continuity
            has_final = self.recognizer.AcceptWaveform(data)

            if debug:
                filled = int(level / max(threshold, 0.001) * bar_chars)
                bar = "█" * min(filled, bar_chars) + "░" * (bar_chars - min(filled, bar_chars))
                marker = "▶" if level >= threshold else " "
                print(f"\r{marker} [{bar}] {level:.4f}", end="", flush=True)

            if level < threshold:
                continue

            now = time.time()
            message = ""

            if has_final:
                result = json.loads(self.recognizer.Result())
                text = result.get("text", "").strip()
                if text:
                    message = text
                    if debug:
                        print(f"\n[Vosk final] {text}")
                # Reset partial tracking
                partial_started_at = None
                last_partial_text = ""
            else:
                # Get current partial result — this is Vosk's best guess so far
                partial = json.loads(self.recognizer.PartialResult())
                partial_text = partial.get("partial", "").strip()

                if partial_text:
                    if debug and partial_text != last_partial_text:
                        print(f"\n[Vosk partial] {partial_text}")
                    if partial_started_at is None:
                        partial_started_at = now
                    last_partial_text = partial_text

                    # Flush partial as a speech event if it's been building too long
                    # (handles continuous speech without natural pauses)
                    if now - partial_started_at >= PARTIAL_FLUSH_SECS:
                        message = partial_text
                        partial_started_at = now  # reset timer, keep accumulating
                        if debug:
                            print(f"\n[Vosk flush] {partial_text}")
                else:
                    partial_started_at = None
                    last_partial_text = ""

            # --- Speech detection: trust Vosk over the dummy classifier ---
            vosk_active = bool(last_partial_text)  # Vosk is mid-utterance

            if message:
                # Final or flushed partial — send as speech
                sound_type, confidence = "speech", 0.9
            elif vosk_active:
                # Vosk is building speech — suppress any non-speech classifier verdict
                continue
            else:
                # No Vosk activity — use classifier for environmental sounds
                sound_type, confidence = self.sound_classifier.classify(audio_data)
                # Don't emit background_noise events — they're just noise
                if sound_type == "background_noise":
                    continue

            # Cooldown
            if now - self.last_event_time < cooldown:
                continue

            self.last_event_time = now
            self._send_event(sound_type, message, confidence)

    def _send_event(self, sound_type, message, confidence):
        urgency = URGENCY_MAP.get(sound_type, "normal")
        event = {
            "event_id": f"{int(time.time() * 1000)}_{sound_type}",
            "timestamp": time.strftime("%Y-%m-%dT%H:%M:%S"),
            "type": sound_type,
            "message": message if sound_type == "speech" else f"Detected: {sound_type}",
            "urgency": urgency,
            "confidence": round(float(confidence), 3),
        }
        print(f"\n[{event['timestamp']}] {sound_type.upper()} ({urgency}) — {event['message'][:60]}")
        try:
            resp = requests.post(self.config["api_url"], json=event, timeout=2)
            if resp.status_code != 200:
                print(f"  API error {resp.status_code}: {resp.text[:80]}")
        except requests.exceptions.RequestException as exc:
            print(f"  Failed to send event: {exc}")


def list_audio_devices():
    p = pyaudio.PyAudio()
    devices = {}
    for i in range(p.get_device_count()):
        info = p.get_device_info_by_index(i)
        if info.get("maxInputChannels", 0) > 0:
            devices[i] = {
                "name": info["name"],
                "channels": int(info["maxInputChannels"]),
                "sample_rate": int(info["defaultSampleRate"]),
            }
    p.terminate()
    return devices


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="SoundBridge AI Audio Listener")
    parser.add_argument("--device", type=int, default=None,
                        help="Microphone device index (run without args to list devices)")
    parser.add_argument("--threshold", type=float, default=DEFAULT_CONFIG["sound_threshold"],
                        help=f"Amplitude threshold 0–1 (default {DEFAULT_CONFIG['sound_threshold']})")
    parser.add_argument("--api", type=str, default=DEFAULT_CONFIG["api_url"],
                        help="Flask API URL")
    parser.add_argument("--debug", action="store_true",
                        help="Show live audio level bar and Vosk partial results")
    args = parser.parse_args()

    devices = list_audio_devices()
    print("Available audio input devices:")
    for idx, dev in devices.items():
        native_note = " ← native 16 kHz" if dev["sample_rate"] == 16000 else ""
        print(f"  [{idx}] {dev['name']}  ({dev['channels']}ch, {dev['sample_rate']} Hz){native_note}")
    print()

    if args.device is not None and args.device not in devices:
        print(f"Error: device {args.device} is not a valid input device.")
        sys.exit(1)

    config = {
        "device_index": args.device,
        "sound_threshold": args.threshold,
        "api_url": args.api,
        "debug": args.debug,
    }

    try:
        listener = AudioListener(config)
        listener.start()
    except FileNotFoundError as exc:
        print(f"\nSetup error: {exc}")
        sys.exit(1)
    except Exception as exc:
        print(f"\nUnexpected error: {exc}")
        raise

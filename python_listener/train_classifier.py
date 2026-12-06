#!/usr/bin/env python3
"""
Train the SoundBridge AI sound classifier from real audio samples.

Usage (from python_listener/ with venv active):
    python train_classifier.py

Reads MP3 files from sounds/<category>/ subdirectories, extracts librosa
features, trains a RandomForest, and writes the model to models/.
"""

import os
import sys
import numpy as np
import joblib
import librosa
from sklearn.ensemble import RandomForestClassifier
from sklearn.preprocessing import StandardScaler
from sklearn.model_selection import StratifiedKFold, cross_val_score
from sklearn.metrics import classification_report

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------

SOUNDS_DIR = os.path.join(os.path.dirname(__file__), "sounds")
MODELS_DIR = os.path.join(os.path.dirname(__file__), "models")

SAMPLE_RATE = 16_000          # Hz — must match Vosk and audio_listener.py
WINDOW_SECS = 1.0             # seconds per training window
HOP_SECS = 0.5                # step between windows (50 % overlap)
WINDOW_SAMPLES = int(WINDOW_SECS * SAMPLE_RATE)
HOP_SAMPLES = int(HOP_SECS * SAMPLE_RATE)

# Folder name → SOUND_TYPES label
CATEGORY_MAP = {
    "alarms":         "alarm",
    "baby-crying":    "other",
    "doorbell":       "doorbell",
    "glass-breaking": "emergency",
    "knocks-on-door": "knock",
}

N_MFCC = 40


# ---------------------------------------------------------------------------
# Feature extraction  (identical to SoundClassifier._extract_features)
# ---------------------------------------------------------------------------

def extract_features(audio_int16: np.ndarray) -> np.ndarray:
    """Return an 88-element feature vector from a 16 kHz mono int16 array."""
    y = audio_int16.astype(np.float32) / 32768.0

    mfccs    = librosa.feature.mfcc(y=y, sr=SAMPLE_RATE, n_mfcc=N_MFCC)   # (40, T)
    centroid = librosa.feature.spectral_centroid(y=y, sr=SAMPLE_RATE)      # (1, T)
    rolloff  = librosa.feature.spectral_rolloff(y=y, sr=SAMPLE_RATE, roll_percent=0.85)
    zcr      = librosa.feature.zero_crossing_rate(y)                        # (1, T)
    rms      = librosa.feature.rms(y=y)                                     # (1, T)

    def _ms(x):
        return np.array([x.mean(axis=1), x.std(axis=1)]).flatten()

    features = np.concatenate([
        _ms(mfccs),           # 80
        _ms(centroid),        #  2
        _ms(rolloff),         #  2
        _ms(zcr),             #  2
        _ms(rms),             #  2
    ])
    return features  # shape (88,)


# ---------------------------------------------------------------------------
# Data loading
# ---------------------------------------------------------------------------

def load_mp3_as_mono16k(path: str) -> np.ndarray:
    """Load an audio file and return a 16 kHz mono int16 numpy array.
    Uses librosa.load() which on Windows uses the built-in Media Foundation
    MP3 decoder via audioread — no ffmpeg required.
    """
    # librosa returns float32 in [-1.0, 1.0] at the requested sample rate
    y, _ = librosa.load(path, sr=SAMPLE_RATE, mono=True)
    return (y * 32767).astype(np.int16)


def make_windows(audio: np.ndarray):
    """Slice audio into overlapping 1-second windows; skip windows that are too quiet."""
    MIN_LEVEL = 0.005  # normalised amplitude floor — skip silence
    windows = []
    start = 0
    while start + WINDOW_SAMPLES <= len(audio):
        w = audio[start:start + WINDOW_SAMPLES]
        level = np.abs(w).mean() / 32768.0
        if level >= MIN_LEVEL:
            windows.append(w)
        start += HOP_SAMPLES
    return windows


def build_dataset():
    X, y = [], []
    label_counts = {}

    for folder, label in CATEGORY_MAP.items():
        folder_path = os.path.join(SOUNDS_DIR, folder)
        if not os.path.isdir(folder_path):
            print(f"  WARNING: {folder_path} not found — skipping")
            continue

        mp3_files = [f for f in os.listdir(folder_path) if f.lower().endswith(".mp3")]
        if not mp3_files:
            print(f"  WARNING: no MP3 files in {folder_path} — skipping")
            continue

        n_windows = 0
        for fname in mp3_files:
            fpath = os.path.join(folder_path, fname)
            try:
                audio = load_mp3_as_mono16k(fpath)
                windows = make_windows(audio)
                for w in windows:
                    X.append(extract_features(w))
                    y.append(label)
                n_windows += len(windows)
                print(f"    {fname}: {len(windows)} windows")
            except Exception as exc:
                print(f"    ERROR loading {fname}: {exc}")

        label_counts[label] = n_windows
        print(f"  [{label}] total windows: {n_windows}\n")

    return np.array(X), np.array(y), label_counts


# ---------------------------------------------------------------------------
# Training
# ---------------------------------------------------------------------------

def train():
    print("=" * 60)
    print("SoundBridge AI — Sound Classifier Training")
    print("=" * 60)
    print(f"\nSounds directory : {SOUNDS_DIR}")
    print(f"Models directory : {MODELS_DIR}")
    print(f"Sample rate      : {SAMPLE_RATE} Hz")
    print(f"Window size      : {WINDOW_SECS}s ({WINDOW_SAMPLES} samples)")
    print(f"Hop size         : {HOP_SECS}s ({HOP_SAMPLES} samples)\n")

    print("Loading audio files...\n")
    X, y, label_counts = build_dataset()

    if len(X) == 0:
        print("ERROR: No training samples found. Check that sounds/ subdirectories exist.")
        sys.exit(1)

    print(f"\nDataset summary: {len(X)} windows across {len(label_counts)} classes")
    for label, count in sorted(label_counts.items()):
        print(f"  {label:20s}: {count} windows")

    # Fit scaler
    scaler = StandardScaler()
    X_scaled = scaler.fit_transform(X)

    # Cross-validation
    print("\nRunning 5-fold cross-validation...")
    clf_cv = RandomForestClassifier(
        n_estimators=200, class_weight="balanced", random_state=42, n_jobs=-1
    )
    labels_sorted = sorted(set(y))
    cv = StratifiedKFold(n_splits=min(5, min(label_counts.values())), shuffle=True, random_state=42)
    scores = cross_val_score(clf_cv, X_scaled, y, cv=cv, scoring="accuracy")
    print(f"  CV accuracy: {scores.mean():.1%} ± {scores.std():.1%}")

    # Final model on all data
    print("\nTraining final model on full dataset...")
    clf = RandomForestClassifier(
        n_estimators=200, class_weight="balanced", random_state=42, n_jobs=-1
    )
    clf.fit(X_scaled, y)

    # Per-class report on training set (for reference)
    y_pred = clf.predict(X_scaled)
    print("\nPer-class report (training set):")
    print(classification_report(y, y_pred, target_names=labels_sorted))

    # Save
    os.makedirs(MODELS_DIR, exist_ok=True)
    clf_path = os.path.join(MODELS_DIR, "sound_classifier.joblib")
    scaler_path = os.path.join(MODELS_DIR, "sound_scaler.joblib")
    joblib.dump(clf, clf_path)
    joblib.dump(scaler, scaler_path)

    print(f"Model saved  → {clf_path}")
    print(f"Scaler saved → {scaler_path}")
    print("\nTraining complete. Restart audio_listener.py to load the new model.")


if __name__ == "__main__":
    train()

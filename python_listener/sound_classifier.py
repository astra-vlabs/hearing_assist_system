#!/usr/bin/env python3
"""
Sound Classifier for SoundBridge AI
Classifies audio into event types using a RandomForest trained on real samples.

Feature extraction uses librosa (88 features: MFCCs + spectral + ZCR + RMS).
Train with: python train_classifier.py
"""

import os
import numpy as np
import joblib
import librosa
from sklearn.ensemble import RandomForestClassifier
from sklearn.preprocessing import StandardScaler

SOUND_TYPES = ["speech", "alarm", "doorbell", "knock", "emergency", "background_noise", "other"]
MODELS_DIR = os.path.join(os.path.dirname(__file__), "models")

SAMPLE_RATE = 16_000
N_MFCC = 40


class SoundClassifier:
    def __init__(self, model_path=None):
        self.sound_types = SOUND_TYPES
        self.model: RandomForestClassifier | None = None
        self.scaler: StandardScaler | None = None

        load_dir = model_path if (model_path and os.path.exists(model_path)) else MODELS_DIR
        if os.path.exists(os.path.join(load_dir, "sound_classifier.joblib")):
            self._load_model(load_dir)
        else:
            print("WARNING: No trained model found — using dummy classifier. "
                  "Run train_classifier.py to train a real model.")
            self._create_dummy_model()

    # ------------------------------------------------------------------
    # Model management
    # ------------------------------------------------------------------

    def _create_dummy_model(self):
        self.model = RandomForestClassifier(n_estimators=10, random_state=42)
        self.scaler = StandardScaler()
        n_features = len(self._feature_names())
        np.random.seed(42)
        X = np.random.rand(500, n_features)
        y = np.random.randint(0, len(self.sound_types), size=500)
        self.scaler.fit(X)
        self.model.fit(self.scaler.transform(X), y)

    def _load_model(self, model_dir):
        try:
            self.model = joblib.load(os.path.join(model_dir, "sound_classifier.joblib"))
            self.scaler = joblib.load(os.path.join(model_dir, "sound_scaler.joblib"))
            print("Loaded sound classification model.")
        except Exception as exc:
            print(f"Could not load model from {model_dir}: {exc} — using dummy model.")
            self._create_dummy_model()

    # ------------------------------------------------------------------
    # Feature extraction  (must stay identical to train_classifier.py)
    # ------------------------------------------------------------------

    @staticmethod
    def _feature_names() -> list[str]:
        names = []
        for i in range(N_MFCC):
            names += [f"mfcc{i}_mean", f"mfcc{i}_std"]
        for feat in ("centroid", "rolloff", "zcr", "rms"):
            names += [f"{feat}_mean", f"{feat}_std"]
        return names  # 88 names

    def _extract_features(self, audio_data: np.ndarray) -> np.ndarray:
        """Extract 88-feature vector from a 16 kHz mono int16 array."""
        y = audio_data.astype(np.float32) / 32768.0

        mfccs    = librosa.feature.mfcc(y=y, sr=SAMPLE_RATE, n_mfcc=N_MFCC)
        centroid = librosa.feature.spectral_centroid(y=y, sr=SAMPLE_RATE)
        rolloff  = librosa.feature.spectral_rolloff(y=y, sr=SAMPLE_RATE, roll_percent=0.85)
        zcr      = librosa.feature.zero_crossing_rate(y)
        rms      = librosa.feature.rms(y=y)

        def _ms(x):
            return np.array([x.mean(axis=1), x.std(axis=1)]).flatten()

        return np.concatenate([_ms(mfccs), _ms(centroid), _ms(rolloff), _ms(zcr), _ms(rms)])

    # ------------------------------------------------------------------
    # Classification
    # ------------------------------------------------------------------

    def classify(self, audio_data: np.ndarray) -> tuple[str, float]:
        """Return (sound_type, confidence) for a chunk of 16 kHz mono int16 audio."""
        if self.model is None:
            return "other", 0.5

        features = self._extract_features(audio_data).reshape(1, -1)
        features_scaled = self.scaler.transform(features)
        probs = self.model.predict_proba(features_scaled)[0]

        # Map probabilities back to SOUND_TYPES order
        # (model.classes_ may not match SOUND_TYPES order)
        type_to_prob = dict(zip(self.model.classes_, probs))
        best_type = max(type_to_prob, key=type_to_prob.get)
        confidence = float(type_to_prob[best_type])

        return best_type, confidence

    # ------------------------------------------------------------------
    # Retraining API
    # ------------------------------------------------------------------

    def train(self, audio_samples: list[np.ndarray], labels: list[str]):
        """Retrain with additional labeled data. Prefer using train_classifier.py."""
        X = np.vstack([self._extract_features(s).reshape(1, -1) for s in audio_samples])
        X_scaled = self.scaler.fit_transform(X)
        y = np.array(labels)
        self.model.fit(X_scaled, y)

        os.makedirs(MODELS_DIR, exist_ok=True)
        joblib.dump(self.model, os.path.join(MODELS_DIR, "sound_classifier.joblib"))
        joblib.dump(self.scaler, os.path.join(MODELS_DIR, "sound_scaler.joblib"))
        print(f"Model retrained with {len(audio_samples)} samples.")


if __name__ == "__main__":
    classifier = SoundClassifier()
    dummy = np.random.randint(-32768, 32768, size=SAMPLE_RATE, dtype=np.int16)
    sound_type, confidence = classifier.classify(dummy)
    print(f"Test classification: {sound_type} (confidence {confidence:.2f})")

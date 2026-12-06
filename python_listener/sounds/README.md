# Training audio

`train_classifier.py` trains the sound classifier from audio clips in this folder.
The trained model is already committed in `python_listener/models/`, so you only
need clips here if you want to retrain or add a class.

The original clips are third-party sound effects (Pixabay, file names such as
`freesound_community-alarm-clock-90867.mp3`). Their license does not allow
redistributing them on their own, so they are **not committed** (see `.gitignore`).

## Layout

One folder per dataset category. `CATEGORY_MAP` in `train_classifier.py` maps each
folder to a label:

| Folder            | Label       | Clips used for the committed model |
|-------------------|-------------|------------------------------------|
| `alarms/`         | `alarm`     | 7 |
| `baby-crying/`    | `other`     | 6 |
| `doorbell/`       | `doorbell`  | 4 |
| `glass-breaking/` | `emergency` | 5 |
| `knocks-on-door/` | `knock`     | 3 |

## Retrain

1. Download suitable clips (for example from <https://pixabay.com/sound-effects/>)
   into the folders above.
2. Run, with the listener venv active:

   ```bash
   cd python_listener
   python train_classifier.py
   ```

Keep `scikit-learn` at the version pinned in `requirements.txt`, because the
listener loads the pickled model with it.

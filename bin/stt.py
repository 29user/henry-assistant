#!/usr/bin/env python3
"""Transcribe an audio file locally and print the text.

Usage: stt.py FILE

Backends, first one installed wins:
  mlx-whisper     Apple Silicon      (default model: mlx-community/whisper-large-v3-turbo)
  faster-whisper  Linux / Intel Mac  (default model: small)

Override the model with the STT_MODEL environment variable.
Nothing leaves the machine; the model is downloaded once into the Hugging Face cache.
"""
import os
import sys


def transcribe(path):
    model = os.environ.get("STT_MODEL", "").strip()
    try:
        import mlx_whisper
    except ImportError:
        mlx_whisper = None
    if mlx_whisper is not None:
        result = mlx_whisper.transcribe(
            path, path_or_hf_repo=model or "mlx-community/whisper-large-v3-turbo"
        )
        return result["text"].strip()

    try:
        from faster_whisper import WhisperModel
    except ImportError:
        sys.exit("No speech-to-text backend installed: pip install mlx-whisper (or faster-whisper)")
    segments, _info = WhisperModel(model or "small").transcribe(path)
    return " ".join(segment.text.strip() for segment in segments).strip()


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    print(transcribe(sys.argv[1]))


if __name__ == "__main__":
    main()

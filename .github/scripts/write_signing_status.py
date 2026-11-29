#!/usr/bin/env python3
"""Record the resolved native signing mode after package verification succeeds."""

import json
import os
import sys
from pathlib import Path

platform = sys.argv[1]
variables = {
    "linux": "ARTIFACT_SIGNING",
    "windows": "WINDOWS_NATIVE_SIGNING",
    "macos": "MACOS_NATIVE_SIGNING",
    "android": "ANDROID_NATIVE_SIGNING",
}
mode = os.environ[variables[platform]]
Path(f"artifacts/native-signing-{platform}.json").write_text(
    json.dumps({"platform": platform, "mode": mode}, sort_keys=True) + "\n"
)

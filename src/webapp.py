"""Compatibility entry point: the local HTTP server runs entirely on Java."""
from pathlib import Path
import subprocess
import sys

if __name__ == "__main__":
    launcher = Path(__file__).resolve().parents[1] / "web-server.ps1"
    sys.exit(subprocess.call(["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass",
                              "-File", str(launcher), *sys.argv[1:]]))

#!/bin/sh
# Python for the import scripts, in tool/assets/.cache/venv.
set -e
cd "$(dirname "$0")"
python3 -m venv .cache/venv
.cache/venv/bin/pip install --quiet --requirement requirements.txt
echo "Now run: tool/assets/.cache/venv/bin/python tool/assets/import_motifs.py"

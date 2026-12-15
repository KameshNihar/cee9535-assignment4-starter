#!/usr/bin/env bash
# The one command: from committed inputs in data/raw/ to the analysis outputs. Offline.
# Data retrieval is separate and optional.
set -euo pipefail
cd "$(dirname "$0")"
Rscript A4_starter_script.R

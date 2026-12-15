#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")"
open "$PWD/packaging/Gumpli.app" --args --library

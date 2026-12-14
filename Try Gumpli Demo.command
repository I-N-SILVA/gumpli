#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")"
open -n "$PWD/packaging/Gumpli.app" --args --demo --library

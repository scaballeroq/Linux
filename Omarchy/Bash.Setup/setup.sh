#!/usr/bin/env bash
# setup.sh - Delegado hacia Setup/bash-setup.sh para Omarchy 4.6

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
exec "$SCRIPT_DIR/../Setup/bash-setup.sh" "$@"

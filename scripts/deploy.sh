#!/usr/bin/env bash
set -euo pipefail
# Compatibility entry point. No default destination or implicit publication.
exec bash "$(dirname "$0")/build-and-push.sh" "$@"

#!/usr/bin/env bash
# Sends a text message to the owner through the Bot API, bypassing the assistant.
# Fallback for when the channel plugin is disconnected, and a quick way to test alerts.
# Usage: notify.sh "text"

# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"

[ $# -ge 1 ] || { echo "usage: $(basename "$0") \"text\"" >&2; exit 2; }
notify_owner "$*"

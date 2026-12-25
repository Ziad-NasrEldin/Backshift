#!/bin/bash
# CI only. GitHub's macOS runners have System Integrity Protection off, so the test can allow
# Accessibility the way a person would in System Settings. This does nothing on a normal Mac.
set -e
[[ "$GITHUB_ACTIONS" == true ]] || { echo "This is for GitHub's runners only." >&2; exit 1; }
allow() { # service, client, type (0 bundle id, 1 path)
  for db in "/Library/Application Support/com.apple.TCC/TCC.db" "$HOME/Library/Application Support/com.apple.TCC/TCC.db"; do
    sudo sqlite3 "$db" "INSERT OR REPLACE INTO access (service, client, client_type, auth_value, auth_reason, auth_version, indirect_object_identifier, flags) VALUES ('$1', '$2', $3, 2, 4, 1, 'UNUSED', 0);"
  done
}
for service in kTCCServiceAccessibility kTCCServicePostEvent kTCCServiceListenEvent; do
  allow $service io.github.ziadnasreldin.backshift 0
  allow $service "$1" 1
done
allow kTCCServiceScreenCapture "$1" 1
sudo killall tccd 2>/dev/null || true

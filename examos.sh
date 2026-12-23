#!/bin/bash
# Exam OS Setup: download (or reuse a verified copy) + open the exam in it - Linux
# Args: <contest-code> <login-token> <uid> <date> [staging]
# Run it with bash -c "$(...)", not through a pipe: setup asks questions on stdin.

set -euo pipefail

SETUP_URL="https://cdn.codechef.com/ExamOS/ExamOS-Setup-linux"

fail() { echo "ERROR: $*" >&2; exit 1; }

[[ "$(uname -s)" == "Linux" ]] || fail "This command is for Linux."
[[ "${1:-}" =~ ^[A-Za-z0-9_-]{1,64}$ && "${2:-}" =~ ^[a-f0-9]{64}$ && "${3:-}" =~ ^[0-9]{1,10}$ && "${4:-}" =~ ^[0-9]{8}$ ]] ||
  fail "This command is incomplete. Copy it again from your exam page."
case "${5:-}" in
  "")      EXAM_HOST="www.codechef.com" ;;
  staging) EXAM_HOST="staging.codechef.com" ;;
  *)       fail "Unknown environment '$5'." ;;
esac
EXAM_LINK="https://${EXAM_HOST}/skill-test/$1?uid=$3&date=$4&seb_login_token=$2"

# ---- 1. The checksum of the current release ----
# The query keeps caches from answering with the previous release's.
EXPECTED_HASH=$(wget -qO- "${SETUP_URL}.sha256?t=$(date +%s)" | cut -d' ' -f1) || true
[[ "$EXPECTED_HASH" =~ ^[0-9a-f]{64}$ ]] ||
  fail "Could not reach CodeChef's download server. Check your internet connection and run this again."

verified() {
  [[ -f "$1" ]] || return 1
  echo "Verifying $1 ..."
  [[ "$(sha256sum < "$1" | cut -d' ' -f1)" == "$EXPECTED_HASH" ]]
}

# ---- 2. Reuse a copy that is already on this PC, from an earlier run or the browser ----
CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/examos"
SETUP=""
for path in "$CACHE_DIR/ExamOS-Setup-linux" "$PWD/ExamOS-Setup-linux" "$HOME/Downloads/ExamOS-Setup-linux"; do
  if verified "$path"; then
    SETUP="$path"
    echo "Already downloaded and verified."
    break
  fi
done

# ---- 3. Otherwise download it ----
if [[ -z "$SETUP" ]]; then
  mkdir -p "$CACHE_DIR"
  # Named after the release, so a partial download never continues with another release.
  PART="$CACHE_DIR/${EXPECTED_HASH:0:12}.part"
  if ! verified "$PART"; then
    echo "Downloading Exam OS Setup. If it stops, run this again and it continues where it was."
    wget -c -O "$PART" "${SETUP_URL}?v=${EXPECTED_HASH}" || fail "The download failed. Run this again to continue it."
    if ! verified "$PART"; then
      rm -f "$PART"
      fail "The downloaded file is damaged and was deleted. Run this again to download a new copy."
    fi
  fi
  SETUP="$CACHE_DIR/ExamOS-Setup-linux"
  mv -f "$PART" "$SETUP"
  echo "Downloaded and verified."
fi

# ---- 4. Open the exam in it ----
chmod +x "$SETUP"
echo "Opening Exam OS Setup. Enter your password if asked."
exec sudo "$SETUP" --exam "$EXAM_LINK"

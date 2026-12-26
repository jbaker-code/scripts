#!/usr/bin/env bash

# made by gemini on dec 2 2026, yolo

TARGET_DIR="$1"

# 1. Require a non-empty first argument
if [ -z "$TARGET_DIR" ]; then
  echo "Usage: $0 <directory>"
  echo "You need to pass a directory path as the first argument."
  exit 1
fi

# Guard against dangerous root/current-dir paths
if [ "$TARGET_DIR" = "/" ] || [ "$TARGET_DIR" = "." ]; then
  echo "Refusing to operate on '$TARGET_DIR' for safety."
  exit 1
fi

# 2. Check if it exists and is actually a directory
if [ ! -e "$TARGET_DIR" ]; then
  echo "Notice: '$TARGET_DIR' does not currently exist."
  read -r -p "Still want to start the loop and remove it whenever it appears? Type YES to continue: " CONFIRM
elif [ ! -d "$TARGET_DIR" ]; then
  echo "Notice: '$TARGET_DIR' exists, but is not a directory (it may be a file or symlink)."
  read -r -p "Still want to start the loop and attempt removal every 60s? Type YES to continue: " CONFIRM
else
  echo "Found directory: '$TARGET_DIR'"
  read -r -p "Type YES to permanently delete it and start the 600-second loop: " CONFIRM
fi

# 3. Only accept exact uppercase YES
if [ "$CONFIRM" != "YES" ]; then
  echo "Aborted. Nothing was removed."
  exit 0
fi

# 4. Run the while loop
while true; do
  if [ -d "$TARGET_DIR" ]; then
    rm -rf -- "$TARGET_DIR"
    echo "Removed directory: $TARGET_DIR"
  else
    echo "Directory not found: $TARGET_DIR"
  fi

  echo "Sleeping for 600 sec.."
  sleep 600
done
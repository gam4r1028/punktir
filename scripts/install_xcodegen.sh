#!/bin/bash
# Source this file in a GitHub Actions step. Official universal macOS release;
# pin both the version and the publisher's SHA-256 asset digest.
set -euo pipefail

task_xcodegen_root="${RUNNER_TEMP:?}/punktir-xcodegen-2.49.1"
mkdir -p "$task_xcodegen_root"
curl --fail --location --retry 3 --connect-timeout 20 --max-time 120 \
  https://github.com/yonaskolb/XcodeGen/releases/download/2.49.1/xcodegen.zip \
  --output "$task_xcodegen_root/xcodegen.zip"
printf '%s  %s\n' \
  85a9fc411a8d0c1679093b9cd56f6cc4d6b360758eb8a0819cc730e10730f63b \
  "$task_xcodegen_root/xcodegen.zip" | shasum -a 256 --check
unzip -q -o "$task_xcodegen_root/xcodegen.zip" -d "$task_xcodegen_root"
chmod +x "$task_xcodegen_root/xcodegen/bin/xcodegen"
export PATH="$task_xcodegen_root/xcodegen/bin:$PATH"
echo "$task_xcodegen_root/xcodegen/bin" >> "${GITHUB_PATH:?}"
xcodegen --version

#!/bin/bash
# Build a personal copy, never a distribution image.
set -euo pipefail
cd "$(dirname "$0")"
for command in swiftc cmake security codesign ditto python3; do
    command -v "$command" >/dev/null || { echo "Missing $command. Install Xcode, Python 3 and CMake first." >&2; exit 1; }
done
if [ "$(uname -m)" != arm64 ]; then
    echo "Run this build natively on an Apple silicon Mac." >&2
    exit 1
fi
ids="$(security find-identity -v -p codesigning | awk '/"Apple Development:/{print $2}')"
identity="${ADA_SIGN_IDENTITY:-}"
if [ -z "$identity" ]; then
    case "$(printf '%s\n' "$ids" | grep -c . || true)" in
        0) echo "No Apple Development identity. In Xcode > Settings > Accounts, add your Apple Account, select your team, then Manage Certificates > + > Apple Development. Retry after the certificate is available." >&2
           echo "For a basic build without interactive approvals, run bash build.sh." >&2
           exit 1 ;;
        1) identity="$ids" ;;
        *) echo "Multiple Apple Development identities. Set ADA_SIGN_IDENTITY to the desired certificate's SHA-1 identifier." >&2
           exit 1 ;;
    esac
fi
if ! printf '%s\n' "$ids" | grep -Fxiq -- "$identity"; then
    echo "Choose a valid local Apple Development signing identity." >&2
    exit 1
fi
mkdir -p .build
work="$(mktemp -d "$PWD/.build/local.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT
for part in Sources Tests Hooks Vendor Assets Info.plist build.sh; do
    ditto "$part" "$work/$part"
done
(
    cd "$work"
    ADA_SIGN_IDENTITY="$identity" bash build.sh
    mkdir -p Ada.app/Contents/Helpers
    cp .build/AdaNotify Ada.app/Contents/Helpers/AdaNotify
    cp Hooks/install.py Ada.app/Contents/Resources/install.py
    codesign --force --sign "$identity" Ada.app
    codesign --verify --deep --strict Ada.app
    python3 Ada.app/Contents/Resources/install.py --check
)
# Never replace a running app or change a user's agent settings as part of a build.
out="$(mktemp -d "$PWD/.build/personal.XXXXXXXX")"
mv "$work/Ada.app" "$out/"
printf '\nPersonal build verified: %s/Ada.app\n' "$out"
echo "Keep this build private. Its certificate identifies you."
echo "Quit any other copy of Ada, then copy this app to Applications."
echo "Optional setup after installation (choose --codex, --claude, or both):"
echo "python3 /Applications/Ada.app/Contents/Resources/install.py --codex --claude"

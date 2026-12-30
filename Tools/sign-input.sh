#!/bin/bash
# SPDX-FileCopyrightText: 2026 zhzipu
# SPDX-License-Identifier: MIT OR Apache-2.0
# A local build identity only. No system trust changes and no private key in the project.
set -euo pipefail
umask 077
app="${1:?expected input method bundle}"
[[ "$(/usr/bin/plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" == local.inputmethod.DianGe ]]
folder="$HOME/Library/Application Support/点格九键/Signing"
kc="$folder/build.keychain-db"
service="local.inputmethod.DianGe.signing"
mkdir -p "$folder"
work=$(mktemp -d "$folder/temp.XXXXXXXX")
cleanup() {
    /usr/bin/security lock-keychain "$kc" >/dev/null 2>&1 || true
    rm -rf "$work"
}
trap cleanup EXIT
if [[ ! -e "$kc" && ! -e "$folder/account" ]]; then
    # Keep the build key non-exportable in its own keychain. Only its unlock
    # password is stored in the user's default keychain.
    account=$(/usr/bin/uuidgen)
    password=$(/usr/bin/openssl rand -hex 32)
    cat >"$work/cert.conf" <<'CONFIG'
[req]
distinguished_name=dn
x509_extensions=ext
[dn]
[ext]
basicConstraints=critical,CA:FALSE
keyUsage=critical,digitalSignature
extendedKeyUsage=critical,codeSigning
CONFIG
    /usr/bin/openssl req -new -newkey rsa:3072 -nodes -keyout "$work/key.pem" -x509 -sha256 -days 3650 \
        -out "$work/cert.pem" -subj "/CN=DianGe Local Build" -config "$work/cert.conf"
    /usr/bin/security add-generic-password -a "$account" -s "$service" -w "$password"
    printf '%s\n' "$account" > "$folder/account"
    /usr/bin/security create-keychain -p "$password" "$kc"
    /usr/bin/security unlock-keychain -p "$password" "$kc"
    /usr/bin/security import "$work/key.pem" -k "$kc" -T /usr/bin/codesign -x
    rm "$work/key.pem"
    /usr/bin/security import "$work/cert.pem" -k "$kc"
    /usr/bin/security set-key-partition-list -S apple-tool:,apple: -s -k "$password" "$kc" >/dev/null
else
    password=$(/usr/bin/security find-generic-password -a "$(cat "$folder/account")" -s "$service" -w)
    /usr/bin/security unlock-keychain -p "$password" "$kc"
fi
unset password
identity=$(/usr/bin/security find-certificate -c 'DianGe Local Build' -Z "$kc" | awk '/^SHA-1 hash:/ {print $NF}')
[[ "$identity" =~ ^[0-9A-Fa-f]{40}$ ]] || { echo '无法读取点格本机签名，已停止构建。' >&2; exit 1; }
/usr/bin/codesign --force --keychain "$kc" --sign "$identity" --timestamp=none "$app"
/usr/bin/codesign --verify --strict -R="identifier \"local.inputmethod.DianGe\" and certificate leaf = H\"$identity\"" "$app"

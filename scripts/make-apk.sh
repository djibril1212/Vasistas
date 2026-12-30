#!/bin/bash
# Builds .build/Vasistas.apk with the Android SDK alone: no Gradle, nothing to download.
# It is signed with a key made on first use and kept in ~/.vasistas. Android only accepts
# an update signed with the same key, so keep that file.
set -euo pipefail
cd "$(dirname "$0")/.."

sdk="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
newest() { ls -d "$1"/* 2>/dev/null | sort -V | tail -1; }
tools="$(newest "$sdk/build-tools")"
platform="$sdk/platforms/android-34/android.jar"
if [[ ! -x "$tools/aapt2" || ! -f "$platform" ]]; then
    echo "Install the Android SDK with platform 34 and its build tools, or set ANDROID_HOME." >&2
    exit 1
fi

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
cp -R Android/res "$work/res"
mkdir -p "$work/res/mipmap-xxxhdpi" "$work/classes"
swift run -c release vasistas-art phone "$work" >/dev/null
sips -Z 432 "$work/Icon.png" --out "$work/res/mipmap-xxxhdpi/art.png" >/dev/null

"$tools/aapt2" compile --dir "$work/res" -o "$work/res.zip"
"$tools/aapt2" link -I "$platform" --manifest Android/AndroidManifest.xml --java "$work" \
    --min-sdk-version 30 --target-sdk-version 34 --version-code 2 --version-name 0.4.0 \
    -o "$work/base.apk" "$work/res.zip"
# d8 stumbles on the unnamed parameters recent compilers record, so have them all named.
javac -parameters -Xlint:-options -source 11 -target 11 -classpath "$platform" -d "$work/classes" \
    Android/src/dev/vasistas/phone/*.java "$work/dev/vasistas/phone/R.java"
"$tools/d8" --release --min-api 30 --lib "$platform" --output "$work" "$work"/classes/dev/vasistas/phone/*.class
(cd "$work" && zip -q base.apk classes.dex)
"$tools/zipalign" -f 4 "$work/base.apk" "$work/aligned.apk"

key="${VASISTAS_ANDROID_KEY:-$HOME/.vasistas/android.keystore}"
if [[ ! -f "$key" ]]; then
    mkdir -p -m 700 "$(dirname "$key")"
    keytool -genkeypair -keystore "$key" -storepass vasistas -alias vasistas -keyalg RSA -keysize 3072 \
        -validity 10000 -dname "CN=Vasistas" 2>/dev/null
    chmod 600 "$key"
fi
mkdir -p .build
"$tools/apksigner" sign --ks "$key" --ks-pass pass:vasistas --out .build/Vasistas.apk "$work/aligned.apk"
rm -f .build/Vasistas.apk.idsig
echo "Built .build/Vasistas.apk"

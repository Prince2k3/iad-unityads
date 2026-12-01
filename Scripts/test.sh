#!/bin/sh
set -eu
if [ "$#" -lt 1 ] || [ -z "$1" ]; then
    echo 'Usage: Scripts/test.sh SIMULATOR_UDID [xcodebuild options]' >&2
    exit 64
fi
IAD_UNITY_SIMULATOR=$1
shift
IAD_UNITY_ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
mkdir -p "$IAD_UNITY_ROOT/.build/results"
xcodegen generate --spec "$IAD_UNITY_ROOT/Examples/project.yml"
exec xcodebuild test \
  -project "$IAD_UNITY_ROOT/Examples/UnityAdsExamples.xcodeproj" \
  -scheme UnityAdsVerification \
  -destination "platform=iOS Simulator,id=$IAD_UNITY_SIMULATOR" \
  -derivedDataPath "$IAD_UNITY_ROOT/.build/xcode-unity" \
  -resultBundlePath "$IAD_UNITY_ROOT/.build/results/unity-$(date +%s).xcresult" \
  "$@"

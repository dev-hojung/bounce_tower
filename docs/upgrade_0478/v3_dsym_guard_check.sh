#!/bin/bash
# #478 dSYM 업로드 가드 확인: pbxproj의 FlutterFire 단계 스크립트를 그대로 꺼내
# flutterfire를 가짜(stub)로 바꿔 실행한다. 실제 업로드는 일어나지 않는다.
set -u
PBX="$1"
T=$(mktemp -d)
plutil -convert json -o - "$PBX" | python3 -I -c 'import json,sys; print(json.load(sys.stdin)["objects"]["9914034A88D3640599CEB916"]["shellScript"])' > "$T/phase.sh"
mkdir -p "$T/bin"
printf '#!/bin/sh\necho "STUB flutterfire called: $1"\n' > "$T/bin/flutterfire"; chmod +x "$T/bin/flutterfire"
b64(){ printf '%s' "$1" | /usr/bin/base64; }
run(){ echo "== $1"; env -i PATH="$T/bin:/usr/bin:/bin" HOME="$T" DART_DEFINES="$2" PODS_ROOT="$T" /bin/sh "$T/phase.sh"; echo "exit=$?"; }
run "store build (FLUTTER defines only)" "$(b64 FLUTTER_VERSION=3.50.3),$(b64 FLUTTER_CHANNEL=stable)"
run "store build (no DART_DEFINES)" ""
run "test build (BT_FORCE_TEST_ADS=true)" "$(b64 FLUTTER_VERSION=3.50.3),$(b64 BT_FORCE_TEST_ADS=true)"
run "BT_FORCE_TEST_ADS=false" "$(b64 BT_FORCE_TEST_ADS=false)"
rm -rf "$T"

#!/usr/bin/env bash
# Confere o APK de release antes de ele ir para a Play Store.
#
# Uso: verify_android_build.sh <apk> [target_sdk_minimo=36] [exigir_assinatura_release=false]
#
# Falha (exit 1) se:
#   - o package name começar com com.example (a Play Store rejeita);
#   - o targetSdkVersion for menor que o mínimo exigido pela Play Store;
#   - exigir_assinatura_release=true e o APK estiver assinado com a chave de debug.
set -euo pipefail

APK="${1:?uso: verify_android_build.sh <apk> [target_sdk_minimo] [exigir_assinatura_release]}"
MIN_TARGET_SDK="${2:-36}"
REQUIRE_RELEASE_SIG="${3:-false}"

fail() { echo "::error::verify_android_build: $*" >&2; exit 1; }

[ -f "$APK" ] || fail "APK não encontrado: $APK"
SDK="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}"
[ -n "$SDK" ] || fail "ANDROID_HOME/ANDROID_SDK_ROOT não definido"
BT="$(ls -d "$SDK"/build-tools/*/ 2>/dev/null | sort -V | tail -1 || true)"
[ -n "$BT" ] || fail "build-tools não encontrado em $SDK"

badging="$("${BT}aapt2" dump badging "$APK")" || fail "aapt2 não conseguiu ler o APK"
pkg="$(printf '%s\n' "$badging" | sed -n "s/^package: name='\([^']*\)'.*/\1/p" | head -1)"
target="$(printf '%s\n' "$badging" | sed -n "s/^targetSdkVersion:'\([0-9]*\)'.*/\1/p" | head -1)"
certs="$("${BT}apksigner" verify --print-certs "$APK")" || fail "assinatura do APK inválida"

echo "package:   $pkg"
echo "targetSdk: $target (mínimo exigido: $MIN_TARGET_SDK)"
echo "$certs" | grep -m1 'certificate DN' || true

[ -n "$pkg" ] || fail "não consegui ler o package name"
case "$pkg" in
  com.example*) fail "package name '$pkg' usa com.example, que a Play Store rejeita. Defina APP_ORG no workflow." ;;
esac
[ -n "$target" ] || fail "não consegui ler o targetSdkVersion"
[ "$target" -ge "$MIN_TARGET_SDK" ] ||
  fail "targetSdkVersion $target < $MIN_TARGET_SDK. Atualize o Flutter (canal stable) ou ajuste targetSdk."

if echo "$certs" | grep -qi 'Android Debug'; then
  if [ "$REQUIRE_RELEASE_SIG" = "true" ]; then
    fail "o APK está assinado com a chave de DEBUG, mas a assinatura de release era esperada."
  fi
  echo "::warning::APK assinado com chave de debug (somente teste, não serve para a Play Store)."
fi

if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
  {
    echo "### Verificação do Android"
    echo "- package: \`$pkg\`"
    echo "- targetSdk: \`$target\`"
    echo "- assinatura de release exigida: \`$REQUIRE_RELEASE_SIG\`"
  } >> "$GITHUB_STEP_SUMMARY"
fi
echo "OK: verificações do APK passaram."

#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

if ! adb devices | grep -qE "device$|emulator"; then
  echo "❌ Bağlı Android cihaz/emulator yok."
  echo "   Çözüm: emulator başlat veya USB ile cihaz bağla (USB debugging açık)."
  exit 1
fi

if [[ -n "${NOTE_AI_APP_ID:-}" ]]; then
  APP_ID="$NOTE_AI_APP_ID"
else
  echo "🔍 Package name aranıyor..."
  APP_ID=$(adb shell "pm list packages -3" | grep -iE "noteai|note\.ai" | head -1 | sed 's/package://' | tr -d '\r' || true)
  if [[ -z "$APP_ID" ]]; then
    echo "❌ Package bulunamadı. Manuel ver: NOTE_AI_APP_ID=com.example.app ./run.sh"
    exit 1
  fi
  echo "✅ Bulunan package: $APP_ID"
fi
export APP_ID

echo "📤 Audio asset push ediliyor..."
adb push test-assets/note_test.m4a /sdcard/Download/note_test.m4a
adb shell "am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d file:///sdcard/Download/note_test.m4a" >/dev/null

TS=$(date +%Y%m%d-%H%M%S)
OUT="reports/run-$TS"
ALLURE_HISTORY="reports/.allure-history"
mkdir -p "$OUT" "$ALLURE_HISTORY"

echo "🚀 Maestro başlıyor → $OUT"
maestro test flows/full-e2e.yaml \
  -e APP_ID="$APP_ID" \
  --format junit \
  --output "$OUT/junit.xml" \
  --debug-output "$OUT/debug" \
  || EXIT_CODE=$?

EXIT_CODE=${EXIT_CODE:-0}

mkdir -p "$OUT/screenshots"
shopt -s nullglob
for f in [0-9][0-9]-*.png; do mv "$f" "$OUT/screenshots/"; done
shopt -u nullglob

echo "📊 Allure raporu üretiliyor..."
ALLURE_RESULTS="$OUT/allure-results"
mkdir -p "$ALLURE_RESULTS"
cp "$OUT/junit.xml" "$ALLURE_RESULTS/"
if [[ -d "$ALLURE_HISTORY/history" ]]; then
  cp -r "$ALLURE_HISTORY/history" "$ALLURE_RESULTS/"
fi

cat > "$ALLURE_RESULTS/environment.properties" <<EOF
App.Package=$APP_ID
Device=$(adb shell getprop ro.product.model 2>/dev/null | tr -d '\r')
Android.Version=$(adb shell getprop ro.build.version.release 2>/dev/null | tr -d '\r')
Maestro.Version=$(maestro --version 2>/dev/null | head -1)
Run.Timestamp=$TS
EOF

cat > "$ALLURE_RESULTS/executor.json" <<EOF
{
  "name": "NoteAI Local",
  "type": "shell",
  "buildName": "Run $TS"
}
EOF

allure generate "$ALLURE_RESULTS" -o "$OUT/allure-html" --clean 2>&1 | tail -3

if [[ -d "$OUT/allure-html/history" ]]; then
  rm -rf "$ALLURE_HISTORY/history"
  cp -r "$OUT/allure-html/history" "$ALLURE_HISTORY/"
fi

ln -sfn "run-$TS/allure-html" reports/latest-allure

echo ""
echo "=========================================="
if [[ $EXIT_CODE -eq 0 ]]; then
  echo "✅ TEST BAŞARILI"
else
  echo "❌ TEST FAILED (exit $EXIT_CODE)"
fi
echo "📂 Rapor: $OUT/"
echo "   ├─ junit.xml           (CI için)"
echo "   ├─ screenshots/        (her adımın görseli)"
echo "   ├─ debug/              (Maestro debug log)"
echo "   └─ allure-html/        (HTML dashboard)"
echo ""
echo "🌐 Allure aç:  allure open $OUT/allure-html"
echo "   veya:       open $OUT/allure-html/index.html"
echo "=========================================="
exit $EXIT_CODE

#!/usr/bin/env bash
#
# Send every type of share to an app running on Android, using adb.
# All the examples use the same package name: it works with the one currently installed.
#
#   yarn test:share:android            run all the tests, one by one
#   yarn test:share:android --auto     run all the tests without waiting between them
#   yarn test:share:android --list     list the tests
#   yarn test:share:android url empty  run only some tests
#   yarn test:share:android --files    add real files on the device, for the manual tests
#
# Options:
#   --cold    stop the app before each test (release builds only: a dev build opens the launcher)
#
# Another app can be tested with:
#   APP_PACKAGE=com.my.app APP_SCHEME=myapp yarn test:share:android

APP_PACKAGE="${APP_PACKAGE:-expo.modules.exposhareintent.example}"
APP_ACTIVITY="${APP_ACTIVITY:-.MainActivity}"
APP_SCHEME="${APP_SCHEME:-exposhareintentexample}"
WAIT="${WAIT:-3}" # seconds to wait for the app after each share

ROOT="$(cd "$(dirname "$0")/.." && pwd)"

# The app only needs the name of these files: adb can't give it access to real ones (see --files)
FILE_DIR="file:///data/local/tmp"
UNREADABLE="content://media/external/images/media/99999999"

SEND="-a android.intent.action.SEND"
SEND_MULTIPLE="-a android.intent.action.SEND_MULTIPLE"
VIEW="-a android.intent.action.VIEW"
TEXT="--es android.intent.extra.TEXT"
TEXTS="--esal android.intent.extra.TEXT"
TITLE="--es android.intent.extra.TITLE"
SUBJECT="--es android.intent.extra.SUBJECT"
STREAM="--eu android.intent.extra.STREAM"

# share <name> <expected type> <expected result> <am start arguments>
# expected type: text, weburl, file, media, "error" (onError) or "none" (not a share)
all_tests() {
  # --- text and url
  share text text "Hello" \
    "$SEND -t text/plain $TEXT 'Hello'"
  share text-special text "Accents, emoji and percents: Été 🎁 100% sûr" \
    "$SEND -t text/plain $TEXT 'Été 🎁 100% sûr'"
  share text-list text "One and Two, on two lines" \
    "$SEND_MULTIPLE -t text/plain $TEXTS 'One,Two'"
  share url weburl "https://example.com/a" \
    "$SEND -t text/plain $TEXT 'https://example.com/a'"
  share url-in-text weburl "The whole text, and webUrl: https://example.com/a" \
    "$SEND -t text/plain $TEXT 'Look at this: https://example.com/a'"
  share url-subject weburl "The url with the title: My subject (like Chrome)" \
    "$SEND -t text/plain $SUBJECT 'My subject' $TEXT 'https://example.com/a'"
  share url-title weburl "The url with the title: My title (and not My subject)" \
    "$SEND -t text/plain $TITLE 'My title' $SUBJECT 'My subject' $TEXT 'https://example.com/a'"

  # --- files
  share file-image file "photo.png" \
    "$SEND -t image/png $STREAM $FILE_DIR/photo.png"
  share file-video file "video.mp4" \
    "$SEND -t video/mp4 $STREAM $FILE_DIR/video.mp4"
  share file-text file "document.txt" \
    "$SEND -t text/plain $STREAM $FILE_DIR/document.txt"
  share file-pdf file "document.pdf" \
    "$SEND -t application/pdf $STREAM $FILE_DIR/document.pdf"
  share file-unreadable file "A file name, and an error: the file can't be read" \
    "$SEND -t image/png $STREAM $UNREADABLE"

  # --- several contents in the same share
  share file-and-text file "photo.png and My caption" \
    "$SEND -t image/png $TEXT 'My caption' $STREAM $FILE_DIR/photo.png"
  share file-and-url file "photo.png, the text, and webUrl: https://example.com/a" \
    "$SEND -t image/png $TEXT 'Look: https://example.com/a' $STREAM $FILE_DIR/photo.png"
  share text-and-file file "document.txt and My text" \
    "$SEND -t text/plain $TEXT 'My text' $STREAM $FILE_DIR/document.txt"

  # --- errors and other intents
  share empty error "No content found for sharing" \
    "$SEND -t text/plain"
  share invalid-action error "Invalid action for sharing" \
    "$VIEW -t image/png -d $FILE_DIR/photo.png"
  share deep-link none "The app stays open and does not restart" \
    "$VIEW -d '$APP_SCHEME://test'"
}

usage() { sed -n '3,17p' "$0" | sed 's/^# \{0,1\}//'; }
app_pid() { adb shell pidof "$APP_PACKAGE" 2>/dev/null | tr -d '\r'; }

# Logs of the app since the given date. They need the `debug` option of useShareIntent.
app_logs() { adb logcat -d -v raw -T "$1" -s ReactNativeJS:V 2>/dev/null | tr -d '\r'; }

# Print the type received by the app, "error", or nothing when the logs are not available
received_type() {
  awk '
    /useShareIntent\[error\]/ { error = 1 }
    /useShareIntent\[parsed\]/ { found = 1; type = "" }
    found && type == "" && match($0, /\\?"type\\?": *\\?"[a-z]+/) {
      type = substr($0, RSTART, RLENGTH)
      sub(/.*"/, "", type)
    }
    END { if (type != "") print type; else if (error) print "error" }
  '
}

share() {
  local name="$1" expected="$2" description="$3" arguments="$4"

  if [ -n "$LIST" ]; then
    printf '%-18s %-7s %s\n' "$name" "$expected" "$description"
    return
  fi
  if [ -n "$ONLY" ] && [[ " $ONLY " != *" $name "* ]]; then return; fi
  RUN=$((RUN + 1))

  echo
  echo "=== $name"
  echo "Expected: [$expected] $description"

  local before after since output received
  if [ -n "$COLD" ]; then adb shell am force-stop "$APP_PACKAGE"; fi
  before="$(app_pid)"
  since="$(adb shell "date '+%m-%d %H:%M:%S.000'" | tr -d '\r')"
  output="$(adb shell "am start -n $APP_PACKAGE/$APP_ACTIVITY $arguments" 2>&1)"
  if echo "$output" | grep -qiE "error|exception"; then
    echo "$output"
    fail "$name" "adb could not start the app"
    return
  fi
  sleep "$WAIT"

  after="$(app_pid)"
  if [ -z "$after" ] || { [ -z "$COLD" ] && [ "$before" != "$after" ]; }; then
    fail "$name" "the app crashed or restarted, see: adb logcat -b crash -d"
  else
    received="$(app_logs "$since" | received_type)"
    if [ -z "$received" ] && [ "$expected" != "none" ]; then
      UNKNOWN=$((UNKNOWN + 1))
      echo "CHECK:    no crash, but no result in the logs: check the screen"
    elif [ "${received:-none}" = "$expected" ]; then
      PASSED=$((PASSED + 1))
      echo "OK:       received [${received:-none}], check the content on the screen"
    else
      fail "$name" "received [$received] instead of [$expected]"
    fi
  fi

  if [ -z "$AUTO" ]; then read -r -p "Press enter to continue... " </dev/tty; fi
}

fail() {
  FAILED="$FAILED $1"
  echo "FAILED:   $2"
}

# Real files can only be shared by another app (gallery, Files...), which gives the read access
add_files() {
  local pictures=/sdcard/Pictures/test-share assets="$ROOT/example/basic/assets"
  adb shell "mkdir -p $pictures/a $pictures/b /sdcard/Movies /sdcard/Download" || return 1
  adb push "$assets/icon.png" "$pictures/a/image.png" >/dev/null || return 1
  adb push "$assets/splash.png" "$pictures/b/image.png" >/dev/null || return 1
  adb shell "echo 'Hello from a file' > /sdcard/Download/test-share.txt"
  echo "Recording a 5 seconds video..."
  adb shell "screenrecord --time-limit 5 /sdcard/Movies/test-share.mp4" ||
    echo "Video not available on this device, use one of yours"
  local file
  for file in "$pictures/a/image.png" "$pictures/b/image.png" \
    /sdcard/Download/test-share.txt /sdcard/Movies/test-share.mp4; do
    adb shell "am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d file://$file" >/dev/null
  done
  cat <<'END'

Files added. Share them to the app from the device:

  [ ] Gallery: one image.png        name, size and dimensions, type is media
  [ ] Gallery: the test-share video name, size, dimensions and duration, type is media
  [ ] Gallery: both image.png       two DIFFERENT images
  [ ] Files, internal storage, Pictures/test-share/a: the image is displayed
  [ ] Files, Download: test-share.txt, name and size, type is file

To remove them:
  adb shell rm -r /sdcard/Pictures/test-share /sdcard/Download/test-share.txt /sdcard/Movies/test-share.mp4
END
}

AUTO="" COLD="" LIST="" FILES="" ONLY="" FAILED="" RUN=0 PASSED=0 UNKNOWN=0
for argument in "$@"; do
  case "$argument" in
    --auto) AUTO=1 ;;
    --cold) COLD=1 ;;
    --list) LIST=1 ;;
    --files) FILES=1 ;;
    -h | --help) usage; exit 0 ;;
    -*) echo "Unknown option: $argument"; usage; exit 1 ;;
    *) ONLY="$ONLY $argument" ;;
  esac
done

if [ -n "$LIST" ]; then all_tests; exit 0; fi

if ! command -v adb >/dev/null; then
  echo "adb not found: add the Android SDK platform-tools to your PATH"
  exit 1
fi
if [ "$(adb get-state 2>/dev/null)" != "device" ]; then
  echo "Connect one device or start one emulator. With several, set ANDROID_SERIAL."
  adb devices
  exit 1
fi
if [ -n "$FILES" ]; then add_files; exit $?; fi
if [ -z "$COLD" ] && [ -z "$(app_pid)" ]; then
  echo "Open the app on the device first (yarn android in one of the examples): $APP_PACKAGE"
  exit 1
fi

all_tests

echo
if [ "$RUN" -eq 0 ]; then
  echo "No test found for:$ONLY (see --list)"
  exit 1
fi
echo "$RUN tests: $PASSED ok, $UNKNOWN to check on the screen, failed:${FAILED:- none}"
[ -z "$FAILED" ]

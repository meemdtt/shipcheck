#!/bin/sh
# Written by flavor_guard setup. Sets the app name for each language.
set -e

case "$CONFIGURATION" in
  *-production)
    DEFAULT_NAME='My App'
    LOCALES='ar ar-EG'
    ;;
  *-staging)
    DEFAULT_NAME='My App Staging'
    LOCALES='ar ar-EG'
    ;;
  *) exit 0 ;;
esac

name_for() {
  case "$CONFIGURATION:$1" in
    *-production:ar) echo 'تطبيقي' ;;
    *-production:ar-EG) echo 'تطبيقي مصر' ;;
    *-staging:ar) echo 'تجريبي' ;;
    *-staging:ar-EG) echo 'تجريبي مصر' ;;
    *) echo "$DEFAULT_NAME" ;;
  esac
}

# Changes only the name, and keeps other translated texts in the file.
set_name() {
  /usr/bin/plutil -convert binary1 "$1"
  /usr/bin/plutil -replace CFBundleDisplayName -string "$2" "$1"
  /usr/bin/plutil -replace CFBundleName -string "$2" "$1"
}

APP="$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH"
for locale in $LOCALES; do
  file="$APP/$locale.lproj/InfoPlist.strings"
  mkdir -p "$APP/$locale.lproj"
  [ -f "$file" ] || echo '{}' > "$file"
done
for file in "$APP"/*.lproj/InfoPlist.strings; do
  [ -f "$file" ] || continue
  set_name "$file" "$(name_for "$(basename "$(dirname "$file")" .lproj)")"
done

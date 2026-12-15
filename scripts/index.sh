#!/bin/sh

# Filled in per response. For an unrendered checkout, set SCRIPT_ROUTER_ORIGIN.
router_origin=${SCRIPT_ROUTER_ORIGIN:-'__SCRIPT_ROUTER_ORIGIN__'}
router_origin=${router_origin%/}
case "$router_origin" in
  https://?*|http://?*) ;;
  *) echo "Set SCRIPT_ROUTER_ORIGIN to the URL of your trusted Script-Router server." >&2; exit 1 ;;
esac

# Check if curl or wget is installed on the system
if command -v curl >/dev/null 2>&1; then
  # Use curl to fetch the script from the remote
  download_command="curl -fsSLo"
elif command -v wget >/dev/null 2>&1; then
  # Use wget to fetch the script from the remote
  download_command="wget -qO"
elif command -v fetch >/dev/null 2>&1; then
  # Use fetch to fetch the script from the remote
  download_command="fetch -o"
elif command -v axel >/dev/null 2>&1; then
  # Use axel to fetch the script from the remote
  download_command="axel -o"
else
  echo "Unable to fetch the script. curl or wget is not installed on the system."
  exit 1
fi

if ! command -v bash >/dev/null 2>&1; then
  echo "Please install Bash to run the menu." >&2
  exit 1
fi

tmp_dir=$(mktemp -d) || exit 1
trap 'rm -f "$tmp_dir/raw" "$tmp_dir/menu"; rmdir "$tmp_dir"' 0
if ! $download_command "$tmp_dir/raw" "$router_origin/main.bash"; then
  echo "Failed to download the menu." >&2
  exit 1
fi
tr -d '\r' < "$tmp_dir/raw" > "$tmp_dir/menu" && SCRIPT_ROUTER_ORIGIN="$router_origin" bash "$tmp_dir/menu"

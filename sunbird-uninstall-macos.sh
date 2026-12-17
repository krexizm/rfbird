#!/bin/sh
# Sunbird removal for macOS. Read-only audit by default; changes only with --apply.
#
#   sh ./sunbird-uninstall-macos.sh                 audit
#   sh ./sunbird-uninstall-macos.sh --apply         remove Sunbird and runtime data
#   sh ./sunbird-uninstall-macos.sh --apply --keep-runtime
#
# Removes: ~/Library/Application Support/Sunbird, /Applications/Sunbird.app,
# ~/Applications/Sunbird.app, ~/Library/LaunchAgents/tools.sunbird.launcher.plist
# (unloading the LaunchAgent first), LaunchServices registration, and Sunbird
# runtime data under ~/Library/Application Support/libdiscord/sunbird.
# Does not remove Discord Phoenix, Discord data or login credentials.
set -eu

apply=0
keep_runtime=0
for arg in "$@"; do
   case $arg in
      --apply) apply=1 ;;
      --dry-run) apply=0 ;;
      --keep-runtime) keep_runtime=1 ;;
      -h|--help)
         sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'
         exit 0
         ;;
      *)
         printf 'Unknown option: %s\nUse --help for usage.\n' "$arg" >&2
         exit 2
         ;;
   esac
done

[ -n "${HOME:-}" ] || { echo 'HOME is not set.' >&2; exit 1; }
case ${HOME:-} in
   /) echo 'Refusing to run with HOME=/.' >&2; exit 1 ;;
esac

support_dir=$HOME/Library/Application Support/Sunbird
app_system=/Applications/Sunbird.app
app_user=$HOME/Applications/Sunbird.app
agent_plist=$HOME/Library/LaunchAgents/tools.sunbird.launcher.plist
agent_label=tools.sunbird.launcher
libdiscord_data=${LIBDISCORD_DATA_DIR:-$HOME/Library/Application Support/libdiscord}
libdiscord_data=${libdiscord_data%/}
runtime_dir=$libdiscord_data/sunbird
lsregister=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

changed=0
failed=0
say() { printf '[%s] %s\n' "$1" "$2"; }

remove_path() {
   p=$1
   if [ ! -e "$p" ] && [ ! -L "$p" ]; then
      return 0
   fi
   if [ "$apply" -eq 0 ]; then
      changed=$((changed + 1))
      say WOULD "remove $p"
      return 0
   fi
   if rm -rf -- "$p" 2>/dev/null; then
      changed=$((changed + 1))
      say DONE "remove $p"
   else
      failed=$((failed + 1))
      say FAIL "remove $p"
      case $p in
         /Applications/*) say NOTE "if this is a permissions error, run: sudo rm -rf \"$p\"" ;;
      esac
   fi
}

if [ "$apply" -eq 1 ]; then mode=apply; else mode=audit; fi
echo "Sunbird removal for macOS ($mode mode)"
echo "Sunbird support data: $support_dir"
echo "Sunbird runtime data: $runtime_dir"
echo

# Refuse to apply while Sunbird or its Phoenix copy is running.
running=
if command -v pgrep >/dev/null 2>&1; then
   if pgrep -x sunbird >/dev/null 2>&1 ||
      pgrep -f "$app_system/Contents/MacOS/sunbird" >/dev/null 2>&1 ||
      pgrep -f "$app_user/Contents/MacOS/sunbird" >/dev/null 2>&1; then
      running=1
   fi
else
   say NOTE 'pgrep is unavailable; could not check for running Sunbird processes'
fi
if [ -n "$running" ]; then
   say BLOCK 'Quit Sunbird and its Discord window first'
   if [ "$apply" -eq 1 ]; then
      echo 'No changes made.'
      exit 1
   fi
   echo 'Audit continues; --apply would stop here.'
   echo
fi

# Stop and remove the login item/LaunchAgent.
if command -v launchctl >/dev/null 2>&1 && [ "$(uname -s)" = Darwin ]; then
   if launchctl print "gui/$(id -u)/$agent_label" >/dev/null 2>&1; then
      if [ "$apply" -eq 0 ]; then
         changed=$((changed + 1))
         say WOULD "stop LaunchAgent $agent_label"
      elif launchctl bootout "gui/$(id -u)/$agent_label" >/dev/null 2>&1; then
         changed=$((changed + 1))
         say DONE "stop LaunchAgent $agent_label"
      else
         failed=$((failed + 1))
         say FAIL "stop LaunchAgent $agent_label (continuing so its plist is still removed)"
      fi
   fi
fi
remove_path "$agent_plist"

# App bundles. Keep track so LaunchServices can be asked to drop them.
for app in "$app_system" "$app_user"; do
   if [ -e "$app" ]; then
      remove_path "$app"
      if [ "$apply" -eq 1 ] && [ ! -e "$app" ] && [ -x "$lsregister" ]; then
         "$lsregister" -u "$app" >/dev/null 2>&1 || true
      fi
   fi
done

# Support and runtime data.
if [ -e "$support_dir" ]; then
   remove_path "$support_dir"
else
   say OK "nothing at $support_dir"
fi
if [ -e "$runtime_dir" ]; then
   if [ "$keep_runtime" -eq 1 ]; then
      say SKIP "runtime data kept: $runtime_dir"
   else
      remove_path "$runtime_dir"
   fi
fi

echo
if [ "$apply" -eq 1 ]; then label='changes applied'; else label='changes pending'; fi
printf 'Summary: %s %s, %s failed\n' "$changed" "$label" "$failed"
echo 'Not touched: Discord Phoenix app, Discord data, Keychain entries, login credentials.'
if [ "$apply" -eq 0 ]; then
   echo 'No changes made (audit mode). Re-run with --apply to perform the removal.'
elif [ "$failed" -gt 0 ]; then
   exit 1
fi

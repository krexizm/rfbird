#!/bin/sh
# Sunbird removal for Linux. Read-only audit by default; changes only with --apply.
#
#   sh ./sunbird-uninstall.sh                 audit
#   sh ./sunbird-uninstall.sh --apply         remove Sunbird and runtime data
#   sh ./sunbird-uninstall.sh --apply --keep-runtime
#
# Removes: ~/.local/bin/sunbird (only when it is Sunbird's symlink),
# ${XDG_DATA_HOME:-$HOME/.local/share}/sunbird, Sunbird desktop entries, icon,
# autostart entry, a provably stale discord MIME association, and Sunbird
# runtime data under the Discord Phoenix data directory.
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

data_home=${XDG_DATA_HOME:-$HOME/.local/share}
config_home=${XDG_CONFIG_HOME:-$HOME/.config}
data_home=${data_home%/}
config_home=${config_home%/}
sunbird_home=$data_home/sunbird
sunbird_bin=$HOME/.local/bin/sunbird
libdiscord_data=${LIBDISCORD_DATA_DIR:-$data_home/discord-phoenix}
libdiscord_data=${libdiscord_data%/}
runtime_dir=$libdiscord_data/sunbird
applications=$data_home/applications
discord_entry=$applications/com.discord.libdiscord.desktop
sunbird_entry=$applications/sunbird.desktop
gate_entry=$applications/sunbird-gate-only.desktop
icon=$data_home/icons/hicolor/scalable/apps/tools.sunbird.Sunbird.svg
autostart=$config_home/autostart/sunbird.desktop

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
   fi
}

if [ "$apply" -eq 1 ]; then mode=apply; else mode=audit; fi
echo "Sunbird removal for Linux ($mode mode)"
echo "Sunbird home: $sunbird_home"
echo "Sunbird runtime data: $runtime_dir"
echo

# Refuse to apply while Phoenix or the Sunbird launcher is running.
running=
if command -v pgrep >/dev/null 2>&1; then
   for name in sunbird discord-phoenix DiscordDevelopment; do
      if pgrep -x "$name" >/dev/null 2>&1; then
         running="$running $name"
      fi
   done
else
   say NOTE 'pgrep is unavailable; could not check for running Sunbird/Phoenix processes'
fi
if [ -n "$running" ]; then
   say BLOCK "Close these processes first:$running"
   if [ "$apply" -eq 1 ]; then
      echo 'No changes made.'
      exit 1
   fi
   echo 'Audit continues; --apply would stop here.'
   echo
fi

# ~/.local/bin/sunbird: only remove Sunbird's own symlink.
if [ -L "$sunbird_bin" ]; then
   raw=$(readlink -- "$sunbird_bin" 2>/dev/null || true)
   resolved=$(readlink -f -- "$sunbird_bin" 2>/dev/null || true)
   if [ "$raw" = "$sunbird_home/sunbird" ] || [ "$resolved" = "$sunbird_home/sunbird" ]; then
      remove_path "$sunbird_bin"
   else
      say SKIP "$sunbird_bin points to ${raw:-?} (not Sunbird); left unchanged"
   fi
elif [ -e "$sunbird_bin" ]; then
   say WARN "$sunbird_bin is a regular file, not Sunbird's symlink; left unchanged (inspect it manually)"
fi

# Desktop entries. Sunbird overwrites Discord's own entry with a launcher Exec line.
entry_removed=0
if [ -f "$discord_entry" ]; then
   if grep -Fq "$sunbird_home/sunbird" "$discord_entry" 2>/dev/null; then
      entry_removed=1
      remove_path "$discord_entry"
      if [ "$apply" -eq 1 ] && [ -e "$discord_entry" ]; then entry_removed=0; fi
   else
      say OK "$discord_entry does not point to Sunbird; left unchanged"
   fi
else
   entry_removed=1
fi
remove_path "$sunbird_entry"
remove_path "$gate_entry"
remove_path "$icon"
remove_path "$autostart"

# If the overwritten Discord entry is gone, an association naming only that entry is stale.
if [ "$entry_removed" -eq 1 ]; then
   for mimefile in "$config_home/mimeapps.list" "$applications/mimeapps.list"; do
      [ -f "$mimefile" ] || continue
      if grep -Eq '^x-scheme-handler/discord=[[:space:]]*com\.discord\.libdiscord\.desktop;?[[:space:]]*$' "$mimefile"; then
         if [ "$apply" -eq 0 ]; then
            changed=$((changed + 1))
            say WOULD "remove stale discord:// MIME association from $mimefile"
         else
            tmp="$mimefile.sunbird-tmp.$$"
            if awk '!($0 ~ /^x-scheme-handler\/discord=[[:space:]]*com\.discord\.libdiscord\.desktop;?[[:space:]]*$/)' "$mimefile" > "$tmp" &&
               mv -- "$tmp" "$mimefile"; then
               changed=$((changed + 1))
               say DONE "remove stale discord:// MIME association from $mimefile"
            else
               rm -f -- "$tmp" 2>/dev/null || true
               failed=$((failed + 1))
               say FAIL "update $mimefile"
            fi
         fi
      elif grep -Eq '^x-scheme-handler/discord=.*com\.discord\.libdiscord\.desktop' "$mimefile"; then
         say WARN "$mimefile lists com.discord.libdiscord.desktop among other handlers; remove it manually if discord:// links stop working"
      fi
   done
fi

# Launcher home and runtime data.
if [ -e "$sunbird_home" ] || [ -L "$sunbird_home" ]; then
   remove_path "$sunbird_home"
else
   say OK "nothing at $sunbird_home"
fi
if [ -e "$runtime_dir" ]; then
   if [ "$keep_runtime" -eq 1 ]; then
      say SKIP "runtime data kept: $runtime_dir"
   else
      remove_path "$runtime_dir"
   fi
fi

if [ "$apply" -eq 1 ] && [ "$failed" -eq 0 ] && command -v update-desktop-database >/dev/null 2>&1; then
   if [ -d "$applications" ]; then
      update-desktop-database "$applications" >/dev/null 2>&1 || true
   fi
fi

echo
if [ "$apply" -eq 1 ]; then label='changes applied'; else label='changes pending'; fi
printf 'Summary: %s %s, %s failed\n' "$changed" "$label" "$failed"
echo 'Not touched: Discord Phoenix app, Discord data, login credentials, shell profiles.'
if [ "$apply" -eq 0 ]; then
   echo 'No changes made (audit mode). Re-run with --apply to perform the removal.'
elif [ "$failed" -gt 0 ]; then
   exit 1
fi

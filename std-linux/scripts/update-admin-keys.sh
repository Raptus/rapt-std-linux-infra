#!/bin/bash
#
# Replaces the authorized_keys of the admin user with the central public keys.
# Run by secure-access.sh and daily by cron (/etc/cron.d/rsl-admin-keys).
#
# Required in /root/.rslcfg:
#   SSH_ADMIN_USER=<username>
#   SSH_KEYS_URLS=<https url>[,<https url>...]
#
# The existing file stays untouched unless EVERY source delivers valid keys.

source /root/scripts/rsl/common.inc

function fail
{
    echo "ERROR: $1 - authorized_keys left unchanged" >> /dev/stderr
    exit 1
}

test "`id -u`" = "0" || fail "You need to be root"
test -z "$SSH_ADMIN_USER" && fail "SSH_ADMIN_USER is not set in $CFGFILE"
test -z "$SSH_KEYS_URLS" && fail "SSH_KEYS_URLS is not set in $CFGFILE"

admin_home="`getent passwd "$SSH_ADMIN_USER" | cut -f6 -d:`"
test -d "$admin_home" || fail "No home for user $SSH_ADMIN_USER found"

workdir="`mktemp -d`" || fail "Cannot create temporary directory"
trap 'rm -rf "$workdir"' EXIT

echo "# Managed by update-admin-keys.sh - local changes will be overwritten" > "$workdir/all"

for url in `echo "$SSH_KEYS_URLS" | tr ',' ' '`
do
    case "$url" in
        https://*) ;;
        *) fail "Not an https URL: $url" ;;
    esac

    curl --fail --silent --show-error --proto '=https' --max-time 30 --retry 3 \
         -o "$workdir/raw" "$url" || fail "Download failed: $url"

    # Only real key lines count: ssh-keygen would accept commented-out keys too
    tr -d '\r' < "$workdir/raw" | grep -vE '^[[:space:]]*(#|$)' > "$workdir/keys"
    test -s "$workdir/keys" || fail "No keys in $url"

    while IFS= read -r line
    do
        echo "$line" > "$workdir/line"
        ssh-keygen -l -f "$workdir/line" > /dev/null 2>&1 || fail "Invalid key line in $url"
    done < "$workdir/keys"

    echo "### keys from ${url##*/} ###" >> "$workdir/all"
    cat "$workdir/keys" >> "$workdir/all"
done

admin_group="`id -gn "$SSH_ADMIN_USER"`"
install -d -m 0700 -o "$SSH_ADMIN_USER" -g "$admin_group" "$admin_home/.ssh" || fail "Cannot create $admin_home/.ssh"

# Write next to the target and rename, so sshd never sees a partial file
install -m 0600 -o "$SSH_ADMIN_USER" -g "$admin_group" "$workdir/all" "$admin_home/.ssh/authorized_keys.new" || fail "Cannot write keys"
mv -f "$admin_home/.ssh/authorized_keys.new" "$admin_home/.ssh/authorized_keys" || fail "Cannot replace keys"
if test -x /usr/sbin/restorecon
then
    /usr/sbin/restorecon -R "$admin_home/.ssh" > /dev/null 2>&1
fi

exit 0

# eof

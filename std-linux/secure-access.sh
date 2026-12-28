#!/bin/bash
#
# Secures the administrative access. Run manually after the bootstrap reboot:
#   - creates the admin user with password-protected "sudo su"
#   - installs the central public keys and refreshes them daily
#   - disables SSH root login and SSH password authentication
#
# Interactive on purpose: a wrong step can lock you out. Safe to run again.

source /root/scripts/rsl/common.inc

SSHD_DROPIN="/etc/ssh/sshd_config.d/00-rsl-access.conf"
SUDOERS_FILE="/etc/sudoers.d/90-rsl-admin"
CLOUD_SUDOERS="/etc/sudoers.d/90-cloud-init-users"
CRON_FILE="/etc/cron.d/rsl-admin-keys"
KEYS_SCRIPT="$STD_PATH/scripts/update-admin-keys.sh"
BACKUPDIR="$STATEDIR/secure-access"

function fail
{
    echo "ERROR: $1" >> /dev/stderr
    exit 1
}

function rollbackSshd
{
    rm -f "$SSHD_DROPIN"
    if test -f "$BACKUPDIR/sshd-dropin"
    then
        cp -p "$BACKUPDIR/sshd-dropin" "$SSHD_DROPIN"
    fi
    systemctl reload sshd
    echo "### SSH settings rolled back"
}

test "`id -u`" = "0" || fail "You need to be root"
checkInstall
checkBootstrapped

if test -z "$SSH_ADMIN_USER" || test -z "$SSH_KEYS_URLS"
then
    echo "Missing settings in $CFGFILE:" >> /dev/stderr
    echo "    SSH_ADMIN_USER=<username>" >> /dev/stderr
    echo "    SSH_KEYS_URLS=<https url>[,<https url>...]" >> /dev/stderr
    exit 1
fi
echo "$SSH_ADMIN_USER" | grep -qE '^[a-z_][a-z0-9_.-]*$' || fail "Invalid SSH_ADMIN_USER"
test "$SSH_ADMIN_USER" = "root" && fail "SSH_ADMIN_USER must not be root"

echo "### Securing admin access for user $SSH_ADMIN_USER"
echo "    Keep this session open until the script has finished!"
askConfirmation

mkdir -p "$BACKUPDIR"
chmod go= "$BACKUPDIR"

echo "### Setting up user"
if ! id -u "$SSH_ADMIN_USER" > /dev/null 2>&1
then
    useradd -m "$SSH_ADMIN_USER" || fail "Cannot create user $SSH_ADMIN_USER"
fi

# "PS" on Rocky 9, "P" on Rocky 10
pwstate="`LC_ALL=C passwd -S "$SSH_ADMIN_USER" | awk '{print $2}'`"
if test "$pwstate" != "PS" && test "$pwstate" != "P"
then
    echo "    Set a password (needed for sudo) and save it in the password manager."
    passwd "$SSH_ADMIN_USER" || fail "Password not set"
fi

echo "### Installing public keys"
"$KEYS_SCRIPT" || fail "No valid public keys, SSH settings not changed"

echo "### Setting up sudo"
echo "$SSH_ADMIN_USER ALL=(root) /usr/bin/su" > "$TEMPDIR/rsl-admin.sudoers"
visudo -c -q -f "$TEMPDIR/rsl-admin.sudoers" || fail "Invalid sudoers file"
install -m 0440 -o root -g root "$TEMPDIR/rsl-admin.sudoers" "$SUDOERS_FILE" || fail "Cannot write $SUDOERS_FILE"
rm -f "$TEMPDIR/rsl-admin.sudoers"

echo "### Setting up daily key update"
cat > "$CRON_FILE" << EOT
MAILTO=$ADMIN_EMAIL
12 3 * * * root $KEYS_SCRIPT
EOT
chmod 0644 "$CRON_FILE"

echo
echo "### Test now in a SECOND terminal:"
echo "    1. ssh $SSH_ADMIN_USER@$HNFULL (with your key)"
echo "    2. sudo su"
echo "    Continue only if both worked."
askConfirmation

echo "### Disabling SSH root login and password authentication"
rm -f "$BACKUPDIR/sshd-dropin"
if test -f "$SSHD_DROPIN"
then
    cp -p "$SSHD_DROPIN" "$BACKUPDIR/sshd-dropin"
fi

# sshd uses the first value it finds, hence the 00- prefix: it wins over
# 01-permitrootlogin.conf, 50-cloud-init.conf and sshd_config itself.
cat > "$SSHD_DROPIN" << EOT
# Managed by secure-access.sh
PermitRootLogin no
PasswordAuthentication no
KbdInteractiveAuthentication no
PubkeyAuthentication yes
EOT
chmod 0600 "$SSHD_DROPIN"

if ! sshd -t
then
    rollbackSshd
    fail "sshd configuration is invalid"
fi

effective="`sshd -T 2> /dev/null`"
for setting in "permitrootlogin no" "passwordauthentication no" "kbdinteractiveauthentication no" "pubkeyauthentication yes"
do
    if ! echo "$effective" | grep -qx "$setting"
    then
        rollbackSshd
        fail "Setting not effective: $setting (check the Include line in /etc/ssh/sshd_config)"
    fi
done

if ! systemctl reload sshd
then
    rollbackSshd
    fail "Cannot reload sshd"
fi

echo
echo "### Test again in a NEW terminal: login as $SSH_ADMIN_USER and sudo su"
echo "    Did it work? Anything but y rolls the SSH settings back. [y/n]"
read YESNO
if test "$YESNO" != "y"
then
    rollbackSshd
    exit 1
fi

echo "### Removing old access"
if test -s /root/.ssh/authorized_keys
then
    mv /root/.ssh/authorized_keys "$BACKUPDIR/root-authorized_keys.`date +%Y%m%d-%H%M%S`"
fi
if test -f "$CLOUD_SUDOERS"
then
    mv "$CLOUD_SUDOERS" "$BACKUPDIR/90-cloud-init-users.`date +%Y%m%d-%H%M%S`"
fi

echo "### Done"
echo "    Old root keys and cloud-init sudo rules (if any): $BACKUPDIR"
echo "    Still to do: change the root password and save it in the password manager."

# eof

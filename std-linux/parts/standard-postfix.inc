echo "### Setting up postfix"

# Needed for smtp auth
dnf -y install postfix cyrus-sasl-plain postfix-lmdb >> $LOGFILE 2>&1

mv /etc/postfix/main.cf /etc/postfix/main.cf.ORIG
cp $STD_PATH/configs/etc-postfix/main.cf /etc/postfix/main.cf

mv /etc/aliases /etc/aliases.ORIG
cat > /etc/aliases << EOF
# See man 5 aliases for format
postmaster:    root
root:          $ADMIN_EMAIL
EOF

newaliases >> $LOGFILE 2>&1

# Current defaults instead of the backwards-compatible ones
if test "$ROCKY_MAJOR" = "9"
then
    postconf compatibility_level=2
else
    postconf compatibility_level=3.6
fi

systemctl enable postfix >> $LOGFILE 2>&1

# eof

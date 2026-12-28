echo "### Setting up ntp"
timedatectl set-timezone Europe/Zurich >> $LOGFILE 2>&1
dnf -y install chrony >> $LOGFILE 2>&1
sed -i -r 's/^pool .*$/pool ch.pool.ntp.org iburst/' /etc/chrony.conf
systemctl enable chronyd >> $LOGFILE 2>&1
systemctl restart chronyd >> $LOGFILE 2>&1

# eof

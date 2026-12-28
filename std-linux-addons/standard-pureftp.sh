#!/bin/bash

echo "### Setting up pure-ftpd (disabled per default)"

OLDDIR="`pwd`"
cd /root/scripts/rsl
git pull >> /dev/null
source /root/scripts/rsl/common.inc
dnf -y install pure-ftpd

mv /etc/pure-ftpd/pure-ftpd.conf /etc/pure-ftpd/pure-ftpd.conf.ORIG
cp $ADN_PATH/configs/etc-pure-ftpd/pure-ftpd.conf /etc/pure-ftpd/pure-ftpd.conf

# TLS certificate (certificate and key in one file)
( umask 077; cat /etc/ssl/selfsigned_$HNFULL/$HNFULL.pem /etc/ssl/selfsigned_$HNFULL/$HNFULL.key > /etc/pure-ftpd/pure-ftpd.pem )

touch /etc/pure-ftpd/pureftpd.passwd
chmod u=+rw,go= /etc/pure-ftpd/pureftpd.passwd
pure-pw mkdb

chmod -x /usr/lib/systemd/system/pure-ftpd.service

systemctl disable pure-ftpd
echo "### run \"systemctl enable --now pure-ftpd\" to enable the service"

# eof

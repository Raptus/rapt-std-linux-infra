echo "### Setting up security"

mv /etc/security/limits.conf /etc/security/limits.conf.ORIG
cp $STD_PATH/configs/etc-security/limits.conf /etc/security/limits.conf

sed -i -r "s/^SELINUX=.*/SELINUX=permissive/g" /etc/selinux/config
sed -i -r "s/(^Defaults.*requiretty)/\#\1/g" /etc/sudoers

# Self-signed certificate, used by every new site until a real one is installed
SSL_CERT_DIR="/etc/ssl/selfsigned_$HNFULL"
mkdir -p "$SSL_CERT_DIR"
openssl req -x509 -newkey rsa:2048 -nodes -sha256 -days 3650 \
        -subj "/CN=`echo "$HNFULL" | cut -c1-64`" -addext "subjectAltName=DNS:$HNFULL" \
        -keyout "$SSL_CERT_DIR/$HNFULL.key" -out "$SSL_CERT_DIR/$HNFULL.pem" >> $LOGFILE 2>&1
chmod u=rw,go= "$SSL_CERT_DIR/$HNFULL.key"

echo "### Disabling Cockpit"

systemctl stop cockpit >> $LOGFILE 2>&1
systemctl disable cockpit >> $LOGFILE 2>&1

# eof

echo "### Setting up system defaults"

dnf -y install dnf-automatic >> $LOGFILE 2>&1
systemctl enable --now dnf-automatic.timer >> $LOGFILE 2>&1

sed -i -r "s/(^emit_via = )stdio/\1email/g" /etc/dnf/automatic.conf
sed -i -r "s/(^upgrade_type = )default/\1security/g" /etc/dnf/automatic.conf
sed -i -r "s/(^apply_updates = )no/\1yes/g" /etc/dnf/automatic.conf
sed -i -r "s/(^email_from = ).*$/\1root@$HNFULL/g" /etc/dnf/automatic.conf
sed -i -r "s/(^email_to = ).*$/\1$ADMIN_EMAIL/g" /etc/dnf/automatic.conf

# Nur die 2 neuesten Kernel behalten, damit /boot nicht volläuft.
sed -i -r "s/(^installonly_limit=).*/\12/g" /etc/dnf/dnf.conf
grep -q "^installonly_limit=" /etc/dnf/dnf.conf || echo "installonly_limit=2" >> /etc/dnf/dnf.conf

sed -i -r "s/(^GRUB_TIMEOUT=).*/\13/g" /etc/default/grub
grub2-mkconfig -o /boot/grub2/grub.cfg >> $LOGFILE 2>&1

sed -i -r "s/(^CREATE_MAIL_SPOOL=).*/\1no/g" /etc/default/useradd

# eof

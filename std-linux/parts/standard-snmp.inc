echo "### Setting up snmp"
dnf -y install net-snmp >> $LOGFILE 2>&1

mv /etc/snmp/snmpd.conf /etc/snmp/snmpd.conf.ORIG
sed -r "s/HOSTMASTER/$ADMIN_EMAIL/g" $STD_PATH/configs/etc-snmp/snmpd.conf > /etc/snmp/snmpd.conf
chmod u=rw,go= /etc/snmp/snmpd.conf

# No default community: snmpd only runs if SNMP_COMMUNITY and OUR_IPS are set
# in /root/.rslcfg, and it only answers these addresses.
if ! test -z "$SNMP_COMMUNITY" && ! test -z "$OUR_IPS_SPACED"
then
    echo "" >> /etc/snmp/snmpd.conf
    for oip in 127.0.0.1 $OUR_IPS_SPACED
    do
        echo "com2sec notConfigUser $oip $SNMP_COMMUNITY" >> /etc/snmp/snmpd.conf
    done
    systemctl enable snmpd.service >> $LOGFILE 2>&1
else
    echo "    SNMP_COMMUNITY or OUR_IPS not set, snmpd stays disabled"
    systemctl disable snmpd.service >> $LOGFILE 2>&1
fi

# eof

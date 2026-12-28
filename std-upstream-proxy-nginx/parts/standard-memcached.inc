echo "### Setting up memcached (disabled per default)"
installPackages memcached libmemcached python3-memcached

sed -i -r "s/(^CACHESIZE=\").*(\")/\1128\2/g" /etc/sysconfig/memcached

systemctl disable memcached >> $LOGFILE 2>&1

# eof

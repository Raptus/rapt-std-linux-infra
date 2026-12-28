echo "### Setting up php base"

dnf -y install https://dl.fedoraproject.org/pub/epel/epel-release-latest-$ROCKY_MAJOR.noarch.rpm >> $LOGFILE 2>&1
dnf -y install dnf-utils https://rpms.remirepo.net/enterprise/remi-release-$ROCKY_MAJOR.rpm >> $LOGFILE 2>&1

phpvers="$DEFAULT_PHP"

/root/scripts/rsl/std-webserver-nginx/util/install-php.sh $phpvers >> $LOGFILE 2>&1

installPackages aspell-en

mkdir -p /etc/php
cp -RT $WEB_PATH/configs/etc-php/conf.d /etc/php/conf.d

cp $WEB_PATH/configs/etc-logrotate.d/php-fpm_sites /etc/logrotate.d/php-fpm_sites

systemctl disable $phpvers-php-fpm.service

#eof

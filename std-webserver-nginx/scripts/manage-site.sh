#!/bin/bash

source /root/scripts/rsl/common.inc

function enablePHP()
{
    site=$1
    if test "`systemctl is-active php-fpm_$site.service`" = "active"
    then
        echo "PHP-FPM pool for $site is already enabled" >>/dev/stderr
        exit 1
    else
        systemctl enable /etc/systemd/system/php-fpm_$site.service
        systemctl start php-fpm_$site.service
        systemctl status php-fpm_$site.service
        $WEB_PATH/scripts/update-static.sh
        echo "PHP-FPM pool for $site is now started and enabled"
    fi
}

function disablePHP()
{
    site=$1
    if test "`systemctl is-active php-fpm_$site.service`" = "inactive"
    then
        echo "PHP-FPM pool for $site is already disabled" >>/dev/stderr
        exit 1
    else
        systemctl stop php-fpm_$site.service
        systemctl disable php-fpm_$site.service
        $WEB_PATH/scripts/update-static.sh
        echo "PHP-FPM pool for $site is now stopped and disabled"
    fi
}

function enableSite()
{
    site=$1
    if test -L /etc/nginx/sites-enabled/$site.conf
    then
        echo "Site $site is already enabled." >>/dev/stderr
        exit 1
    else
        ln -s /home/sites/$site/conf/nginx.conf /etc/nginx/sites-enabled/$site.conf
        systemctl reload nginx.service
        $WEB_PATH/scripts/update-static.sh
        echo "Nginx configuration for $site enabled"
    fi
}

function disableSite()
{
    site=$1
    if ! test -L /etc/nginx/sites-enabled/$site.conf
    then
        echo "Site $site is already disabled." >>/dev/stderr
        exit 1
    else
        rm -f /etc/nginx/sites-enabled/$site.conf
        systemctl reload nginx.service
        $WEB_PATH/scripts/update-static.sh
        if ! test "`systemctl is-active php-fpm_$site.service`" = "inactive"
        then
            disablePHP $site
        fi
        echo "Nginx configuration for $site disabled"
    fi
}

function stopContainers()
{
    site=$1
    if test -f /home/sites/$site/app/compose.yml
    then
        if ! /home/sites/$site/scripts/app.sh down
        then
            echo "Stopping the containers of $site failed. Aborting." >>/dev/stderr
            exit 1
        fi
    fi
}

function deleteSite()
{
    site=$1
    uid="`stat -c %U /home/sites/$site`"

    echo "The site $site will be deleted, if you confirm now"
    echo "Are you sure? [y/n] "
    read YESNO
    test "$YESNO" = "y" || { echo "Deletion aborted!"; exit 1; }
    echo

    # stop the containers of a container site, abort on failure
    stopContainers $site

    if test -L /etc/nginx/sites-enabled/$site.conf
    then
        disableSite $site
    fi

    # remove FTP account
    if command -v pure-pw > /dev/null 2>&1 && test -f /etc/pure-ftpd/pureftpd.passwd
    then
        # Field 6 is the home directory. Compare the whole path, otherwise the
        # accounts of www.example.com are removed together with example.com
        ftpusers="`awk -F: -v dir="/home/sites/$site/" 'index($6 "/", dir) == 1 {print $1}' /etc/pure-ftpd/pureftpd.passwd`"
        for fu in $ftpusers
        do
            echo "Removing FTP account $fu"
            pure-pw userdel $fu
        done
        pure-pw mkdb
    fi

    # stop php also if the site itself was already disabled
    systemctl disable --now php-fpm_$site.service > /dev/null 2>&1

    # del site
    echo -n "Removing site files in /home/sites/$site ... "
    rm -Rf /home/sites/$site
    echo "done"

    # del unix account
    echo -n "Removing unix account $uid ... "
    userdel $uid
    echo "done"

    # del php-fpm pool
    echo -n "Removing php-fpm pool for site $site ... "
    rm -f /etc/systemd/system/php-fpm_$site.service
    systemctl daemon-reload
    echo "done"

    $WEB_PATH/scripts/update-static.sh

    echo
    echo "ATTENTION: Databases are NOT being deleted. Please do this manually!"
    echo
}

function archiveSite()
{
    site=$1
    tstamp="`date +%Y%m%d-%H%M%S`"
    archf="/home/archived/$site-$tstamp.tar.gz"
    olddir="`pwd`"
    cd /home/sites

    # stop the containers first, so the copy of data/ is consistent
    stopContainers $site

    echo -n "Archiving $site to tarball $archf ... "
    # Never delete the site if the archive is incomplete
    # (tar returns 1 if a log file grew while reading, that is not an error)
    ( umask 077; tar cpfz "$archf.part" "$site" )
    if test $? -gt 1 || ! gzip -t "$archf.part"
    then
        rm -f "$archf.part"
        echo "Archiving failed. The site has NOT been deleted." >>/dev/stderr
        exit 1
    fi
    mv "$archf.part" "$archf"
    echo "done"

    echo
    deleteSite $1
}

function setPHPVer()
{
    phpver=$1
    site=$2

    if ! $WEB_PATH/util/install-php.sh $phpver || ! test -x /opt/$phpver/sbin/php-fpm
    then
        echo "Installation of $phpver failed. The site was not changed." >>/dev/stderr
        exit 1
    fi

    ### PHP Compose
        
    cfile="/home/sites/$site/scripts/composer.sh"

    if test -f $cfile; then
        rm $cfile
    fi

    touch $cfile

    echo '#!/bin/bash' >> $cfile
    echo '/opt/'"$phpver"'/bin/php /opt/'"$phpver"'/opt/composer/bin/composer.phar "$@"' >> $cfile
    echo '# eof' >> $cfile
        
    chmod +x $cfile
        
    ### PHP-CLI

    ln -sfn /opt/$phpver /home/sites/$site/conf/php-cli/php

    ### PHP-FPM

    ln -sfn /opt/$phpver /home/sites/$site/conf/php-fpm/php

    echo "Switched PHP FPM and CLI for site $site to PHP ${phpver}."
    echo
    echo "In order to activate, the FPM-Pool must be stopped and then started (restart is not enough)"
    echo ""
    echo "systemctl stop php-fpm_$site.service"
    echo "systemctl start php-fpm_$site.service"
    echo
}

function enablePHPNginxPool()
{
    site=$1
    CONFDIR="/home/sites/$site/conf"
    TEMPLPATH="$WEB_PATH/templates"

    if grep "php-fpm-nginx.sock" $CONFDIR/php-fpm/php-fpm.conf &> /dev/null
    then
        echo "Additional PHP-FPM Pool already enabled"
        exit 1
    else
        echo "Adding additional PHP-FPM Pool configuration"
        sed "s/SITE_NAME/$site/g" $TEMPLPATH/php-fpm-nginx-pool.template >> $CONFDIR/php-fpm/php-fpm.conf
    fi

    if test "`systemctl is-active php-fpm_$site.service`" = "inactive"
    then
        echo "PHP-FPM pool for $site is inactive" >>/dev/stderr
        exit 1
    else
        echo "Restarting PHP-FPM Pool"
        systemctl stop php-fpm_$site.service
        systemctl start php-fpm_$site.service
    fi
}

echo
if test $# -ge 2 && ! test -z "$1" && ! test -z "$2"
then
    checkSiteName "$1"
    if ! test -d /home/sites/$1
    then
        echo "Site $1 does not exist." >>/dev/stderr
        echo "Aborting."
        exit 1
    fi

    case $2 in
        site-enable)     enableSite $1
        ;;
        site-disable)    disableSite $1
        ;;
        site-delete)     deleteSite $1
        ;;
        site-archive)    archiveSite $1
        ;;
        php-enable)      enablePHP $1
        ;;
        php-disable)     disablePHP $1
        ;;
        php-set)
            if test -z "$3"
            then
                echo "Usage: $0 <domain.tld> php-set <php-version>   (e.g. php84)" >>/dev/stderr
                exit 1
            fi
            setPHPVer "$3" $1
        ;;
        php-enable-nginx-pool)  enablePHPNginxPool $1
        ;;
        waf-enable)
            if test -z "$3"
            then
                echo "Usage: $0 <domain.tld> waf-enable <provider> [--mode=enforce|realip] [--dry-run]" >>/dev/stderr
                exit 1
            fi
            SITE_ARG="$1"
            shift 2
            $WEB_PATH/scripts/manage-waf.sh enable "$SITE_ARG" "$@"
        ;;
        waf-disable)
            SITE_ARG="$1"
            shift 2
            $WEB_PATH/scripts/manage-waf.sh disable "$SITE_ARG" "$@"
        ;;
        waf-status)
            $WEB_PATH/scripts/manage-waf.sh status "$1"
        ;;
        *)
            echo "Unknown action specified." >>/dev/stderr
            echo
            exit 1
        ;;
    esac

else
    echo "Usage: $0 <domain.tld> <action>"
    echo
    echo "Available actions:"
    echo "                       site-enable            enables the site"
    echo "                       site-disable           disables the site, but leaves everything intact"
    echo "                       site-delete            deletes the site (including FTP, but not databases)"
    echo "                       site-archive           archives and then deletes the site"
    echo "                       php-enable             enables the PHP backend"
    echo "                       php-disable            disables the PHP backend"
    echo "                       php-set <version>      switch to the given PHP version for cli and fpm (e.g. php84)"
    echo "                       php-enable-nginx-pool  enable separate PHP-FPM Pool running as nginx user rather than host owner"
    echo "                       waf-enable <provider> [--mode=enforce|realip] [--dry-run]"
    echo "                                              enable WAF protection (injects waf.conf hook into existing sites)"
    echo "                       waf-disable            disable WAF protection for the site"
    echo "                       waf-status             show current WAF configuration status for the site"
fi
echo

# eof

#!/bin/bash

source /root/scripts/rsl/common.inc
TEMPLPATH="$WEB_PATH/templates"
ADMINTMPL="default-admin-site"

PORTBASE="10010"
PORTSIZE="9"
PORTFILE="/var/rsl/state/last-port-offset"
PORT=""
SSL_CERT_HOSTNAME="`hostname`"

# Copies the files of a template's site directory (templates/nginx-site-<template>-site/)
# into the site root. Existing files are never overwritten.
# Placeholders: SITE_NAME, SITE_SLUG, UID_NAME, UID_NUMBER, GID_NUMBER, SITE_PORT_0..SITE_PORT_9
function copySiteFiles()
{
        srcdir=$1
        site=$2
        uid=$3
        portbase=$4
        sitedir="/home/sites/$site"
        slug="`echo $site | tr '.' '-'`"
        uidnum="`id -u $uid`"
        gidnum="`getent group nginx | cut -d: -f3`"

        portexpr=""
        for n in 0 1 2 3 4 5 6 7 8 9
        do
            portexpr="$portexpr -e s/SITE_PORT_$n/$((portbase+n))/g"
        done

        for src in `cd "$srcdir" && find . -type f | sed 's|^\./||'`
        do
            dst="$sitedir/$src"
            if test -e "$dst"
            then
                continue
            fi
            mkdir -p "`dirname $dst`"
            sed -e "s/SITE_NAME/$site/g" \
                -e "s/SITE_SLUG/$slug/g" \
                -e "s/UID_NAME/$uid/g" \
                -e "s/UID_NUMBER/$uidnum/g" \
                -e "s/GID_NUMBER/$gidnum/g" \
                $portexpr \
                "$srcdir/$src" > "$dst"
            if test -x "$srcdir/$src"
            then
                chmod +x "$dst"
            fi
            echo "Created $dst"
        done
}

function updateConfig()
{
        site=$1
        template=$2
        uid="s_$site"

        if ((${#uid} > 32 ))
        then
            echo "Site name too long to map to uid/gid."
            uuid="`uuid -v1 | cut -f1 -d-`"
            uid="s_`echo ${site:0:15}`_$uuid"
            echo "Adopted uid/gid will be: $uid"
        fi

        if test -z "`getent passwd $uid`"
        then
            echo "Creating unix account $uid"
            useradd -d /home/sites/$site -g nginx --shell /bin/false --no-create-home --no-log-init $uid
        fi

        if ! test -d /home/sites/$site
        then
            mkdir -p /home/sites/$site/{auth,cache,conf,pub,run,scripts,ssl}
            mkdir -p /home/sites/$site/conf/{php-cli,php-fpm}
            mkdir -p /home/sites/$site/pub/{error-page,install,httpdocs,log,scripts,sessions,tmp}
            mkdir -p /home/sites/$site/pub/tmp/fcgi

            ln -s /home/sites/$site/pub/httpdocs /home/sites/$site/
            ln -s /etc/ssl/selfsigned_$SSL_CERT_HOSTNAME/$SSL_CERT_HOSTNAME.pem /home/sites/$site/ssl/package.pem
            ln -s /etc/ssl/selfsigned_$SSL_CERT_HOSTNAME/$SSL_CERT_HOSTNAME.key /home/sites/$site/ssl/private.key
        fi

        CONFDIR="/home/sites/$site/conf"
        if ! test -f $CONFDIR/ports.txt
        then
            if ! test -f $PORTFILE
            then
                PORT=$PORTBASE
            else
                PORT="`cat $PORTFILE`"
                PORT=$((PORT+PORTSIZE+1))
            fi
            if ! test -z "$PORT"
            then
                TXT="Reserved $PORTSIZE ports ($PORT:$((PORT+PORTSIZE)))"
                echo $TXT > $CONFDIR/ports.txt
                echo $PORT > $PORTFILE
                echo $TXT
            else
                echo "Failed to obtain a port for this site!" >>/dev/stderr
                exit 1
            fi
        fi

        if ! test -f $CONFDIR/nginx.conf
        then
            ALLOW_LINES=""
            for oip in $OUR_IPS_SPACED
            do
                ALLOW_LINES="$ALLOW_LINES        allow                   $oip;\n"
            done
            sed "s/SITE_NAME/$site/g" $NGINX_TEMPL > $CONFDIR/nginx.conf.IN.1
            sed "s/PHPFPM_PORT/$PORT/g" $CONFDIR/nginx.conf.IN.1 > $CONFDIR/nginx.conf.IN.2
            sed "s|OUR_ALLOW_IPS|$ALLOW_LINES|g" $CONFDIR/nginx.conf.IN.2 > $CONFDIR/nginx.conf
            rm -f $CONFDIR/nginx.conf.IN.*
        fi

        for DIR in $NGINX_DIR
        do
            if test -d $DIR
            then
                d="$(basename -- $DIR)"
                d="${d/nginx-site-$2-/}"
                # The site directory is handled by copySiteFiles
                if test "$d" = "site"
                then
                    continue
                fi
                if ! test -d $CONFDIR/$d
                then
                    mkdir $CONFDIR/$d
                fi
                for FILE in $DIR/*.conf
                do
                    if test -f "$FILE"
                    then
                        f="$(basename -- $FILE)"
                        sed "s/SITE_NAME/$site/g" "$FILE" > "$CONFDIR/$d/$f"
                    fi
                done
            fi
        done

        SITE_FILES="$TEMPLPATH/nginx-site-$2-site"
        if test -d "$SITE_FILES"
        then
            # First port of the block reserved for this site, also on re-runs
            portbase="`sed -r -n 's/.*\(([0-9]+):[0-9]+\).*/\1/p' $CONFDIR/ports.txt`"
            if test -z "$portbase"
            then
                echo "Cannot read the port block from $CONFDIR/ports.txt" >>/dev/stderr
                exit 1
            fi
            copySiteFiles "$SITE_FILES" "$site" "$uid" "$portbase"
        fi

        if ! test -f $CONFDIR/nginx-rewrites.conf
        then
            cp $TEMPLPATH/nginx-rewrites.conf $CONFDIR/
        fi

        mkdir -p $CONFDIR/nginx
        if ! test -f $CONFDIR/nginx/waf.conf
        then
            cat > $CONFDIR/nginx/waf.conf <<'EOF'
# WAF protection is disabled for this site.
# Enable via: manage-site.sh <domain> waf-enable <provider> [--mode=enforce|realip]
EOF
        fi

        ln -s /opt/$DEFAULT_PHP $CONFDIR/php-cli/php
        ln -s /opt/$DEFAULT_PHP $CONFDIR/php-fpm/php
        
        ### PHP Compose
        
        cfile="/home/sites/$site/scripts/composer.sh"

        if test -f $cfile; then
            rm $cfile
        fi

        touch $cfile

        echo '#!/bin/bash' >> $cfile
        echo '/opt/'"$DEFAULT_PHP"'/bin/php /opt/'"$DEFAULT_PHP"'/opt/composer/bin/composer.phar $@' >> $cfile
        echo '# eof' >> $cfile
        
        chmod +x $cfile
        
        ### PHP-CLI

        if ! test -f $CONFDIR/php-cli/php.ini
        then
            sed "s/SITE_NAME/$site/g" $TEMPLPATH/php-cli.ini.template > $CONFDIR/php-cli/php.ini
            ln -s /etc/php/conf.d /home/sites/$site/conf/php-cli/php-conf.d
        fi

        if ! test -f /home/sites/$site/scripts/php-cli.sh
        then
            sed "s/SITE_NAME/$site/g" $TEMPLPATH/php-cli.sh.template > /home/sites/$site/scripts/php-cli.sh
        fi

        ### PHP-FPM

        if ! test -f $CONFDIR/php-fpm/php.ini
        then
            sed "s/SITE_NAME/$site/g" $TEMPLPATH/php-fpm.ini.template > $CONFDIR/php-fpm/php.ini
            ln -s /etc/php/conf.d /home/sites/$site/conf/php-fpm/php-conf.d
        fi

        if ! test -f /home/sites/$site/scripts/php-fpm.sh
        then
            sed "s/SITE_NAME/$site/g" $TEMPLPATH/php-fpm.sh.template > /home/sites/$site/scripts/php-fpm.sh
        fi

        if ! test -f /etc/systemd/system/php-fpm_$site.service
        then
            sed "s/SITE_NAME/$site/g" $TEMPLPATH/php-fpm-systemd-unit.template > /etc/systemd/system/php-fpm_$site.service
            systemctl daemon-reload
        fi

        if ! test -f $CONFDIR/php-fpm/php-fpm.conf
        then
            echo "Creating PHP-FPM pool configuration"
            sed "s/SITE_NAME/$site/g" $TEMPLPATH/php-fpm-pool.template > $CONFDIR/php-fpm/php-fpm.conf.IN.1
            sed "s/UID_NAME/$uid/g" $CONFDIR/php-fpm/php-fpm.conf.IN.1 > $CONFDIR/php-fpm/php-fpm.conf.IN.2
            sed "s/PHPFPM_PORT/$PORT/g" $CONFDIR/php-fpm/php-fpm.conf.IN.2 > $CONFDIR/php-fpm/php-fpm.conf
            rm -f $CONFDIR/php-fpm/php-fpm.conf.IN.*
        fi

        chown $uid:nginx /home/sites/$site
        $WEB_PATH/scripts/reset-access-rights.sh $site >> $LOGFILE

        # Container app: compose.yml and .env hold secrets, root only
        if test -d /home/sites/$site/app
        then
            chown -R root:root /home/sites/$site/app
            chmod u=rwx,go= /home/sites/$site/app
            find /home/sites/$site/app -type f -exec chmod u=rw,go= {} \;
        fi

        if test "$template" = "$ADMINTMPL"
        then
            ln -s /home/sites/$site /home/ADMIN-SITE
        elif test -f /home/sites/$site/scripts/app.sh
        then
            echo
            echo "ATTENTION"
            echo "1. Put the compose file of the app to /home/sites/$site/app/compose.yml"
            echo "   and the secrets of the app to app/.env (ports and site user: app/rsl.env)"
            echo "2. Check the routes in /home/sites/$site/conf/nginx-routes.conf"
            echo "3. Start the containers: /home/sites/$site/scripts/app.sh up"
            echo "4. Activate the site: $WEB_PATH/scripts/manage-site.sh $site site-enable"
            echo
        else
            echo
            echo "ATTENTION"
            echo "In order to activate the site, use the following command:"
            echo "$WEB_PATH/scripts/manage-site.sh $site site-enable"
            echo
            echo "If you need PHP in this site, you need to enable it manually:"
            echo "$WEB_PATH/scripts/manage-site.sh $site php-enable"
            echo
        fi

        $WEB_PATH/scripts/update-static.sh
}

echo
if test $# -ge 2 && (! test -z "$1" || ! test -z "$2")
then
        NGINX_TEMPL="$TEMPLPATH/nginx-site-$2.template"
        NGINX_DIR="$TEMPLPATH/nginx-site-$2-*"
        if ! test -f "$NGINX_TEMPL"
        then
            echo "Cannot find template $2" >>/dev/stderr
            exit 1
        fi

        if test "$2" = "$ADMINTMPL" && test -L "/home/ADMIN-SITE"
        then
            echo "There can only be one default admin site per host!" >>/dev/stderr
            echo "Do you know what you are doing?" >>/dev/stderr
            exit 1
        fi

        updateConfig $1 $2
else
    echo "Usage: $0 <domain.tld> <template>"
    echo
    echo "Available templates:"
    ls -1 $TEMPLPATH/nginx-site-*.template | perl -pe "s/.*nginx-site-(.*).template/\1/"
    echo
fi
echo

# eof

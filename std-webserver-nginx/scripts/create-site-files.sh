#!/bin/bash
###
### Copies the files of templates/site-<template>/ into /home/sites/<domain>/.
### Called by create-site.sh. Existing files are never overwritten.
###
### Placeholders: SITE_NAME, SITE_SLUG (domain with - instead of .), UID_NAME,
###               UID_NUMBER, GID_NUMBER (group nginx), SITE_PORT_0..SITE_PORT_9
###

source /root/scripts/rsl/common.inc

if test -z "$1" || test -z "$2"
then
    echo "Usage: $0 <domain.tld> <template>"
    exit 1
fi

site="$1"
srcdir="$WEB_PATH/templates/site-$2"
sitedir="/home/sites/$site"

if ! test -d "$srcdir" || ! test -d "$sitedir"
then
    echo "Cannot find $srcdir or $sitedir" >>/dev/stderr
    exit 1
fi

# First port of the block reserved for this site
portbase="`sed -r -n 's/.*\(([0-9]+):[0-9]+\).*/\1/p' $sitedir/conf/ports.txt`"
if test -z "$portbase"
then
    echo "Cannot read the port block from $sitedir/conf/ports.txt" >>/dev/stderr
    exit 1
fi

uid="`stat -c %U $sitedir`"
uidnum="`id -u $uid`"
gidnum="`getent group nginx | cut -d: -f3`"
slug="`echo $site | tr '.' '-'`"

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

# Container app: compose.yml and env files hold secrets, root only
if test -d "$sitedir/app"
then
    chown -R root:root "$sitedir/app"
    chmod u=rwx,go= "$sitedir/app"
    find "$sitedir/app" -type f -exec chmod u=rw,go= {} \;

    echo
    echo "Container site, next steps:"
    echo "1. Put the compose file of the app to $sitedir/app/compose.yml"
    echo "   and the secrets of the app to app/.env (ports and site user: app/rsl.env)"
    echo "2. Check the routes in $sitedir/conf/nginx-routes.conf"
    echo "3. Start the containers: $sitedir/scripts/app.sh up"
fi

# eof

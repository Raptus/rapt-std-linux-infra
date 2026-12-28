#!/bin/bash

source /root/scripts/rsl/common.inc

function setChmod()
{
    if ! test -d $1
    then
        return
    fi

    find $1 -type f -exec chmod $2 {} \;
    find $1 -type d -exec chmod $3 {} \;
}

function resetSiteRights()
{
    site=$1
    checkSiteName "$site"

    if ! test -d "/home/sites/$site"
    then
        echo "Site $site not found!" >>/dev/stderr
        exit 1
    fi

    echo -n "Resetting access rights for $site ... "
    uid="`stat -c %U /home/sites/$site`"

    # Policy: owner is php and has write access, webserver is read only
    # Not recursive into app/ (root only, see below) and data/ (owned by the containers)
    chown $uid:nginx /home/sites/$site
    find /home/sites/$site -mindepth 1 -maxdepth 1 ! -name app ! -name data -exec chown -R $uid:nginx {} \;
    find /home/sites/$site \( -path /home/sites/$site/app -o -path /home/sites/$site/data \) -prune \
        -o -type f -exec chmod "u=+rw,g=+r,o=" {} \; \
        -o -type d -exec chmod "u=+rwx,g=+rx,o=" {} \;
    if test -d "/home/sites/$site/data"
    then
        chown $uid:nginx "/home/sites/$site/data"
        chmod "u=+rwx,g=+rx,o=" "/home/sites/$site/data"
    fi

    # Give write access to php and webserver (only needed parts)
    setChmod /home/sites/$site/cache "ug=+rw,o=+r" "ug=+rwx,o=+rx"
    setChmod /home/sites/$site/run "ug=+rw,o=+r" "ug=+rwx,o=+rx"
    setChmod /home/sites/$site/pub/tmp "ug=+rw,o=+r" "ug=+rwx,o=+rx"
    setChmod /home/sites/$site/pub/log "ug=+rw,o=+r" "ug=+rwx,o=+rx"

    # Only root may edit these files, webserver and php are read only
    chown -R root:root /home/sites/$site/{auth,conf,ssl}
    setChmod /home/sites/$site/auth "u=+rw,go=+r" "u=+rwx,go=+rx"
    setChmod /home/sites/$site/conf "u=+rw,go=+r" "u=+rwx,go=+rx"
    setChmod /home/sites/$site/ssl "u=+rw,go=+r" "u=+rwx,go=+rx"

    # Restrict and allow to execute custom scripts
    chown -R root:root /home/sites/$site/scripts
    setChmod /home/sites/$site/scripts "u=+rwx,go=+rx" "u=+rwx,go=+rx"

    # Restrict and allow to execute custom scripts site specific
    chown -R $uid:nginx /home/sites/$site/pub/scripts
    setChmod /home/sites/$site/pub/scripts "u=+rwx,go=+r" "u=+rwx,go=+rx"

    # Restrict read access on ssh keys
    setChmod /home/sites/$site/.ssh "u=rw,go=" "u=rwx,go="

    # Container app: compose file and env files hold secrets, root only
    if test -d "/home/sites/$site/app"
    then
        chown -R root:root "/home/sites/$site/app"
        setChmod "/home/sites/$site/app" "u=rw,go=" "u=rwx,go="
    fi

    echo "done"
}

echo
if test $# -ge 1 &&
   ! test -z "$1"
then
    resetSiteRights $1
else
    echo "Rights of all sites will be reset"
    echo "Are you sure? [y/n] "
    read YESNO
    echo  
    echo  
    if ! test "$YESNO" = "y"
    then
        echo "Aborted!"
        exit 1
    fi

    OLDDIR="`pwd`"
    cd /home/sites || exit 1
    for site in *
    do
        # Subshell: an invalid entry like lost+found must not stop the loop
        ( resetSiteRights "$site" )
    done
    cd $OLDDIR
fi
echo

# eof

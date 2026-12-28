#!/bin/bash

# Auto-detect the installed PostgreSQL version so this stays version-agnostic.
PGBIN="`ls -d /usr/pgsql-*/bin 2>/dev/null | sort -V | tail -n1`"
if test -z "$PGBIN"
then
    exit
fi
PGVER="`echo "$PGBIN" | sed -r 's#.*/pgsql-([0-9]+)/bin#\1#'`"

# only do something if service is active
if ! test "`systemctl is-active postgresql-$PGVER.service`" = "active"
then
    exit
fi

# Dumps are for root only
umask 077
DUMPDIR="/home/backups/pgsql"
HOUR="`date +%H`"

mkdir -p "$DUMPDIR"
chmod u=rwx,go= "$DUMPDIR"

$PGBIN/psql -h localhost -U dbadmin -d template1 -t -A -c 'select datname from pg_database where datallowconn' | while read -r db
do
    # Write to a temporary file, so a failed dump never replaces a good one
    DUMPFILE="$DUMPDIR/pgsql_`echo "$db" | tr '/' '_'`_dump_${HOUR}h.pgsql"
    if $PGBIN/pg_dump -h localhost -U dbadmin --no-owner --no-privileges "$db" < /dev/null > "$DUMPFILE.tmp"
    then
        mv "$DUMPFILE.tmp" "$DUMPFILE"
        gzip -9 --force --rsyncable "$DUMPFILE"
    else
        echo "ERROR: Dump of PostgreSQL database $db failed" >> /dev/stderr
        rm -f "$DUMPFILE.tmp"
    fi
done

# eof

#!/bin/bash

# only do something if service is active
if ! test "`systemctl is-active mariadb.service`" = "active"
then
    exit
fi

# Dumps are for root only
umask 077
DUMPDIR="/home/backups/mariadb"
HOUR="`date +%H`"

mkdir -p "$DUMPDIR"
chmod u=rwx,go= "$DUMPDIR"

mysql --user=dbadmin --batch --skip-column-names --execute 'show databases;' | while read -r db
do
    case "$db" in
        performance_schema|information_schema|sys) continue ;;
    esac

    # Write to a temporary file, so a failed dump never replaces a good one
    DUMPFILE="$DUMPDIR/mysql_${db}_dump_${HOUR}h.mysql"
    if mysqldump --user=dbadmin --single-transaction --allow-keywords --events --routines "$db" < /dev/null > "$DUMPFILE.tmp"
    then
        mv "$DUMPFILE.tmp" "$DUMPFILE"
        gzip -9 --force --rsyncable "$DUMPFILE"
    else
        echo "ERROR: Dump of MariaDB database $db failed" >> /dev/stderr
        rm -f "$DUMPFILE.tmp"
    fi
done

# eof

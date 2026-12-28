#!/bin/bash
#
# Restricts an SSH key of a site user to the commands used by deployments.
# Installed to /home/restricted/scripts/ by standard-webserver.sh.
# Does not source common.inc: it runs as site user without access to /root.
#
# Usage in /home/sites/<domain>/.ssh/authorized_keys:
#   restrict,command="/home/restricted/scripts/ssh-deployment-verify.sh" ssh-ed25519 AAAA...
#
# The command is finally run by a shell. Patterns must never match shell
# metacharacters, except where they are written out literally.

export LC_ALL=C

DIR="pub/httpdocs[-_/a-zA-Z0-9]*"
# Database arguments. Passwords with other characters are rejected.
ARG="[-_.,:@%+=/a-zA-Z0-9]+"
RSFLAGS="-[a-zA-Z0-9.,]+"

ALLOWED_COMMANDS=(
    "cat pub/httpdocs/[-_a-z]*\.php"
    "cp pub/httpdocs/\.\* $DIR-deployment"
    "cp pub/httpdocs/[-_a-z]*\.[a-z]+ pub/httpdocs-deployment"
    "find $DIR(-deployment|/content) -type f -exec chmod 0644 \{\} \\\\;"
    "find $DIR(-deployment|/content) -type d -exec chmod 0755 \{\} \\\\;"
    "gzip -9 --force --rsyncable dumps/[0-9]+\.sql"
    "gzip -dc pub/httpdocs/[a-zA-Z0-9]+\.sql\.gz \| mysql --user=$ARG --password=$ARG --host=$ARG $ARG"
    "ls pub/httpdocs/[-_./*a-zA-Z0-9]*"
    "mkdir -p dumps"
    "mkdir $DIR-deployment"
    "mv $DIR $DIR-old"
    "mv $DIR-deployment $DIR"
    "mv $DIR/content/[-a-z]* $DIR-deployment/content/[-a-z]*"
    "mysqldump +--user=$ARG +--password=$ARG +--host=$ARG +--single-transaction +--allow-keywords +--events +$ARG +> +dumps/[0-9]+\.sql"
    "rm -f dumps/[0-9]+\.sql\.gz"
    "rm -rf $DIR-deployment"
    "rm -rf $DIR-old"
    "rm pub/httpdocs/[a-zA-Z0-9]+\.sql\.gz"
    "rsync --server --sender $RSFLAGS \. dumps/[0-9]+\.sql\.gz"
    "rsync --server --sender $RSFLAGS \. $DIR/"
    "rsync --server --sender $RSFLAGS \. $DIR/content/[-a-z]+/"
    "rsync --server $RSFLAGS --delete \. $DIR/[a-zA-Z0-9]+\.sql\.gz"
    "rsync --server $RSFLAGS --delete-excluded --copy-unsafe-links \. $DIR-deployment/"
    "rsync -rltDv?z $DIR/content/[-a-z]+/ $DIR-deployment/content/[-a-z]+/"
    "rsync -rltDz --delete (-v )?(--exclude=\"content/[-a-z]+\" )+$DIR/ $DIR-deployment/"
    "rsync -rltDz --delete (-v )?$DIR/ $DIR-deployment/"
)

function reject
{
    # Syslog instead of a file; passwords must not end up in the log
    masked="`printf '%s' "$command" | tr '\n' ' ' | sed -r 's/(--password=|-p)[^ ]+/\1***/g'`"
    logger -t ssh-deployment-verify -p auth.warning -- "Command rejected for `id -un`: $masked"
    echo "Command rejected" >> /dev/stderr
    exit 1
}

command="${SSH_ORIGINAL_COMMAND:-$1}"
test -z "$command" && exit 1

# Some clients wrap the command: bash -c '...'
case "$command" in
    "bash -c '"*"'")
        command="${command#bash -c \'}"
        command="${command%\'}"
        ;;
esac

# No second line (grep checks line by line) and no way out of the directory
case "$command" in
    *$'\n'*|*..*) reject ;;
esac

for regex in "${ALLOWED_COMMANDS[@]}"
do
    if printf '%s\n' "$command" | grep -qE -- "^$regex\$"
    then
        bash -c "$command"
        exit $?
    fi
done

reject

# eof

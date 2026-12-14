#!/bin/bash
###
### Control the container app of SITE_NAME (Docker Compose in app/)
###
### Created by create-site.sh (template container-ssl). Run as root.
###

SITE="SITE_NAME"
SITEDIR="/home/sites/$SITE"
APPDIR="$SITEDIR/app"
APPLOGDIR="$SITEDIR/pub/log/app"
DATADIR="$SITEDIR/data"

function usage()
{
    echo "Usage: $0 <action> [args]"
    echo
    echo "Available actions:"
    echo "    pull                 pull the images of compose.yml"
    echo "    up                   pull the images and (re)create the containers"
    echo "    down                 stop and remove the containers (data stays)"
    echo "    restart [service]    restart the containers"
    echo "    logs [args]          show container output, e.g. logs -f --tail=100 app"
    echo "    status               show the containers and their state"
    echo "    config               show the resolved compose configuration"
    echo "    compose <args>       run any docker compose command for this app"
    echo
}

function prepare()
{
    if ! command -v docker >/dev/null 2>&1
    then
        echo "Docker is not installed. Run std-linux-addons/standard-docker.sh first." >>/dev/stderr
        exit 2
    fi

    if ! test -f "$APPDIR/rsl.env"
    then
        echo "Cannot find $APPDIR/rsl.env (created by create-site.sh)" >>/dev/stderr
        exit 3
    fi

    if ! test -f "$APPDIR/compose.yml"
    then
        echo "Cannot find $APPDIR/compose.yml" >>/dev/stderr
        echo "Copy the compose file of the app there (see compose.example.yml)." >>/dev/stderr
        exit 3
    fi

    # Directories for bind mounts, owned by the site user like the rest of the site
    owner="`stat -c %U:%G $SITEDIR`"
    for dir in "$APPLOGDIR" "$DATADIR"
    do
        if ! test -d "$dir"
        then
            mkdir -p "$dir"
            chown "$owner" "$dir"
            chmod u=rwx,g=rwx,o= "$dir"
        fi
    done
}

function compose()
{
    # rsl.env first, the app's own .env overrides it
    envfiles="--env-file $APPDIR/rsl.env"
    if test -f "$APPDIR/.env"
    then
        envfiles="$envfiles --env-file $APPDIR/.env"
    fi
    docker compose --project-directory "$APPDIR" -f "$APPDIR/compose.yml" $envfiles "$@"
}

if test -z "$1"
then
    usage
    exit 1
fi

action="$1"
shift

case "$action" in
    pull)       prepare
                compose pull "$@"
    ;;
    up)         prepare
                compose pull && compose up -d --remove-orphans "$@"
    ;;
    down)       prepare
                compose down "$@"
    ;;
    restart)    prepare
                compose restart "$@"
    ;;
    logs)       prepare
                compose logs "$@"
    ;;
    status)     prepare
                compose ps -a "$@"
    ;;
    config)     prepare
                compose config "$@"
    ;;
    compose)    prepare
                compose "$@"
    ;;
    *)          usage
                exit 1
    ;;
esac

# eof

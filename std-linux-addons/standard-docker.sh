#!/bin/bash
echo "### Setting up Docker CE (for container sites, template container-ssl)"

OLDDIR="`pwd`"
cd /root/scripts/rsl
git pull >/dev/null
source /root/scripts/rsl/common.inc
touch $LOGFILE

# Defekte Fremd-Repos (z.B. EOL-Versionen) sollen die Installation nicht blockieren
DNF="dnf -y --setopt=skip_if_unavailable=True"

### Docker CE from the official repository
### https://docs.docker.com/engine/install/rockylinux/
if ! test -f /etc/yum.repos.d/docker-ce.repo
then
    echo "### Adding Docker CE repository"
    $DNF install dnf-plugins-core >> $LOGFILE 2>&1
    dnf config-manager --add-repo https://download.docker.com/linux/rocky/docker-ce.repo >> $LOGFILE 2>&1
fi

if ! rpm -q docker-ce >/dev/null 2>&1
then
    echo "### Removing conflicting packages (podman, runc, old docker packages)"
    dnf -y remove docker docker-client docker-client-latest docker-common docker-latest \
        docker-latest-logrotate docker-logrotate docker-engine podman runc >> $LOGFILE 2>&1

    echo "### Installing Docker CE"
    if ! $DNF install docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin >> $LOGFILE 2>&1
    then
        echo "FATAL: Docker installation failed. See $LOGFILE" >>/dev/stderr
        exit 1
    fi
fi

### Daemon configuration
###   - rotate container logs (stdout/stderr), otherwise they grow without limit
###   - DOCKER_DATA_ROOT (/root/.rslcfg): data path, e.g. on a large volume
###   - DOCKER_HTTP_PROXY, DOCKER_NO_PROXY (/root/.rslcfg): outgoing proxy for pulls
DAEMONJSON="/etc/docker/daemon.json"
NEWJSON="`mktemp`"
{
    echo "{"
    if ! test -z "$DOCKER_DATA_ROOT"
    then
        echo "    \"data-root\": \"$DOCKER_DATA_ROOT\","
    fi
    if ! test -z "$DOCKER_HTTP_PROXY"
    then
        noproxy="${DOCKER_NO_PROXY:-localhost,127.0.0.1}"
        echo "    \"proxies\": {"
        echo "        \"http-proxy\": \"$DOCKER_HTTP_PROXY\","
        echo "        \"https-proxy\": \"$DOCKER_HTTP_PROXY\","
        echo "        \"no-proxy\": \"$noproxy\""
        echo "    },"
    fi
    echo "    \"log-driver\": \"json-file\","
    echo "    \"log-opts\": {"
    echo "        \"max-size\": \"20m\","
    echo "        \"max-file\": \"5\""
    echo "    }"
    echo "}"
} > "$NEWJSON"

mkdir -p /etc/docker
if ! test -f "$DAEMONJSON"
then
    echo "### Writing $DAEMONJSON"
    cp "$NEWJSON" "$DAEMONJSON"
    chmod u=rw,go=r "$DAEMONJSON"
    if ! test -z "$DOCKER_DATA_ROOT"
    then
        mkdir -p "$DOCKER_DATA_ROOT"
        chmod u=rwx,g=x,o= "$DOCKER_DATA_ROOT"
    fi
elif ! cmp -s "$NEWJSON" "$DAEMONJSON"
then
    cp "$NEWJSON" "$DAEMONJSON.rsl-new"
    echo ""
    echo "WARNING: $DAEMONJSON exists with other content and was left unchanged."
    echo "         Desired content: $DAEMONJSON.rsl-new"
    echo "         Merge it manually and restart Docker (stops running containers)."
    echo "         A new data-root does not move existing images and volumes."
    echo ""
fi
rm -f "$NEWJSON"

### Containers need IP forwarding for outgoing connections (APIs, mail, external DB).
### RSL sets net.ipv4.ip_forward = 0 in rsl-defaults.conf. This file is read after
### it (sysctl.d is processed in lexical order) and therefore takes precedence.
cat > /etc/sysctl.d/rsl-docker.conf <<'EOF'
# Docker: containers need IP forwarding (overrides rsl-defaults.conf)
net.ipv4.ip_forward = 1

# eof
EOF
sysctl -p /etc/sysctl.d/rsl-docker.conf >> $LOGFILE 2>&1

systemctl enable --now docker.service >> $LOGFILE 2>&1

docker --version
docker compose version

### Shorewall: Docker manages its own iptables rules. A restart of Shorewall
### removes them unless Shorewall is configured for Docker. This affects the
### whole server and is therefore not done automatically:
###   - DOCKER=Yes in /etc/shorewall/shorewall.conf (Shorewall 5.0.6 or newer)
###   - a zone for the containers (e.g. dock) with docker0 and the Compose
###     bridges (br-...) in interfaces, policy "dock all ACCEPT"; the RSL
###     policy "all all DROP" blocks the containers otherwise
###   - https://shorewall.org/Docker.html
if systemctl is-active --quiet shorewall.service
then
    echo ""
    echo "WARNING: Shorewall is active on this host."
    echo "         A restart of Shorewall removes the network rules of Docker and"
    echo "         breaks the containers. Configure Shorewall for Docker manually,"
    echo "         see the comments in $ADN_PATH/standard-docker.sh"
    echo ""
fi

echo ""
echo "Docker is ready. Next steps:"
echo "  - Login to the registry once (stored for root):"
echo "        docker login ghcr.io -u <github-user>     (password: token with read:packages)"
echo "  - Create a container site:"
echo "        $WEB_PATH/scripts/create-site.sh <domain.tld> container-ssl"
echo ""

cd $OLDDIR

# eof

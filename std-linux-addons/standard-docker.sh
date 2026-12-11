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

### Rotate container logs (stdout/stderr), otherwise they grow without limit
if ! test -f /etc/docker/daemon.json
then
    echo "### Configuring Docker log rotation"
    mkdir -p /etc/docker
    cat > /etc/docker/daemon.json <<'EOF'
{
    "log-driver": "json-file",
    "log-opts": {
        "max-size": "20m",
        "max-file": "5"
    }
}
EOF
else
    echo "### /etc/docker/daemon.json exists, left unchanged"
fi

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
### removes them unless Shorewall is configured for Docker. This is not done
### automatically, see docs/SITE-MANAGEMENT.md (Container Sites).
if systemctl is-active --quiet shorewall.service
then
    echo ""
    echo "WARNING: Shorewall is active on this host."
    echo "         A restart of Shorewall removes the network rules of Docker and"
    echo "         breaks the containers. Configure Shorewall for Docker manually,"
    echo "         see docs/SITE-MANAGEMENT.md, section Container Sites."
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

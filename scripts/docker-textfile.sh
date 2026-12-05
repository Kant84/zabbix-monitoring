#!/bin/bash
# Docker container up/healthy metrics for prometheus-node-exporter textfile collector.
# Deploy: this script to /usr/local/bin/docker-textfile.sh, unit files from systemd/.
OUT_DIR=/var/lib/prometheus/node-exporter
TMP="$OUT_DIR/docker_containers.prom.tmp"
FINAL="$OUT_DIR/docker_containers.prom"
LIST="redshift_nginx redshift_api redshift_postgres redshift_redis redshift_nats parallax_nginx parallax_api parallax_postgres parallax_nats parallax_redis commutator_smart_proxy_relay commutator_forwarder commutator_relay_tls"
PS_OUT=$(docker ps -a --format '{{.Names}}|{{.Status}}')
{
echo '# HELP node_docker_container_up 1 = container running, 0 = stopped/removed'
echo '# TYPE node_docker_container_up gauge'
echo '# HELP node_docker_container_healthy 1 = healthy, 0 = unhealthy (when up=1)'
echo '# TYPE node_docker_container_healthy gauge'
for name in $LIST; do
  line=$(printf '%s\n' "$PS_OUT" | grep "^$name|" || true)
  up=0; healthy=0
  if [ -n "$line" ]; then
    status=${line#*|}
    case "$status" in Up*) up=1;; esac
    case "$status" in *"(healthy)"*) healthy=1;; esac
  fi
  printf 'node_docker_container_up{name="%s"} %s\n' "$name" "$up"
  printf 'node_docker_container_healthy{name="%s"} %s\n' "$name" "$healthy"
done
} > "$TMP"
mv "$TMP" "$FINAL"
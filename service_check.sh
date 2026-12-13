#!/bin/bash

# Watchdog: polls /health and starts the service again if it does not answer.
# Started by run.sh; uses the same application directory resolution.

APP_DIR="${APP_DIR:-/opt/scripts/ora2json_webserv}"
if [[ ! -d "$APP_DIR" ]]; then
  APP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fi
export APP_DIR

function logcheck() {
  local max_log_size_m=4
  local fsize fname
  for fname in "$APP_DIR"/logs/*.log; do
    [[ -f "$fname" ]] || continue
    fsize=$(du -sm "$fname" | awk '{print $1}')
    if [[ ${fsize} -gt ${max_log_size_m} ]]; then
      tail -100 "$fname" > "$fname.tmp" && mv "$fname.tmp" "$fname"
    fi
  done
}

# Prints "<port> <use_ssl>" from the server section of config/sql.lib.yml
function read_server_config() {
  python3 -c "
import yaml
with open('config/sql.lib.yml') as f:
    server = (yaml.safe_load(f) or {}).get('server') or {}
print(server.get('http_server_port', 443), str(server.get('use_ssl', True)).lower())
" 2>/dev/null
}


cd "$APP_DIR" || exit 1

while : ; do
  sleep 5
  logcheck

  read -r config_port use_ssl < <(read_server_config)
  config_port="${config_port:-443}"
  use_ssl="${use_ssl:-true}"

  if [[ "$use_ssl" == "true" ]]; then
    health_url="https://127.0.0.1:${config_port}/health"
    curl_opts="-ksf"
  else
    health_url="http://127.0.0.1:${config_port}/health"
    curl_opts="-sf"
  fi

  curl ${curl_opts} --max-time 15 "${health_url}" 2>/dev/null | grep '"status": "ok"' >/dev/null
  web_srv_available=$?

  if [[ ${web_srv_available} -ne 0 ]] ; then
    # "run.sh stop" kills this watchdog too, so the recovery runs in a separate
    # process that outlives it; "run.sh start" then launches a fresh watchdog.
    # run.sh writes to logs/server.log itself, so its output is not duplicated here.
    nohup bash -c 'bash run.sh stop; bash run.sh start' >/dev/null 2>&1 &
    exit 0
  fi

done

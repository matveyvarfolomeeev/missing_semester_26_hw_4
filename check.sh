#!/usr/bin/env bash
set -euo pipefail

jump=$(terraform output -raw jump)
alb=$(terraform output -raw alb)
ssh_opts=(-i ./hw4 -o IdentitiesOnly=yes -o BatchMode=yes -o ConnectTimeout=8
          -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile=./known_hosts)

jump_ssh() {
    ssh "${ssh_opts[@]}" "student@$jump" "$@"
}

web_ssh() {
    local proxy="ssh ${ssh_opts[*]} -W %h:%p student@$jump"
    ssh "${ssh_opts[@]}" -o "ProxyCommand=$proxy" "student@10.44.0.$1" "${@:2}"
}

requests() {
    for i in {1..16}; do
        curl -fsS --max-time 5 "http://$alb/" || return 1
    done
}

health() {
    yc alb load-balancer target-states hw4-alb \
        --target-group-name hw4-web --backend-group-name hw4-web --format json |
        jq -r '.[] | [.target.ip_address, .status.zone_statuses[].status] | @tsv'
}

date -u
echo "SSH student@$jump"
jump_ssh 'set -x; hostname; ip -brief address'
for host in 11 12; do
    web_ssh "$host" 'hostname; systemctl is-active hw4; python3 -c "import urllib.request; print(urllib.request.urlopen(\"http://127.0.0.1:8080/\").read().decode().strip())"'
done

echo "Direct TCP from hw4-jump to web servers"
jump_ssh 'python3 -' <<'PY'
import socket
for host in ["10.44.0.11", "10.44.0.12"]:
    try:
        with socket.create_connection((host, 8080), timeout=3):
            raise SystemExit(f"Unexpected access to {host}:8080")
    except TimeoutError:
        print(f"{host}:8080 timed out")
PY

echo "GET http://$alb/ before stop"
health
before=$(requests | sort | uniq -c)
echo "$before"
grep -q 'Hello from hw4-web-1' <<< "$before"
grep -q 'Hello from hw4-web-2' <<< "$before"

echo 'Stopping hw4 on web-1'
trap 'web_ssh 11 sudo systemctl start hw4' EXIT
web_ssh 11 'sudo systemctl stop hw4; systemctl show hw4 -p ActiveState'
sleep 18
date -u
echo "GET http://$alb/ after stop"
health
after=$(requests | sort | uniq -c)
echo "$after"
grep -Eq '^ *16 Hello from hw4-web-2$' <<< "$after"

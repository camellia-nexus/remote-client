#!/usr/bin/env bash
set -euo pipefail

if [[ ${1:-} != --isolated ]]; then
  exec unshare --user --map-root-user --mount --net bash "$0" --isolated "$@"
fi
shift

client_test=$(realpath "$1")
host_test=$(realpath "${CAMELLIA_LAB_HOST_TEST:-$client_test}")
identity=$(realpath "$2")
relay=$(realpath "$3")
scenario=$4
lab_files=$(cd -- "$(dirname "$0")" && pwd)
case "$scenario" in
  direct|udp-direct|udp-shaped|udp-blocked|double-nat|nat-preserved|nat-open-input|wss|wss-untrusted|reconnect|blackout|address-switch|live-smoke|live-auto|live-tcp|live-udp|live-relay|live-wss|live-switch|live-reverse) ;;
  *) echo "Unknown scenario $scenario" >&2; exit 2 ;;
esac
if [[ $(ip -o link show | wc -l) -ne 1 ]]; then
  echo "Use unshare --user --map-root-user --mount --net" >&2
  exit 2
fi
matrix=${CAMELLIA_LAB_MATRIX:-}
sessions=${CAMELLIA_LAB_SESSIONS:-1}
topology=${CAMELLIA_LAB_TOPOLOGY:-fanout}
source "$lab_files/connection_network_matrix.sh"
validate_matrix

scratch=$(mktemp -d)
children=()
cleanup() {
  local status=$?
  for pid in "${children[@]}"; do kill "$pid" 2>/dev/null || true; done
  wait || true
  if [[ $status -ne 0 ]]; then
    for log in "$scratch"/*.log; do
      if [[ -f $log ]]; then
        echo "--- ${log##*/}"
        tail -n 60 "$log"
      fi
    done
  fi
  rm -r -- "$scratch"
}
trap cleanup EXIT

new_namespace() {
  unshare --net sleep 180 &
  namespace=$!
  children+=("$namespace")
  local current
  current=$(readlink /proc/self/ns/net)
  for _ in {1..50}; do
    if [[ $(readlink "/proc/$namespace/ns/net") != "$current" ]]; then
      in_net "$namespace" ip link set lo up
      return
    fi
    sleep 0.02
  done
  return 1
}
in_net() { local pid=$1; shift; nsenter --net --target "$pid" "$@"; }

attach_wan() {
  local pid=$1 address=$2
  ip link add lab-edge type veth peer name wan0 netns "$pid"
  ip link set lab-edge master lab-wan up
  ip link set lab-edge name "edge-$address"
  in_net "$pid" ip addr add "198.18.0.$address/24" dev wan0
  in_net "$pid" ip link set wan0 up
}
private_link() {
  local upstream=$1 down=$2 subnet=$3 link=${4:-lab-dn}
  ip link add "$link" type veth peer name lab-up
  ip link set "$link" netns "$upstream"
  ip link set lab-up netns "$down"
  in_net "$upstream" ip addr add "$subnet.1/24" dev "$link"
  in_net "$upstream" ip link set "$link" up
  in_net "$down" ip link set lab-up name wan0
  in_net "$down" ip addr add "$subnet.2/24" dev wan0
  in_net "$down" ip link set wan0 up
  in_net "$down" ip route add default via "$subnet.1"
}
output_chain() {
  in_net "$1" nft add table inet lab_net
  in_net "$1" nft 'add chain inet lab_net output { type filter hook output priority 0; }'
}
snat_chain() {
  in_net "$1" sysctl -qw net.ipv4.ip_forward=1
  in_net "$1" nft add table ip lab_nat
  in_net "$1" nft 'add chain ip lab_nat post { type nat hook postrouting priority srcnat; }'
}

ip link set lo up
ip link add lab-wan type bridge
ip addr add 198.18.0.1/24 dev lab-wan
ip link set lab-wan up
new_namespace
host=$namespace
new_namespace
viewer=$namespace
attach_wan "$host" 2
if [[ $scenario == double-nat || $scenario == nat-* ]]; then
  new_namespace
  outer=$namespace
  new_namespace
  inner=$namespace
  attach_wan "$outer" 3
  private_link "$outer" "$inner" 100.64.44
  private_link "$inner" "$viewer" 10.58.44
  snat_chain "$inner"
  snat_chain "$outer"
  peer_port=41002
  if [[ $scenario == nat-* ]]; then peer_port=41001; fi
  in_net "$inner" nft add rule ip lab_nat post oifname wan0 counter masquerade
  in_net "$outer" nft add rule ip lab_nat post oifname wan0 ip daddr 198.18.0.1 ip protocol udp counter snat to 198.18.0.3:41001
  in_net "$outer" nft add rule ip lab_nat post oifname wan0 ip daddr 198.18.0.2 ip protocol udp counter snat to "198.18.0.3:$peer_port"
  in_net "$outer" nft add rule ip lab_nat post oifname wan0 counter masquerade
  if [[ $scenario == nat-preserved ]]; then
    # Reject unsolicited probes before confirming an unrelated inbound flow.
    # Once the outbound binding exists, its reverse traffic is forwarded.
    in_net "$outer" nft 'add chain ip lab_nat input { type filter hook input priority 0; }'
    in_net "$outer" nft add rule ip lab_nat input iifname wan0 udp dport 41001 counter reject with icmp type port-unreachable
  fi
elif [[ $topology != cgnat ]]; then
  attach_wan "$viewer" 3
fi
setup_matrix_topology
case "$scenario" in
  udp-direct|udp-shaped|double-nat|nat-preserved|nat-open-input|live-udp)
    output_chain "$viewer"
    in_net "$viewer" nft add rule inet lab_net output ip daddr 198.18.0.2 meta l4proto tcp counter drop
    output_chain "$host"
    in_net "$host" nft add rule inet lab_net output ip daddr 198.18.0.3 meta l4proto tcp counter drop
    ;;
  blackout|live-switch)
    output_chain "$viewer"
    ;;
  udp-blocked)
    output_chain "$viewer"
    in_net "$viewer" nft add rule inet lab_net output meta l4proto udp counter drop
    ;;
  wss|wss-untrusted|live-wss)
    for peer in "$viewer" "$host"; do
      output_chain "$peer"
      in_net "$peer" nft add rule inet lab_net output tcp dport != 443 counter drop
      in_net "$peer" nft add rule inet lab_net output meta l4proto udp counter drop
    done
    ;;
esac
if [[ $scenario == udp-shaped ]]; then
  in_net "$viewer" tc qdisc add dev wan0 root netem delay 45ms 7ms loss 0.5% rate 10mbit seed 4200
  in_net "$host" tc qdisc add dev wan0 root netem delay 45ms 7ms loss 0.5% rate 10mbit seed 4201
fi

cp /etc/hosts "$scratch/hosts"
printf '\n198.18.0.1 lab-remote.test stun.l.google.com stun.cloudflare.com stun.nextcloud.com\n' >> "$scratch/hosts"
mount --bind "$scratch/hosts" /etc/hosts
mkdir "$scratch/server"
rendezvous=198.18.0.1:21116
relay_address=198.18.0.1:21117
certificates=()
if [[ $scenario == wss* || $scenario == live-wss ]]; then
  rendezvous=lab-remote.test:21116
  relay_address=lab-remote.test:21117
  openssl req -x509 -newkey rsa:2048 -nodes -days 1 -subj /CN=CamelliaLab-CA \
    -keyout "$scratch/ca.key" -out "$scratch/ca.pem" > "$scratch/tls.log" 2>&1
  openssl req -new -newkey rsa:2048 -nodes -subj /CN=lab-remote.test \
    -keyout "$scratch/tls.key" -out "$scratch/tls.csr" >> "$scratch/tls.log" 2>&1
  printf '[server]\nsubjectAltName=DNS:lab-remote.test\nextendedKeyUsage=serverAuth\n' > "$scratch/tls.ext"
  openssl x509 -req -in "$scratch/tls.csr" -CA "$scratch/ca.pem" -CAkey "$scratch/ca.key" \
    -CAcreateserial -days 1 -extfile "$scratch/tls.ext" -extensions server -out "$scratch/tls.pem" >> "$scratch/tls.log" 2>&1
  certificates=("$scratch/tls.pem" "$scratch/tls.key")
  export SSL_CERT_FILE="$scratch/ca.pem"
fi
python3 "$lab_files/connection_network_services.py" "${certificates[@]}" > "$scratch/services.log" 2>&1 &
children+=("$!")

(cd "$scratch/server" && exec env CAMELLIA_REMOTE_ALLOW_UNMANAGED_DEVICES=Y \
  "$identity" --bind 198.18.0.1 --relay-servers "$relay_address") > "$scratch/identity.log" 2>&1 &
children+=("$!")
wait_for() {
  for _ in $(seq 1 "${CAMELLIA_LAB_WAIT_TICKS:-120}"); do
    if "$@"; then return; fi
    sleep 0.05
  done
  echo "Timed out waiting for $*" >&2
  return 1
}
wait_for grep -qs 'Listening on websocket' "$scratch/identity.log"
public_key=$(<"$scratch/server/id_ed25519.pub")
start_relay() {
  (cd "$scratch/server" && exec "$relay" --bind 198.18.0.1 --key "$public_key") > "$scratch/relay.log" 2>&1 &
  relay_pid=$!
  children+=("$relay_pid")
  wait_for grep -qs 'Listening on websocket' "$scratch/relay.log"
}
start_relay

if [[ $scenario == live-* ]]; then
  mkdir -m 1777 "$scratch/x11"
  mount --bind "$scratch/x11" /tmp/.X11-unix
  nsenter --net --target "$host" "${CAMELLIA_LAB_XVFB:-Xvfb}" \
    -displayfd 1 -screen 0 960x540x24 -nolisten tcp -ac \
    > "$scratch/display" 2> "$scratch/xvfb.log" &
  children+=("$!")
  wait_for test -s "$scratch/display"
  export DISPLAY
  DISPLAY=:$(<"$scratch/display")
  export XDG_SESSION_TYPE=x11 CAMELLIA_REMOTE_FORCED_DISPLAY_SERVER=x11
  nsenter --net --target "$host" python3 "$lab_files/network_display_stimulus.py" "${CAMELLIA_LAB_SCENE:-stress}" \
    > "$scratch/stimulus.log" 2>&1 &
  children+=("$!")
fi

run_peer() {
  local pid=$1 role=$2 index=${3:-0} target=${4:-61381001} ready=${5:-connected}
  local name=$role viewer_id=$((61381002 + index * 2)) cap=
  local pause= test_bin=$client_test
  if ((index)); then name="$role-$index"; fi
  if [[ $matrix == decoder && $role == viewer && $index == 1 ]]; then cap=8; fi
  if [[ $matrix == relay && $role == viewer && $index -eq $((sessions - 1)) ]]; then
    pause=${CAMELLIA_LAB_SLOW_READER_MS:-}
  fi
  if [[ $scenario == wss-untrusted && $role == viewer ]]; then unset SSL_CERT_FILE; fi
  if [[ $role == host ]]; then test_bin=$host_test; fi
  exec nsenter --net --target "$pid" timeout "${CAMELLIA_LAB_TIMEOUT:-65}s" env XDG_CONFIG_HOME="$scratch/$name" \
    RUST_LOG="${RUST_LOG:-camellia_remote=info}" \
    CAMELLIA_LAB_ROLE="$role" CAMELLIA_LAB_SCENARIO="$scenario" CAMELLIA_LAB_SYNC="$scratch" \
    CAMELLIA_LAB_RENDEZVOUS="$rendezvous" CAMELLIA_LAB_PUBLIC_KEY="$public_key" \
    CAMELLIA_LAB_HOST_ID="$target" CAMELLIA_LAB_VIEWER_ID="$viewer_id" CAMELLIA_LAB_READY="$ready" \
    CAMELLIA_LAB_DECODER_CAP="$cap" CAMELLIA_LAB_PAUSE_MS="$pause" \
    "$test_bin" --exact client::connection_network_replay::core_connection_network_replay --ignored --nocapture
}
set_phase() {
  printf '%s\n' "$1" > "$scratch/phase.next"
  mv "$scratch/phase.next" "$scratch/phase"
}
shape_peer() {
  local pid=$1 seed=$2
  shift 2
  in_net "$pid" tc qdisc replace dev wan0 root handle 1: netem "$@" seed "$seed"
}
live_phase() {
  local name=$1 duration=$2
  shift 2
  set_phase "$name"
  "$@"
  sleep "$duration"
}
live_symmetric() {
  shape_peer "$host" 4200 "$@"
  shape_peer "$viewer" 4201 "$@"
}
live_congestion() {
  shape_peer "$host" 4200 delay 35ms 5ms rate 350kbit
  shape_peer "$viewer" 4201 delay 35ms 5ms rate 8mbit
}
live_burst() {
  shape_peer "$host" 4200 delay 40ms 18ms loss gemodel 3% 25% 80% 0.3% rate 10mbit
  shape_peer "$viewer" 4201 delay 40ms 6ms rate 10mbit
}
live_reverse() {
  shape_peer "$host" 4200 delay 30ms 5ms rate 30mbit
  shape_peer "$viewer" 4201 delay 30ms 5ms rate 64kbit
}
if [[ -n $matrix ]]; then
  run_matrix
  exit
fi
run_peer "$host" host > "$scratch/host.log" 2>&1 &
children+=("$!")
wait_for grep -q 'Persisting peer 61381001' "$scratch/identity.log"
if [[ $scenario == wss-untrusted ]]; then
  if in_net "$viewer" env -u SSL_CERT_FILE openssl s_client \
    -connect 198.18.0.1:443 -servername lab-remote.test -verify_return_error \
    </dev/null > "$scratch/verify.log" 2>&1; then
    echo "The lab CA unexpectedly appeared in the default trust store" >&2
    exit 1
  fi
  grep -q 'certificate verify failed' "$scratch/verify.log"
fi
run_peer "$viewer" viewer > "$scratch/viewer.log" 2>&1 &
viewer_test_pid=$!
children+=("$viewer_test_pid")
if [[ $scenario == live-* ]]; then
  wait_for test -f "$scratch/connected"
  live_phase baseline 6 live_symmetric delay 15ms 2ms rate 30mbit
  if [[ $scenario == live-switch ]]; then
    set_phase end
    wait_for test -f "$scratch/first-part-complete"
    unlink "$scratch/phase"
    unlink "$scratch/connected"
    in_net "$viewer" ip link set wan0 down
    in_net "$viewer" ip addr del 198.18.0.3/24 dev wan0
    in_net "$viewer" ip addr add 198.18.0.4/24 dev wan0
    in_net "$viewer" nft add rule inet lab_net output ip daddr 198.18.0.2 tcp dport 1-65535 counter drop
    sleep 1.5
    in_net "$viewer" ip link set wan0 up
    touch "$scratch/resume"
    wait_for test -f "$scratch/connected"
    live_phase switched 5 live_symmetric delay 25ms 4ms rate 20mbit
  elif [[ $scenario == live-reverse ]]; then
    live_phase reverse 5 live_reverse
    live_phase recovery 8 live_symmetric delay 20ms 3ms rate 30mbit
  elif [[ ${CAMELLIA_LAB_DISTANCE_ONLY:-} == 1 ]]; then
    live_phase distance 10 live_symmetric delay 115ms 4ms rate 30mbit
    live_phase recovery 8 live_symmetric delay 20ms 3ms rate 30mbit
  elif [[ $scenario != live-smoke ]]; then
    live_phase distance 8 live_symmetric delay 115ms 4ms rate 30mbit
    live_phase jitter 4 live_symmetric delay 45ms 25ms duplicate 0.7% reorder 16% 50% rate 20mbit
    live_phase bottleneck 5 live_congestion
    live_phase burst 4 live_burst
    live_phase blackout 1.5 live_symmetric delay 35ms loss 100% rate 10mbit
    live_phase recovery 8 live_symmetric delay 20ms 3ms rate 30mbit
  fi
  set_phase end
elif [[ $scenario == address-switch ]]; then
  wait_for test -f "$scratch/connected"
  in_net "$viewer" ip link set wan0 down
  in_net "$viewer" ip addr del 198.18.0.3/24 dev wan0
  in_net "$viewer" ip addr add 198.18.0.4/24 dev wan0
  sleep 1.5
  in_net "$viewer" ip link set wan0 up
  touch "$scratch/resume"
elif [[ $scenario == blackout ]]; then
  wait_for test -f "$scratch/connected"
  in_net "$viewer" nft add rule inet lab_net output counter drop
  touch "$scratch/cut"
  sleep 1.5
  in_net "$viewer" nft flush chain inet lab_net output
elif [[ $scenario == reconnect ]]; then
  wait_for test -f "$scratch/connected"
  kill "$relay_pid"
  wait "$relay_pid"
  wait_for test -f "$scratch/disconnected"
  sleep 1
  start_relay
  touch "$scratch/resume"
fi
wait "$viewer_test_pid"
echo "NETWORK $scenario"
grep -E '^(SESSION|DISCONNECT|ECHO|REJECTED|LIVE) ' "$scratch/viewer.log"
if [[ $scenario == live-* ]]; then
  grep -E 'Adaptive video|keyframe' "$scratch/host.log" | tail -n 45 || true
fi
if [[ ${CAMELLIA_LAB_TRACE:-} == 1 ]]; then
  grep -E 'Direct candidate group ended|Hole Punched|Server listening on|Failed to accept connection|UDP punch|with KCP|connect KCP stream' \
    "$scratch/viewer.log" "$scratch/host.log" || true
fi
if [[ $scenario == double-nat || $scenario == nat-* ]]; then
  in_net "$outer" nft list chain ip lab_nat post
  if [[ $scenario == nat-preserved ]]; then
    in_net "$outer" nft list chain ip lab_nat input
  fi
elif [[ $scenario == udp-blocked || $scenario == udp-direct || $scenario == udp-shaped ]]; then
  in_net "$viewer" nft list chain inet lab_net output
fi

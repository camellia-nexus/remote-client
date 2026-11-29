#!/usr/bin/env bash
set -euo pipefail

client_test_bin=$(realpath "$1")
if [[ $(ip -o link show | wc -l) -ne 1 ]]; then
  echo "Use a fresh namespace with unshare --user --map-root-user --net" >&2
  exit 1
fi

scratch=$(mktemp -d)
unshare --net sleep 90 &
viewer_pid=$!
cleanup() {
  if [[ -n ${host_pid:-} ]]; then kill "$host_pid" 2>/dev/null || true; fi
  kill "$viewer_pid" 2>/dev/null || true
  rm -r -- "$scratch"
}
trap cleanup EXIT
for _ in {1..50}; do
  if [[ $(readlink "/proc/$viewer_pid/ns/net") != "$(readlink /proc/self/ns/net)" ]]; then
    break
  fi
  sleep 0.02
done
viewer() { nsenter --net --target "$viewer_pid" "$@"; }

ip link set lo up
viewer ip link set lo up
for profile in ipv4 ipv6 dual blocked broadcast; do
  ip link add lab-host type veth peer name lab-view netns "$viewer_pid"
  ip link set lab-host addrgenmode none up
  viewer ip link set lab-view addrgenmode none up
  if [[ $profile != ipv4 ]]; then
    ip -6 addr add fe80::100/64 dev lab-host nodad
    viewer ip -6 addr add fe80::101/64 dev lab-view nodad
  fi
  if [[ $profile != ipv6 ]]; then
    ip addr add 10.57.0.1/24 dev lab-host
    viewer ip addr add 10.57.0.2/24 dev lab-view
  fi
  case "$profile" in
    ipv6)
      tc qdisc add dev lab-host root netem delay 45ms 7ms seed 4200
      viewer tc qdisc add dev lab-view root netem delay 45ms 7ms seed 4201
      ;;
    dual)
      tc qdisc add dev lab-host root netem delay 25ms 5ms loss 0.5% seed 4200
      viewer tc qdisc add dev lab-view root netem delay 25ms 5ms loss 0.5% seed 4201
      ;;
    blocked|broadcast)
      viewer tc qdisc add dev lab-view clsact
      for family in ip ipv6; do
        viewer tc filter add dev lab-view ingress protocol "$family" \
          flower ip_proto udp dst_port 5353 action drop
      done
      ;;
  esac
  test_name=lan::mdns::tests::lan_dns_sd_paths
  timeout 10s env XDG_CONFIG_HOME="$scratch/$profile/host" \
    CAMELLIA_MDNS_TEST_ROLE=host CAMELLIA_MDNS_TEST_NETWORK="$profile" \
    "$client_test_bin" --exact "$test_name" --ignored --nocapture &
  host_pid=$!
  sleep 0.4
  viewer timeout 8s env XDG_CONFIG_HOME="$scratch/$profile/viewer" \
    CAMELLIA_MDNS_TEST_ROLE=viewer CAMELLIA_MDNS_TEST_NETWORK="$profile" \
    "$client_test_bin" --exact "$test_name" --ignored --nocapture
  wait "$host_pid"
  unset host_pid
  ip link del lab-host
done

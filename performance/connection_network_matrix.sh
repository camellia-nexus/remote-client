# Sourced by connection_network_lab.sh inside its private network namespace.

validate_matrix() {
  case "$matrix:$scenario" in
    :*) return ;;
    qos:live-auto|qos:live-tcp|qos:live-udp|qos:live-relay|qos:live-wss) ;;
    decoder:live-tcp|shared:live-tcp|mixed:live-tcp|relay:live-relay|relay:live-wss) ;;
    *) echo "Unsupported matrix/scenario: $matrix/$scenario" >&2; exit 2 ;;
  esac
  case "$sessions:$topology" in
    [1-8]:fanout|[1-8]:fanin|[1-8]:isolated|[1-8]:cgnat|[2-8]:ring) ;;
    *) echo "Use 1–8 sessions and fanout, fanin, isolated, cgnat, or ring" >&2; exit 2 ;;
  esac
  case "$matrix:$sessions:$topology" in
    qos:1:fanout|decoder:2:fanout|decoder:2:fanin|shared:[2-8]:fanout|shared:[2-8]:fanin|mixed:[1-8]:fanout|relay:*:isolated|relay:*:cgnat|relay:*:fanout|relay:*:ring) ;;
    *) echo "Unsupported matrix/session count/topology" >&2; exit 2 ;;
  esac
}

setup_matrix_topology() {
  hosts=("$host")
  viewers=("$viewer")
  targets=(61381001)
  [[ -n $matrix ]] || return 0
  local i
  if [[ $topology == cgnat ]]; then
    new_namespace
    router=$namespace
    attach_wan "$router" 3
    snat_chain "$router"
    in_net "$router" nft add rule ip lab_nat post oifname wan0 counter masquerade
    private_link "$router" "$viewer" 100.64.1 access-0
  fi
  for ((i=1; i<sessions; i++)); do
    if [[ $topology == fanout ]]; then
      targets+=(61381001)
    else
      new_namespace
      hosts+=("$namespace")
      attach_wan "$namespace" "$((20 + i))"
      targets+=("$((61381001 + i * 2))")
    fi
    if [[ $topology == fanin ]]; then
      viewers+=("$viewer")
      continue
    fi
    if [[ $topology == ring ]]; then continue; fi
    new_namespace
    viewers+=("$namespace")
    if [[ $topology == cgnat ]]; then
      private_link "$router" "$namespace" "100.64.$((1 + i))" "access-$i"
    else
      attach_wan "$namespace" "$((40 + i))"
    fi
  done
  if [[ $topology == ring ]]; then
    viewers=("${hosts[@]:1}" "${hosts[0]}")
  fi
}

policy_endpoint() {
  local pid=$1 dst=$2 web_port=$3
  local -a tcp_filter=(ip_proto tcp dst_ip "$dst")
  if [[ -n $web_port ]]; then tcp_filter+=(dst_port "$web_port"); fi
  in_net "$pid" tc qdisc add dev wan0 root handle 1: prio bands 3 \
    priomap 2 2 2 2 2 2 2 2 2 2 2 2 2 2 2 2
  in_net "$pid" tc filter add dev wan0 parent 1: protocol ip pref 10 flower "${tcp_filter[@]}" classid 1:1
  in_net "$pid" tc filter add dev wan0 parent 1: protocol ip pref 20 flower ip_proto udp dst_ip "$dst" classid 1:2
}

policy_rate() {
  local pid=$1 band=$2 seed=$3 rate=$4 delay=$5 jitter=$6 loss=$7
  in_net "$pid" tc qdisc replace dev wan0 parent "1:$band" handle "1$band:" netem \
    limit 160 rate "$rate" delay "$delay" "$jitter" loss random "$loss" seed "$seed"
}

policy_profile() {
  local profile=$1 seed=${CAMELLIA_LAB_SEED:-4200}
  local -a fast=(24mbit 12ms 2ms 0%) weak=(750kbit 55ms 12ms 1%) reverse=(96kbit 65ms 9ms 0.5%)
  local band
  case "$profile" in
    tcp-favored)
      policy_rate "$host" 1 "$seed" "${fast[@]}"; policy_rate "$viewer" 1 "$((seed + 1))" "${fast[@]}"
      policy_rate "$host" 2 "$((seed + 2))" "${weak[@]}"; policy_rate "$viewer" 2 "$((seed + 3))" "${fast[@]}" ;;
    udp-favored)
      policy_rate "$host" 2 "$((seed + 2))" "${fast[@]}"; policy_rate "$viewer" 2 "$((seed + 3))" "${fast[@]}"
      policy_rate "$host" 1 "$seed" "${weak[@]}"; policy_rate "$viewer" 1 "$((seed + 1))" "${fast[@]}" ;;
    reverse)
      policy_rate "$viewer" 1 "$((seed + 1))" "${reverse[@]}"
      policy_rate "$viewer" 2 "$((seed + 3))" "${reverse[@]}" ;;
    cut-tcp|cut-udp)
      band=1
      if [[ $profile == cut-udp ]]; then band=2; fi
      policy_rate "$host" "$band" "$seed" 24mbit 12ms 2ms 100% ;;
    recovered)
      for band in 1 2; do
        policy_rate "$host" "$band" "$((seed + band * 2 - 2))" "${fast[@]}"
        policy_rate "$viewer" "$band" "$((seed + band * 2 - 1))" "${fast[@]}"
      done ;;
    *) echo "Unknown QoS profile: $profile" >&2; return 2 ;;
  esac
}

reverse_token_policer() {
  local protocol=$1 dst=$2 port=$3
  local rate=${CAMELLIA_LAB_POLICE_RATE:-96kbit} burst=${CAMELLIA_LAB_POLICE_BURST:-2kb}
  local -a match=(ip_proto "$protocol" dst_ip "$dst")
  if [[ -n $port ]]; then match+=(dst_port "$port"); fi
  in_net "$viewer" tc qdisc add dev wan0 clsact
  in_net "$viewer" tc filter add dev wan0 egress protocol ip pref 10 flower "${match[@]}" \
    action police rate "$rate" burst "$burst" conform-exceed drop/ok
}

block_native_relay() {
  local peer=$1
  in_net "$peer" nft add table inet lab_native
  in_net "$peer" nft 'add chain inet lab_native output { type filter hook output priority 0; }'
  in_net "$peer" nft add rule inet lab_native output ip daddr 198.18.0.1 tcp dport 21117 counter reject with tcp reset
}

shared_shape() {
  if [[ $topology == fanout ]]; then
    bottleneck=(in_net "$host" tc)
    bottleneck_dev=wan0
    match=dst_ip
  else
    bottleneck=(tc)
    bottleneck_dev=edge-3
    match=src_ip
  fi
  local limit=${CAMELLIA_LAB_SHARED_KBIT:-2400}
  "${bottleneck[@]}" qdisc add dev "$bottleneck_dev" root handle 2: htb default 90
  "${bottleneck[@]}" class add dev "$bottleneck_dev" parent 2: classid 2:1 htb rate "${limit}kbit"
  "${bottleneck[@]}" class add dev "$bottleneck_dev" parent 2: classid 2:90 htb rate 100mbit quantum 1514
  local i address rate
  rate=$((limit / sessions))
  for ((i=0; i<sessions; i++)); do
    if [[ $topology == fanout ]]; then address=$((40 + i)); else address=$((20 + i)); fi
    if ((i == 0)); then
      if [[ $topology == fanout ]]; then address=3; else address=2; fi
    fi
    "${bottleneck[@]}" class add dev "$bottleneck_dev" parent 2:1 classid "2:$((10 + i))" \
      htb rate "${rate}kbit" ceil "${limit}kbit" quantum 1514
    "${bottleneck[@]}" qdisc add dev "$bottleneck_dev" parent "2:$((10 + i))" fq_codel limit 128
    "${bottleneck[@]}" filter add dev "$bottleneck_dev" parent 2: protocol ip pref "$((10 + i))" flower \
      "$match" "198.18.0.$address" classid "2:$((10 + i))"
  done
}

shared_weights() {
  local foreground=$1 limit=${CAMELLIA_LAB_SHARED_KBIT:-2400} i rate weight total=$sessions
  if ((foreground >= 0)); then total=$((sessions + 1)); fi
  for ((i=0; i<sessions; i++)); do
    weight=1
    if ((i == foreground)); then weight=2; fi
    rate=$((limit * weight / total))
    "${bottleneck[@]}" class change dev "$bottleneck_dev" parent 2:1 classid "2:$((10 + i))" \
      htb rate "${rate}kbit" ceil "${limit}kbit" quantum 1514
  done
}

mixed_traffic() {
  local file_pid udp_pid
  python3 -c 'import random, sys; open(sys.argv[1], "wb").write(random.Random(4200).randbytes(3 * 1024 * 1024))' \
    "$scratch/file-fixture.bin"
  in_net "$viewer" python3 -u "$lab_files/network_traffic.py" receive > "$scratch/udp-receive.log" 2>&1 &
  udp_pid=$!
  children+=("$udp_pid")
  wait_for grep -q READY "$scratch/udp-receive.log"
  set_phase baseline; sleep 6
  run_peer "$viewer" file 10 "${targets[0]}" > "$scratch/file.log" 2>&1 &
  file_pid=$!
  children+=("$file_pid")
  wait_for test -f "$scratch/file-requested"
  set_phase file-only; sleep 5
  set_phase file-plus-udp
  in_net "$host" python3 "$lab_files/network_traffic.py" send > "$scratch/udp-send.log" 2>&1
  set_phase recovered; sleep 9
  wait "$file_pid"
  wait "$udp_pid"
  grep '^FILE ' "$scratch/file.log"
  grep -h '^UDP ' "$scratch"/udp-*.log
}

relay_idle() {
  local data_sockets
  data_sockets=$(ss -Hnt state established '( sport = :21117 or sport = :21119 )') || return
  [[ -z $data_sockets ]]
}

report_cpu() {
  local i stats
  for i in "${!host_pids[@]}"; do
    stats=$(ps --ppid "${host_pids[i]}" -o cputimes=,rss=)
    printf 'HOST_RESOURCE phase=%s host=%d cpu_seconds_rss_kib=%s\n' "$1" "$i" "$stats"
  done
}

run_matrix() {
  local i id first second viewer_destination viewer_port=
  local -a viewer_pids=() host_pids=()
  CAMELLIA_LAB_WAIT_TICKS=${CAMELLIA_LAB_WAIT_TICKS:-360}
  if [[ $matrix == qos ]]; then
    case "$scenario" in
      live-relay) viewer_destination=198.18.0.1; viewer_port=21117; policy_endpoint "$host" "$viewer_destination" "$viewer_port" ;;
      live-wss) viewer_destination=198.18.0.1; viewer_port=443; policy_endpoint "$host" "$viewer_destination" "$viewer_port" ;;
      *) viewer_destination=198.18.0.2; policy_endpoint "$host" 198.18.0.3 '' ;;
    esac
    policy_endpoint "$viewer" "$viewer_destination" "$viewer_port"
    first=${CAMELLIA_LAB_START_FAVOR:-tcp}-favored
    second=udp-favored
    if [[ $first == udp-favored ]]; then second=tcp-favored; fi
    if [[ ${CAMELLIA_LAB_NATIVE_ONLY:-} == 1 && $viewer_destination != 198.18.0.1 ]]; then
      block_native_relay "$host"
      block_native_relay "$viewer"
    fi
    if [[ ${CAMELLIA_LAB_SETUP_PROFILE:-} == neutral ]]; then
      policy_profile recovered
    else
      policy_profile "$first"
    fi
  fi
  for i in "${!hosts[@]}"; do
    id=$((61381001 + i * 2))
    run_peer "${hosts[i]}" host "$i" "$id" > "$scratch/matrix-host-$i.log" 2>&1 &
    host_pids+=("$!")
    children+=("$!")
  done
  for i in "${!hosts[@]}"; do
    wait_for grep -q "Persisting peer $((61381001 + i * 2))" "$scratch/identity.log"
  done
  if [[ $matrix == shared || $matrix == mixed ]]; then shared_shape; fi
  local initial=$sessions
  if [[ $matrix == relay && $sessions -gt 1 ]]; then initial=$((sessions - 1)); fi
  for ((i=0; i<initial; i++)); do
    run_peer "${viewers[i]}" viewer "$i" "${targets[i]}" "ready-$i" > "$scratch/matrix-viewer-$i.log" 2>&1 &
    viewer_pids+=("$!")
    children+=("$!")
  done
  for ((i=0; i<initial; i++)); do wait_for test -f "$scratch/ready-$i"; done
  if [[ $matrix == decoder ]]; then report_cpu start; fi
  case "$matrix" in
    qos)
      live_phase "$first" 7 policy_profile "$first"
      live_phase "$second" 8 policy_profile "$second"
      live_phase reverse-shaped 7 policy_profile reverse
      case "${CAMELLIA_LAB_TOKEN_POLICE:-}" in
        tcp|udp)
          policy_profile recovered
          live_phase reverse-token-police 5 reverse_token_policer "$CAMELLIA_LAB_TOKEN_POLICE" \
            "$viewer_destination" "$viewer_port"
          in_net "$viewer" tc -s filter show dev wan0 egress
          in_net "$viewer" tc qdisc del dev wan0 clsact
          ;;
      esac
      case "${CAMELLIA_LAB_CUT_PROTOCOL:-}" in
        tcp|udp) live_phase "cut-$CAMELLIA_LAB_CUT_PROTOCOL" 2 policy_profile "cut-$CAMELLIA_LAB_CUT_PROTOCOL" ;;
      esac
      live_phase recovered 9 policy_profile recovered
      ;;
    decoder)
      set_phase baseline; sleep 8
      set_phase decoder-cap; sleep 14
      set_phase recovered; sleep 12
      ;;
    shared)
      live_phase equal 8 shared_weights -1
      live_phase foreground-0 10 shared_weights 0
      live_phase foreground-1 10 shared_weights 1
      live_phase equal-again 10 shared_weights -1
      "${bottleneck[@]}" -s class show dev "$bottleneck_dev"
      ;;
    mixed)
      mixed_traffic
      ;;
    relay)
      set_phase baseline; sleep 7
      if ((initial < sessions)); then
        i=$initial
        run_peer "${viewers[i]}" viewer "$i" "${targets[i]}" "ready-$i" > "$scratch/matrix-viewer-$i.log" 2>&1 &
        viewer_pids+=("$!")
        children+=("$!")
        wait_for test -f "$scratch/ready-$i"
      fi
      set_phase all-connected; sleep 12
      if ((initial < sessions)); then
        touch "$scratch/ready-$initial.stop"
        set_phase after-leave; sleep 7
      fi
      ;;
  esac
  set_phase end
  for i in "${!viewer_pids[@]}"; do wait "${viewer_pids[i]}"; done
  if [[ $matrix == decoder ]]; then report_cpu end; fi
  if [[ $matrix == relay ]]; then
    wait_for relay_idle
    echo "RELAY established_data_sockets_after_exit=0"
  fi
  echo "MATRIX $matrix transport=$scenario topology=$topology sessions=$sessions seed=${CAMELLIA_LAB_SEED:-4200}"
  for i in "${!viewer_pids[@]}"; do
    echo "VIEWER $i"
    grep -E '^(SESSION|ECHO|LIVE) ' "$scratch/matrix-viewer-$i.log"
  done
  if [[ $topology == cgnat ]]; then in_net "$router" nft list chain ip lab_nat post; fi
  grep -E 'Adaptive video|slow|Buffer' "$scratch"/matrix-host-*.log | tail -n 30 || true
}

#!/usr/bin/env bash

# asset ID = filename without extension
# message = file’s JSON string

set -euo pipefail

SLEEP_INTERVAL=5
INP_DIR="/home/twin/transactions"
OUT_DIR="/home/twin/processed"

BASE_PATH="/home/twin/hyperledger-fabric/fabric-samples/test-network"

while true; do
  files=("$INP_DIR"/*.json)
  
  if [ "${#files[@]}" -eq 1 ] && [ "${files[0]}" = "$INP_DIR/*.json" ]; then
    sleep "$SLEEP_INTERVAL"
    continue
  fi

  declare -a times_ms
  success=0
  fail=0

  for file in "${files[@]}"; do
    asset_id="$(basename "$file" .json)"

    raw_json=$(jq -c . "$file")
    msg=$(printf '%s' "$raw_json" | sed 's/"/\\"/g')

    echo "Invoking CreateAsset for $asset_id with message: $raw_json"

    start_ns=$(date +%s%N)
    if peer chaincode invoke \
      -o localhost:7050 \
      --ordererTLSHostnameOverride orderer.example.com \
      --tls \
      --cafile "${BASE_PATH}/organizations/ordererOrganizations/example.com/orderers/orderer.example.com/msp/tlscacerts/tlsca.example.com-cert.pem" \
      -C mychannel \
      -n basic \
      --peerAddresses localhost:7051 \
      --tlsRootCertFiles "${BASE_PATH}/organizations/peerOrganizations/org1.example.com/peers/peer0.org1.example.com/tls/ca.crt" \
      --peerAddresses localhost:9051 \
      --tlsRootCertFiles "${BASE_PATH}/organizations/peerOrganizations/org2.example.com/peers/peer0.org2.example.com/tls/ca.crt" \
      -c "{\"function\":\"CreateAsset\",\"Args\":[\"${asset_id}\",\"${msg}\",\"10\",\"HMI\",\"1200\"]}"; then

      echo "Transaction succeeded for $asset_id."
      mv "$file" "$OUT_DIR/"
      success=$(( success + 1 ))

    else
      echo "ERROR invoking chaincode for $asset_id. Leaving file in place for retry."
      fail=$(( fail + 1 ))
    fi
    end_ns=$(date +%s%N)

    elapsed_ms=$(( (end_ns - start_ns) / 1000000 ))
    times_ms+=($elapsed_ms)
    echo "Transaction took ${elapsed_ms} ms"

    # small pause between files to reduce load
    sleep 1
  done
  
  # Total iterations
  count=${#times_ms[@]}

  # Initialize sum/min/max
  sum=0
  min=${times_ms[0]}
  max=${times_ms[0]}

  for t in "${times_ms[@]}"; do
    (( sum += t ))
    (( t < min )) && min=$t
    (( t > max )) && max=$t
  done
  avg=$(( sum / count ))
  sqsum=0
  for t in "${times_ms[@]}"; do
    diff=$(( t - avg ))
    sqsum=$(( sqsum + diff * diff ))
  done
  stddev=$(awk "BEGIN { printf \"%.2f\", sqrt( $sqsum / $count ) }")

  cat <<EOF

===== Loop Metrics =====
Total iterations : $count
Succeeded        : $success
Failed           : $fail

Min time         : ${min} ms
Max time         : ${max} ms
Average time     : ${avg} ms
Std. deviation   : ${stddev} ms
========================

EOF

done
done

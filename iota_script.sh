#!/usr/bin/env bash
# IOTA Transaction Processing Script
# Processes JSON files from input directory and creates IOTA transactions
set -uo pipefail

SLEEP_INTERVAL=5
INP_DIR="/home/twin/transactions"
OUT_DIR="/home/twin/processed_iota"
IOTA_ADDRESS="0x38be859aed2df088c57f13358924663792cb09c39aae74342d5975c033daab52"
GAS_BUDGET=2000000

# Create output directory if it doesn't exist
mkdir -p "$OUT_DIR"

echo "Starting IOTA transaction processor..."
echo "Input directory: $INP_DIR"
echo "Output directory: $OUT_DIR"
echo "IOTA address: $IOTA_ADDRESS"

while true; do
  files=("$INP_DIR"/*.json)
  
  # Check if no files exist
  if [ "${#files[@]}" -eq 1 ] && [ "${files[0]}" = "$INP_DIR/*.json" ]; then
    echo "No files found. Sleeping for $SLEEP_INTERVAL seconds..."
    sleep "$SLEEP_INTERVAL"
    continue
  fi
  
  declare -a times_ms
  success=0
  fail=0
  
  echo "Processing ${#files[@]} file(s)..."
  
  for file in "${files[@]}"; do
    asset_id="$(basename "$file" .json)"
    raw_json=$(jq -c . "$file")
    
    echo "Processing transaction for asset ID: $asset_id"
    echo "Transaction data: $raw_json"
    
    # Get available gas coins and check balance
    echo "Checking gas coins for address: $IOTA_ADDRESS"
    gas_output=$(iota client gas "$IOTA_ADDRESS" --json)
    
    if [ $? -ne 0 ]; then
      echo "ERROR: Failed to get gas coins: $gas_output"
      fail=$(( fail + 1 ))
      continue
    fi
    
    # Find a gas coin with sufficient balance (at least GAS_BUDGET)
    gas_id=""
    gas_balance=0
    
    while IFS= read -r coin; do
      coin_id=$(echo "$coin" | jq -r '.gasCoinId')
      coin_balance=$(echo "$coin" | jq -r '.nanosBalance')
      
      if [ "$coin_balance" -ge "$GAS_BUDGET" ]; then
        gas_id="$coin_id"
        gas_balance="$coin_balance"
        break
      fi
    done < <(echo "$gas_output" | jq -c '.[]')
    
    if [ -z "$gas_id" ] || [ "$gas_id" = "null" ]; then
      echo "ERROR: No gas coins with sufficient balance (>= $GAS_BUDGET nanos) available"
      echo "Available gas coins:"
      echo "$gas_output" | jq '.[] | {gasCoinId: .gasCoinId, balance: .nanosBalance}'
      echo "Consider requesting more gas from faucet or reducing gas budget"
      fail=$(( fail + 1 ))
      continue
    fi
    
    echo "Using gas object: $gas_id (balance: $gas_balance nanos)"
    
    # No need to warn since we already selected a coin with sufficient balance
    
    start_ns=$(date +%s%N)
    
    # Create IOTA transaction with the JSON data as metadata
    # Using pay-iota with minimal amount (1 nano) to create a transaction record
    echo "Executing transaction..."
    tx_output=$(iota client pay-iota \
      --amounts 1 \
      --recipients "$IOTA_ADDRESS" \
      --input-coins "$gas_id" \
      --gas-budget "$GAS_BUDGET" \
      --json 2>&1)
    
    if [ $? -eq 0 ]; then
      echo "$tx_output" > "/tmp/iota_tx_${asset_id}.json"
      
      echo "IOTA transaction succeeded for asset ID: $asset_id"
      
      # Get transaction digest for logging
      tx_digest=$(jq -r '.digest' "/tmp/iota_tx_${asset_id}.json")
      echo "Transaction digest: $tx_digest"
      
      # Store transaction result with original data
      jq --arg asset_id "$asset_id" --arg tx_digest "$tx_digest" --argjson original_data "$raw_json" \
        '. + {
          "asset_id": $asset_id,
          "transaction_digest": $tx_digest,
          "original_data": $original_data,
          "processed_timestamp": now
        }' "/tmp/iota_tx_${asset_id}.json" > "$OUT_DIR/${asset_id}_processed.json"
      
      # Move original file to processed directory
      mv "$file" "$OUT_DIR/"
      
      # Clean up temp file
      rm "/tmp/iota_tx_${asset_id}.json"
      
      success=$(( success + 1 ))
      
    else
      echo "ERROR: IOTA transaction failed for asset ID: $asset_id"
      echo "Transaction output: $tx_output"
      echo "Leaving file in place for retry."
      fail=$(( fail + 1 ))
      
      # Clean up temp file on failure
      rm -f "/tmp/iota_tx_${asset_id}.json"
    fi
    
    end_ns=$(date +%s%N)
    elapsed_ms=$(( (end_ns - start_ns) / 1000000 ))
    times_ms+=($elapsed_ms)
    echo "Transaction took ${elapsed_ms} ms"
    
    # Small pause between files to reduce load
    sleep 1
  done
  
  # Calculate and display metrics if we processed any files
  if [ ${#times_ms[@]} -gt 0 ]; then
    count=${#times_ms[@]}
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
===== IOTA Transaction Metrics =====
Total iterations : $count
Succeeded        : $success
Failed           : $fail
Min time         : ${min} ms
Max time         : ${max} ms
Average time     : ${avg} ms
Std. deviation   : ${stddev} ms
====================================
EOF
  fi
  
  # Reset arrays for next iteration
  unset times_ms
  
  echo "Completed processing batch. Waiting for next batch..."
  sleep "$SLEEP_INTERVAL"
done

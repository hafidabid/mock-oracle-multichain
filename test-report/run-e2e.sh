#!/usr/bin/env bash
# Clean end-to-end run: 2 anvil chains -> deploy oracle -> backend -> push prices. Needs: anvil, node>=22.13, npm install done.
set -u; cd "$(dirname "$0")/.."; S=${SCRATCH:-/tmp/eq-e2e}; mkdir -p $S
pkill -f backend/src/server.js; pkill anvil; sleep 1; rm -f $S/e2e.db $S/e2e.db-shm $S/e2e.db-wal
anvil --port 8545 --chain-id 31337 --block-time 1 > $S/anvil1.log 2>&1 & anvil --port 8546 --chain-id 31338 --block-time 1 > $S/anvil2.log 2>&1 & sleep 3
export PORT=3000 HOST=127.0.0.1 DATABASE_PATH=$S/e2e.db ADMIN_USERNAME=admin ADMIN_PASSWORD=change-this-long-password ADMIN_API_KEY=change-this-long-api-key SESSION_SECRET=change-this-session-secret-to-at-least-32-characters
export DEMO_MODE=true FEEDER_ENABLED=false MAX_PRICE_AGE_SECONDS=3600 ALLOW_SIMULATION_ONCHAIN=true ANVIL_A_RPC_URL=http://127.0.0.1:8545 ANVIL_B_RPC_URL=http://127.0.0.1:8546
# public anvil dev keys: #0 admin/deployer, #1 updater, #2 asset manager (read from anvil log, local only)
export DEPLOYER_PRIVATE_KEY=$(grep -E '^\(0\) 0x[0-9a-f]{64}' $S/anvil1.log | awk '{print $2}')
export ORACLE_UPDATER_PRIVATE_KEY=$(grep -E '^\(1\) 0x[0-9a-f]{64}' $S/anvil1.log | awk '{print $2}')
export ASSET_MANAGER_PRIVATE_KEY=$(grep -E '^\(2\) 0x[0-9a-f]{64}' $S/anvil1.log | awk '{print $2}')
export ORACLE_ADMIN_ADDRESS=0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266
npm run compile >/dev/null 2>&1
ORA=$(npm run -s deploy -- 31337 ANVIL_A_RPC_URL 2>/dev/null | tee test-report/evidence/deploy-a.txt | grep oracleAddress | cut -d'"' -f4)
npm run -s deploy -- 31338 ANVIL_B_RPC_URL 2>/dev/null > test-report/evidence/deploy-b.txt
for p in 8545 8546; do for t in 0x00000000000000000000000000000000000a0001 0x00000000000000000000000000000000000a0002; do cast rpc anvil_setCode $t 0x600160005260206000f3 --rpc-url http://127.0.0.1:$p >/dev/null; done; done
cat > $S/seed.json <<J
{"assets":[{"symbol":"AAPL","exchange":"NASDAQ","name":"Apple Inc.","providerSymbol":"AAPL"},{"symbol":"NVDA","exchange":"NASDAQ","name":"NVIDIA","providerSymbol":"NVDA"}],
"chains":[{"chainId":31337,"name":"Anvil A","mode":"evm","rpcEnvKey":"ANVIL_A_RPC_URL","oracleAddress":"$ORA"},{"chainId":31338,"name":"Anvil B","mode":"evm","rpcEnvKey":"ANVIL_B_RPC_URL","oracleAddress":"$ORA"}],
"deployments":[{"symbol":"AAPL","exchange":"NASDAQ","chainId":31337,"tokenAddress":"0x00000000000000000000000000000000000a0001"},{"symbol":"NVDA","exchange":"NASDAQ","chainId":31337,"tokenAddress":"0x00000000000000000000000000000000000a0002"},{"symbol":"AAPL","exchange":"NASDAQ","chainId":31338,"tokenAddress":"0x00000000000000000000000000000000000a0001"}]}
J
npm run -s seed -- $S/seed.json 2>&1 | tail -1
npm start > $S/server.log 2>&1 & sleep 3
echo "oracle=$ORA"
# bootstrap prices + initial pushes (asset registration takes one tx per cycle per chain)
K="Authorization: Bearer change-this-long-api-key"; J='Content-Type: application/json'; H=http://127.0.0.1:3000/api/v1
A=$(curl -s $H/assets); id(){ echo "$A" | python3 -c "import json,sys;print([a for a in json.load(sys.stdin) if a['symbol']=='$1'][0]['asset_id'])"; }
AAPL=$(id AAPL); NVDA=$(id NVDA); echo "$AAPL $NVDA" > $S/ids
curl -s -X PATCH -H "$K" -H "$J" -d "{\"assetId\":\"$AAPL\",\"price\":\"230.42\"}" $H/admin/simulation/prices >/dev/null
curl -s -X PATCH -H "$K" -H "$J" -d "{\"assetId\":\"$NVDA\",\"price\":\"140.85\"}" $H/admin/simulation/prices >/dev/null
for i in 1 2 3 4 5; do curl -s -X POST -H "$K" -H "$J" -d '{}' $H/admin/sync >/dev/null; sleep 1; done

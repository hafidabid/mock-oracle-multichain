#!/usr/bin/env bash
# Scenario checks against the running e2e stack (run after run-e2e.sh + initial pushes)
cd "$(dirname "$0")/.."; S=${SCRATCH:-/tmp/eq-e2e}; read AAPL NVDA < $S/ids
K="Authorization: Bearer change-this-long-api-key"; J='Content-Type: application/json'; H=http://127.0.0.1:3000/api/v1
O=0x5fbdb2315678afecb367f032d93f642f64180aa3; A=http://127.0.0.1:8545; B=http://127.0.0.1:8546
TOK=0x00000000000000000000000000000000000a0001
sync(){ curl -s -X POST -H "$K" -H "$J" -d '{}' $H/admin/sync; echo; }
sim(){ curl -s -X PATCH -H "$K" -H "$J" -d "{\"assetId\":\"$1\",\"price\":\"$2\",\"marketOpen\":$3}" $H/admin/simulation/prices >/dev/null; }
usd(){ cast call $O "getPrice(bytes32)(uint256)" $1 --rpc-url $2 2>&1 | awk '/^[0-9]/{printf "%.2f USD (raw %s)\n",$1/1e8,$1;f=1} END{if(!f)print "REVERT"}'; }
echo "### S1  Baseline: on-chain getPrice(AAPL) on both chains"; echo -n "chain 31337: "; usd $AAPL $A; echo -n "chain 31338: "; usd $AAPL $B
echo; echo "### S2  getPriceByToken(token alias) on chain 31337 (token $TOK)"; cast call $O "getPriceByToken(address)(uint256)" $TOK --rpc-url $A
echo; echo "### S3  Price move 230.42 -> 236.10 (>50bps) -> push -> readback"; sim $AAPL 236.10 true; sync; sleep 1; echo -n "chain 31337: "; usd $AAPL $A; echo -n "chain 31338: "; usd $AAPL $B
echo; echo "### S4  Deviation policy (scheduler, threshold 50bps, heartbeat 1h): 4bps move must NOT push; 1% move must push"
curl -s -X PATCH -H "$K" -H "$J" -d '{"polling_interval_ms":1000,"heartbeat_ms":3600000,"deviation_threshold_bps":50,"feeder_enabled":true}' $H/admin/settings >/dev/null; echo "(waiting 32s: scheduler applies new polling interval only after its current 30s timer fires)"; sleep 32
upd(){ cast call $O "getPriceData(bytes32)(uint256,uint64,uint64,bool)" $AAPL --rpc-url $A | sed -n 3p | awk '{print $1}'; }
U=$(upd); sim $AAPL 236.20 true; sleep 5; echo "4bps move : updatedAt before=$U after=$(upd)  (unchanged => no push)  price=$(usd $AAPL $A)"
U=$(upd); sim $AAPL 238.60 true; sleep 6; echo "~1% move  : updatedAt before=$U after=$(upd)  (changed => pushed)  price=$(usd $AAPL $A)"
curl -s -X PATCH -H "$K" -H "$J" -d '{"feeder_enabled":false}' $H/admin/settings >/dev/null; sleep 2
echo; echo "### S5  Market closed -> getPrice must revert (MarketClosed 0x...), getPriceData still readable"; sim $AAPL 238.60 false; sync; sleep 1
cast call $O "getPrice(bytes32)(uint256)" $AAPL --rpc-url $A 2>&1 | tail -1; cast call $O "getPriceData(bytes32)(uint256,uint64,uint64,bool)" $AAPL --rpc-url $A
echo "selector check: MarketClosed=$(cast sig 'MarketClosed()') StalePrice=$(cast sig 'StalePrice()') Unauthorized=$(cast sig 'Unauthorized()')"
sim $AAPL 238.60 true; sync >/dev/null; sleep 1; echo -n "reopened -> "; usd $AAPL $A
echo; echo "### S6  Unauthorized signer (anvil #5) calls updatePrices -> must revert"
cast send $O "updatePrices(bytes32[],uint256[],uint64[],bool[])" "[$AAPL]" "[1]" "[$(date +%s)]" "[true]" --private-key $(grep -E '^\(5\) 0x[0-9a-f]{64}' $S/anvil1.log | awk '{print $2}') --rpc-url $A 2>&1 | tail -2
echo; echo "### S7  Stale price: fast-forward anvil chain B by 2h (maxPriceAge=3600s) -> getPrice must revert StalePrice"
cast rpc evm_increaseTime 7200 --rpc-url $B >/dev/null; cast rpc evm_mine --rpc-url $B >/dev/null
cast call $O "getPrice(bytes32)(uint256)" $AAPL --rpc-url $B 2>&1 | tail -1; echo "(chain 31337 unaffected) -> $(usd $AAPL $A)"
echo; echo "### S8  REST API: public prices, auth enforcement"
curl -s $H/prices/symbol/NASDAQ/AAPL; echo
echo -n "admin overview WITHOUT key -> HTTP "; curl -s -o /dev/null -w '%{http_code}\n' $H/admin/overview
echo -n "admin overview WITH key    -> HTTP "; curl -s -o /dev/null -w '%{http_code}\n' -H "$K" $H/admin/overview
echo -n "bad price (negative) rejected -> "; curl -s -X PATCH -H "$K" -H "$J" -d "{\"assetId\":\"$AAPL\",\"price\":\"-5\"}" $H/admin/simulation/prices; echo
echo -n "token lookup /prices/token/31337/$TOK -> "; curl -s $H/prices/token/31337/$TOK | head -c 400; echo

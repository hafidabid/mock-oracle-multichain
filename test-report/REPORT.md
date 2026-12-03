# Equity Oracle — Test Report

Date: 2026-12-03 · Commit: `91e6ebe` (clean tree) · Tools: Node 24.12, Foundry forge 1.2.2 / anvil, Chrome (Playwright)

## Verdict

**The project works end to end on a simulated multi-chain setup.** The backend registered assets and token aliases on two anvil chains, pushed prices on-chain, and the oracle contract returned them correctly. The oracle's safety rules held: closed market, stale price, unauthorized signer, and unknown asset all revert. One robustness bug was found (F1 below).

| # | Check | Result |
|---|---|---|
| 1 | Backend unit/integration tests (`npm test`) | 3/3 pass |
| 2 | Solidity tests (`forge test`) | 8/8 pass |
| 3 | Compile and deploy `PriceOracle` to 2 anvil chains (31337, 31338) | Pass |
| 4 | Backend in real-EVM mode: register chains, assets, token aliases on-chain | Pass |
| 5 | Prices pushed and read back on-chain (`cast call getPrice`) on both chains | Pass: 230.42 USD |
| 6 | `getPriceByToken` (token alias lookup) | Pass |
| 7 | Price move above deviation threshold (50 bps) is pushed | Pass |
| 8 | Move below threshold (4 bps) is not pushed (scheduler) | Pass |
| 9 | Market closed: `getPrice` reverts `MarketClosed`; reopening restores | Pass |
| 10 | Unauthorized signer calling `updatePrices` reverts `Unauthorized` | Pass |
| 11 | Stale price (anvil time +2h, max age 1h): `getPrice` reverts `StalePrice` | Pass |
| 12 | Asset registered on a subset of chains: NVDA on chain B reverts `UnknownAsset` | Pass |
| 13 | REST API: public prices, admin 401 without key / 200 with key, input validation | Pass |
| 14 | Dashboard (login, Overview, Assets, Networks, Sources, Push Logs, Settings) and OpenAPI docs | Pass (screenshots) |

## Evidence

### Unit tests and Solidity tests
![npm test](screenshots/09-npm-test.png)
![forge test](screenshots/10-forge-test.png)

### Deployment to two anvil chains
![deploy](screenshots/12-deploy-anvil-a.png)

### On-chain scenarios (anvil + cast + REST)
![scenarios](screenshots/11-onchain-scenarios.png)

### Dashboard
Login: ![login](screenshots/01-login.png)
Overview (2/2 networks aligned, snapshot #45): ![overview](screenshots/02-overview.png)
Networks (confirmed prices per chain; B only has AAPL): ![networks](screenshots/04-networks.png)
Push logs (every tx CONFIRMED, with tx hashes): ![logs](screenshots/06-push-logs.png)
Assets: ![assets](screenshots/03-assets.png) · Sources: ![sources](screenshots/05-sources.png) · Settings: ![settings](screenshots/07-settings.png)

### OpenAPI explorer (`/docs`, 25 paths)
![docs](screenshots/08-api-docs.png)

## Findings

### F1 (medium): a failed gas estimation permanently blocks a chain — FIXED
When the oracle reverts *before broadcast* (during `estimateGas`), the backend records the push as `UNKNOWN` with no tx hash. `UNKNOWN` blocks all later pushes on that chain until someone edits the database. Meanwhile `POST /admin/sync` still answers `"status":"processed"`, so the failure is silent.

- I triggered it with anvil's default auto-mine mode. After about 40 s idle, the latest block timestamp lagged the wall clock by more than the contract's 30 s `observedAt` tolerance. The contract reverted `InvalidObservation` (`0xcea61d22`) at estimation.
- Real chains mine continuously, so this trigger is unlikely there. But any transient estimation error, such as an RPC hiccup or a revert, would wedge the chain the same way.
- Evidence: ![F1](screenshots/13-finding-f1.png)
- **Fix applied** in `backend/src/chain.js`: a failure during `simulateContract` (before any broadcast) is tagged `preBroadcast` and recorded as `FAILED` (retried next cycle, logged as WARN). `UNKNOWN` is now only used if the failure happens at or after broadcast.
- **Verified** (`evidence/finding-F1-fix-verification.txt`): with the chain idle 45 s, the push was recorded `FAILED` instead of `UNKNOWN`. After a block was mined, the next sync went through and on-chain AAPL became 250.00. `npm test` still passes 3/3.
- Not changed: `/admin/sync` still reports `"processed"` per chain even when that chain's push failed or is blocked. The status is visible in Push Logs and the logs.

### Minor observations
- Changing `polling_interval_ms` only takes effect after the already-armed timer fires (up to 30 s with the default).
- `/admin/sync` is a forced push (ignores the deviation threshold), as designed. Only the scheduler applies the threshold.
- Asset registration on a chain takes one transaction per cycle, so a chain with 2 tokens needed about 3 sync cycles before prices appeared.
- The Playwright bundled Chromium was unusable on this machine, so I used installed Chrome. This does not affect the project.

## Limits of this test
Simulated price source on local anvil, not real market data and not a public testnet. Twelve Data and Finnhub adapters were not tested (no API keys). Tokens were stub contracts (`anvil_setCode`). Chain B's clock was fast-forwarded in S7, so the Networks screenshot shows its "written" time as +2h.

## Reproduce
```bash
npm install && npm test && (cd contracts && forge test)
SCRATCH=/tmp/eq-e2e test-report/run-e2e.sh      # 2 anvil chains + deploy + backend + initial pushes
SCRATCH=/tmp/eq-e2e test-report/scenarios.sh    # scenarios S1–S8 (about 1 min)
```
Raw logs are in `test-report/evidence/`.

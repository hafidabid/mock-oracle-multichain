# Equity Oracle — multi-chain price infrastructure

Self-hosted hackathon MVP: one centralized price feeder, SQLite persistence, dynamic ticker/token registry, one Solidity oracle per EVM chain, and an authenticated control plane.

**Testnet/demo only. Not audited.** Simulation prices and simulated RPC adapters are not actual market data or on-chain transactions. No tokenization, backing, stablecoin issuance, collateral/liquidation, or cross-chain supply synchronization is included; integrate your own protocol with `IPriceOracle.sol`.

## 1. Run locally (no npm install needed for offline demo)

Requirements: Node.js **22.13+** (tested 22.16.0). Node's native SQLite may emit an experimental-feature warning.

```bash
cp .env.example .env
# Replace demo credentials/secrets for any shared deployment.
npm run seed
npm start
```

Open http://127.0.0.1:3000. Initial username `admin`, password `change-this-long-password` from the example environment. On first launch with `DEMO_MODE=true` and empty assets, four illustrative tickers (AAPL, NVDA, TSLA, MSFT) and three **local simulated** network adapters are automatically seeded. Seeder is idempotent. The first scheduled cycle populates price observations and simulated chain confirmations. Do not use the placeholder addresses on a live chain.

Go to Sources → change a simulation price or enable random movement in Settings → wait at least one second → Overview → Push prices now → Push Logs / Networks. In Assets you can add a ticker, then bind a token address on a chain. Manual pushes and scheduled pushes share the same worker. A worker cycle can be busy; retry admin mutations afterward.

`/docs` is a local interactive OpenAPI explorer without dependencies; `npm install` installs standard Swagger UI as an optional package, then `/docs` uses Swagger UI. `/openapi.json` is always available. Authorize admin calls using the `ADMIN_API_KEY` from `.env`.

## 2. Real EVM testnet setup

1. Install dependencies on a machine with npm access: `npm install`. Check `npm ls viem solc swagger-ui-dist` (optional dependencies can fail to install silently). The offline simulation does not need these packages.
2. Copy `.env.example`; set `DEMO_MODE=false`. Use a **new database file** (e.g. `DATABASE_PATH=./data/testnet.db`), not the simulated database. Set testnet RPC URLs, funded updater and asset-manager private keys, optional `DEPLOYER_PRIVATE_KEY` and `ORACLE_ADMIN_ADDRESS`. Do not use a mainnet or valuable wallet.
3. Set `FEEDER_ENABLED=false` initially. Choose an actual data provider in the dashboard and set its API key in the server environment. To deliberately demonstrate simulated prices on an actual testnet, explicitly set `ALLOW_SIMULATION_ONCHAIN=true`; keep all such deployments isolated from real-value protocols. It is false by default.
4. Compile and deploy one oracle to each chain:

```bash
npm run compile
npm run deploy -- 84532 BASE_SEPOLIA_RPC_URL
npm run deploy -- 421614 ARBITRUM_SEPOLIA_RPC_URL
```

The deploy command verifies the RPC chain ID, deploys PriceOracle with admin/updater/manager roles, and prints the address. Alternatively use Foundry (`cd contracts && forge build && forge test`) and deploy with your preferred script. Constructor args: `address admin, address updater, address manager, uint64 maxPriceAge`. Use an independently controlled admin, and fund both transaction signers.

5. Register each deployed oracle under Networks, selecting Real EVM RPC. RPC env key must exist and end in `_RPC_URL`. Enter chain ID, oracle address and optional HTTPS explorer base URL. Add tickers and token addresses using Assets. Each token must already have contract bytecode on the relevant chain. Verify token/share ratio and underlying manually. Registration proceeds one transaction at a time per chain; scheduled cycles or manual pushes continue reconciliation. An asset can be registered on a subset of chains.
6. Select a configured price source and test it. Enable scheduler or manually push. Check chain receipts and actual contract readbacks in Push Logs and Networks. For genuine EVM transactions, explorer links are provided if configured. Simulated transactions have no explorer links.

### Seeder for real deployments

Edit a copy of `seeds/config.json` with real deployed addresses:

```json
{
  "assets": [{"symbol":"AAPL","exchange":"NASDAQ","name":"Apple Inc.","providerSymbol":"AAPL"}],
  "chains": [{"chainId":84532,"name":"Base Sepolia","mode":"evm","rpcEnvKey":"BASE_SEPOLIA_RPC_URL","oracleAddress":"0xYOUR_DEPLOYED_ORACLE_ADDRESS"}],
  "deployments": [{"symbol":"AAPL","exchange":"NASDAQ","chainId":84532,"tokenAddress":"0xYOUR_DEPLOYED_TOKEN_ADDRESS"}]
}
```

Replace both placeholders with valid 40-hex-character addresses. Run `npm run seed -- seeds/my-config.json`. Seeder writes desired registry state, never broadcasts transactions itself. Start worker to reconcile. Duplicate entries do not remap existing tokens. Unregister an alias before reassigning it through an explicitly reviewed database/config migration; automatic reassignment is intentionally disallowed. Chain RPC/oracle identity is immutable in the MVP; use a new database or reviewed migration to change an existing chain's deployment.

## 3. Architecture and implementation choices

```text
Seeder / Dashboard / OpenAPI (bearer)
                 |
        Registry & REST API
                 |
     SQLite (WAL, persistent volume)
                 |
      Provider -> validated snapshot
                 |
     Per-chain serialized dispatcher
       /             |             \
   EVM oracle    EVM oracle    EVM oracle
```

- Native Node HTTP + ES modules + `node:sqlite` instead of Hono/TypeScript/Drizzle, and responsive vanilla JS/CSS instead of React/shadcn: chosen to make the demo runnable without downloading dependencies. No frontend build step. Viem handles real EVM interactions, solc compiles Solidity, and Swagger UI is optional. Contract role guards are self-contained rather than OpenZeppelin imports; not audited.
- Fetch once, distribute immutable per-asset observations to each active chain via separate RPC calls. One worker prevents overlap, and chains are processed in parallel. One transaction in flight per chain is tracked; registration and price updates are serialized. Same asset ID across chains, different local token aliases. Update policy: deviation threshold (basis points), heartbeat, market-status changes, manual force. Source price and confirmed chain cache are explicitly separate. Chains may receive different subsets, and synchronization is eventual rather than atomic.
- `price_snapshots` + `snapshot_prices` persist source observations; `chain_updates` records payload and transaction state; `chain_prices` caches confirmed readback. Additional tables for assets, chains, deployments, simulation prices, sources, settings and activity. SQLite retains history; no automatic pruning in MVP. Back up the SQLite DB using a proper SQLite backup procedure or stop the process before copying the database/WAL files.
- `observedAt` is provider time; `updatedAt` is chain time. Same-time conflicting prices and backward observations are not applied. Heartbeat never fabricates observation freshness. The contract accepts old closed-market data for display but `getPrice` rejects closed, stale, uninitialized, inactive or paused feeds. `getPriceData` returns raw data. Contract max age must be configured independently from backend max age. Timestamp and deviation are not independent price truth guarantees.
- No `isMock` contract field. Source and adapter type stay off-chain and are visible in dashboard. Do not hide the fact that a demonstration uses simulated pricing.

## 4. Solidity consumer integration

```solidity
bytes32 id = keccak256("EQUITY:NASDAQ:AAPL");
uint256 p = oracle.getPrice(id); // USD, 8 decimals, validated
uint256 p2 = oracle.getPriceByToken(tokenAddress);
IPriceOracle.PriceData memory raw = oracle.getPriceData(id);
```

`getAssetId(address)` resolves the alias on that chain. Multiple token addresses can share a feed. All aliases assume one token equals one underlying share; consumers must apply any other share ratio and token-decimal conversion. Stablecoin peg is not guaranteed by this oracle. `updatePrices(bytes32[],uint256[],uint64[],bool[])` only accepts updater role. Batch limit 100. `setPaused`, `setMaxPriceAge`, signer rotation and two-step admin transfer are on-chain admin actions; dashboard pause only stops scheduled feeding.

## 5. API examples

```bash
curl http://127.0.0.1:3000/api/v1/prices/symbol/NASDAQ/AAPL
curl http://127.0.0.1:3000/api/v1/prices
curl http://127.0.0.1:3000/api/v1/chains/84532/status
curl -X POST http://127.0.0.1:3000/api/v1/admin/assets \
  -H 'Content-Type: application/json' \
  -H 'Authorization: Bearer change-this-long-api-key' \
  -d '{"symbol":"AMZN","exchange":"NASDAQ","name":"Amazon","price":"200.00"}'
```

Public prices are latest source observations (not executable prices). Token lookup requires chain ID and address and returns source observation plus confirmed chain cache. For execution, read the actual oracle contract. API prices are decimal-scaled integers serialized as strings to avoid precision loss.

## 6. Authentication and deployment

Dashboard username/password, API bearer key, signing keys and session secret are server-only `.env` values. Login uses signed expiring HttpOnly SameSite=Strict cookies; admin writes require custom CSRF header for cookie auth. Basic in-memory IP rate limiting applies to login. Use a strong unique secret, HTTPS and `COOKIE_SECURE=true` if exposed; keep host bound to localhost by default. Restrict admin access via network controls. Cookie logout clears the browser cookie but does not revoke an already stolen signed token; rotate session secret to invalidate all sessions. No user table or per-user RBAC. Never commit `.env` or use demo credentials on public networks.

`docker compose up --build` packages dashboard and backend in one process, with a named volume and port bound to localhost. Docker image build requires access to registry/npm. No external DB required. Do not run multiple worker instances against the same DB.

## 7. Test status and known limitations

- `npm test` runs native Node tests covering Keccak/fixed point, idempotent seeding, dynamic aliases, three simulated chain deliveries, HTTP login/bearer/CSRF, price lookup, input validation and OpenAPI serving.
- Solidity unit test source is provided in `contracts/test`. **Solidity compilation, Foundry execution, actual EVM signing/broadcast, external API credentials, and browser visual end-to-end testing were not verified in the creation environment** (no npm registry access / no Forge or solc installed). Test those before your presentation. No deployed contract addresses are supplied.
- Twelve Data and Finnhub adapters are illustrative integrations; check current API plan/response schema, rate limits, delayed data, redistribution terms and market-hours semantics before use. Finnhub is intentionally fail-closed for execution (`market_open=false`) because quote response alone does not establish trading status. Twelve Data only marks market open when its response explicitly does so. A complete exchange holiday calendar, corporate actions, splits and multiple source consensus are not implemented. The source adapters do not automatically fall back to simulation. Quote failures retain last observation, which becomes stale.
- Price synchronization is eventual. Exact snapshot agreement can temporarily lag even with normal deviation/heartbeat policy. Confirmed prices are cached from receipts and can become stale; there is no continuous reconciliation of independent external writes or chain reorgs. One confirmation is used for demo. Add stronger finality, monitoring and independent cross-source validation for real use.
- An uncertain submission is recorded as `UNKNOWN` and blocks later pushes on that chain. Verify the transaction and signer nonce manually; operator recovery requires reviewing database state (no unsafe blind resubmission endpoint). A process crash during registry submission before hash persistence can still require manual nonce reconciliation. No replacement transaction automation. Failed transactions with known reverts can be retried via latest valid snapshot. The scheduler runs a cycle then delays, rather than hard real-time polling.
- `DEMO_MODE=true` permits local adapters; `ALLOW_SIMULATION_ONCHAIN=true` is separate and should only ever be used on isolated testnet. Runtime source management is one global active provider, not per-asset source routing. No separate queue broker or distributed lock.

## 8. Project layout

```text
backend/src/       HTTP API, auth, SQLite, provider, registry, chain worker
backend/public/    dashboard, OpenAPI/Swagger UI
backend/test/      offline backend tests
contracts/src/    PriceOracle and consumer interface
contracts/test/   Foundry tests
seeds/            registry configuration
.env.example      secrets and bootstrap settings
Dockerfile        single-process packaging
```

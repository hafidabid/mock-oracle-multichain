import {DatabaseSync} from 'node:sqlite';
import {mkdirSync} from 'node:fs';import {dirname} from 'node:path';
import {config,now} from './config.js';
export function openDb(path=config.dbPath){if(path!==':memory:')mkdirSync(dirname(path),{recursive:true});const db=new DatabaseSync(path);db.exec(`PRAGMA foreign_keys=ON; PRAGMA journal_mode=WAL; PRAGMA busy_timeout=5000;
CREATE TABLE IF NOT EXISTS assets(asset_id TEXT PRIMARY KEY, symbol TEXT NOT NULL, exchange TEXT NOT NULL, name TEXT NOT NULL, provider_symbol TEXT NOT NULL, currency TEXT NOT NULL DEFAULT 'USD', active INTEGER NOT NULL DEFAULT 1, UNIQUE(exchange,symbol));
CREATE TABLE IF NOT EXISTS chains(chain_id INTEGER PRIMARY KEY, name TEXT NOT NULL, mode TEXT NOT NULL CHECK(mode IN ('simulation','evm')), rpc_env_key TEXT, oracle_address TEXT NOT NULL, explorer_url TEXT, active INTEGER NOT NULL DEFAULT 1);
CREATE TABLE IF NOT EXISTS asset_deployments(chain_id INTEGER REFERENCES chains, token_address TEXT NOT NULL, asset_id TEXT NOT NULL REFERENCES assets, active INTEGER NOT NULL DEFAULT 1, status TEXT NOT NULL DEFAULT 'PENDING', tx_hash TEXT, error TEXT, PRIMARY KEY(chain_id,token_address));
CREATE TABLE IF NOT EXISTS price_snapshots(id INTEGER PRIMARY KEY AUTOINCREMENT, source TEXT NOT NULL, created_at INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS snapshot_prices(snapshot_id INTEGER REFERENCES price_snapshots, asset_id TEXT REFERENCES assets, price TEXT NOT NULL, observed_at INTEGER NOT NULL, market_open INTEGER NOT NULL, PRIMARY KEY(snapshot_id,asset_id));
CREATE INDEX IF NOT EXISTS price_history_idx ON snapshot_prices(asset_id,snapshot_id DESC);
CREATE TABLE IF NOT EXISTS chain_updates(id INTEGER PRIMARY KEY AUTOINCREMENT, snapshot_id INTEGER REFERENCES price_snapshots, chain_id INTEGER REFERENCES chains, status TEXT NOT NULL, payload TEXT NOT NULL, tx_hash TEXT, attempts INTEGER NOT NULL DEFAULT 0, error TEXT, created_at INTEGER NOT NULL, confirmed_at INTEGER, UNIQUE(snapshot_id,chain_id));
CREATE INDEX IF NOT EXISTS updates_chain_idx ON chain_updates(chain_id,id DESC);
CREATE TABLE IF NOT EXISTS chain_prices(chain_id INTEGER REFERENCES chains, asset_id TEXT REFERENCES assets, snapshot_id INTEGER REFERENCES price_snapshots, price TEXT NOT NULL, observed_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, market_open INTEGER NOT NULL, PRIMARY KEY(chain_id,asset_id));
CREATE TABLE IF NOT EXISTS price_sources(id TEXT PRIMARY KEY, name TEXT NOT NULL, last_success_at INTEGER, last_error TEXT);
CREATE TABLE IF NOT EXISTS simulation_prices(asset_id TEXT PRIMARY KEY REFERENCES assets, price TEXT NOT NULL, market_open INTEGER NOT NULL DEFAULT 1);
CREATE TABLE IF NOT EXISTS system_settings(key TEXT PRIMARY KEY,value TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS activity_logs(id INTEGER PRIMARY KEY AUTOINCREMENT, level TEXT NOT NULL, category TEXT NOT NULL, message TEXT NOT NULL, created_at INTEGER NOT NULL);
`);const defaults={active_provider:'simulation',feeder_enabled:process.env.FEEDER_ENABLED!=='false',polling_interval_ms:Number(process.env.POLLING_INTERVAL_MS||30000),heartbeat_ms:Number(process.env.HEARTBEAT_MS||60000),deviation_threshold_bps:Number(process.env.DEVIATION_THRESHOLD_BPS||50),max_price_age_seconds:Number(process.env.MAX_PRICE_AGE_SECONDS||180),simulation_movement:false};for(const [k,v] of Object.entries(defaults))db.prepare('INSERT OR IGNORE INTO system_settings VALUES(?,?)').run(k,JSON.stringify(v));for(const [id,name] of [['simulation','Simulation'],['twelve_data','Twelve Data'],['finnhub','Finnhub']])db.prepare('INSERT OR IGNORE INTO price_sources(id,name) VALUES(?,?)').run(id,name);return db;}
export const all=(db,sql,...args)=>db.prepare(sql).all(...args);
export const one=(db,sql,...args)=>db.prepare(sql).get(...args);
export const run=(db,sql,...args)=>db.prepare(sql).run(...args);
export function transaction(db,fn){db.exec('BEGIN IMMEDIATE');try{const r=fn();db.exec('COMMIT');return r;}catch(e){db.exec('ROLLBACK');throw e;}}
export function settings(db){return Object.fromEntries(all(db,'SELECT * FROM system_settings').map(r=>[r.key,JSON.parse(r.value)]));}
export function setSetting(db,key,value){run(db,'INSERT INTO system_settings VALUES(?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value',key,JSON.stringify(value));}
export function log(db,level,category,message){run(db,'INSERT INTO activity_logs(level,category,message,created_at) VALUES(?,?,?,?)',level,category,String(message).slice(0,500),now());}

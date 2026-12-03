import {createHmac,timingSafeEqual,randomBytes} from 'node:crypto';import {config,now} from './config.js';
export function equal(a,b){const x=Buffer.from(String(a)),y=Buffer.from(String(b));return x.length===y.length&&timingSafeEqual(x,y);}
const sign=s=>createHmac('sha256',config.sessionSecret).update(s).digest('base64url');
export function session(){const payload=Buffer.from(JSON.stringify({sub:config.username,exp:now()+config.sessionTtl,nonce:randomBytes(16).toString('hex')})).toString('base64url');return payload+'.'+sign(payload);}
export function verify(token){try{const [p,s,...rest]=String(token||'').split('.');if(rest.length||!p||!s||!equal(s,sign(p)))return false;const x=JSON.parse(Buffer.from(p,'base64url').toString());return x.sub===config.username&&x.exp>now();}catch{return false;}}
export function cookie(req){return req.headers.cookie?.split(';').map(s=>s.trim()).find(s=>s.startsWith('oracle_session='))?.slice(15);}
export function authorized(req){if(equal(req.headers.authorization||'',`Bearer ${config.apiKey}`)&&config.apiKey)return true;if(!verify(cookie(req)))return false;return ['GET','HEAD'].includes(req.method)||req.headers['x-oracle-csrf']==='1';}
export function setCookie(value,maxAge=config.sessionTtl){return `oracle_session=${value}; Path=/; HttpOnly; SameSite=Strict; Max-Age=${maxAge}${config.cookieSecure?'; Secure':''}`;}

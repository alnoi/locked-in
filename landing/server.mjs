import { createServer } from 'node:http';
import { readFile, stat } from 'node:fs/promises';
import { createReadStream } from 'node:fs';
import { pipeline } from 'node:stream/promises';
import { fileURLToPath } from 'node:url';
import { join, resolve, extname, sep } from 'node:path';
import { isIP } from 'node:net';
import { dictionary } from './copy.mjs';

const production = process.argv.includes('--production');
const root = fileURLToPath(new URL(production ? './dist/' : './', import.meta.url));
const port = Number(process.env.PORT || 4321);
const host = process.env.HOST || '127.0.0.1';
const localMacPath = join(root, 'downloads', 'TrackIt-macOS.dmg');
const localMacAvailable = await stat(localMacPath).then(file => file.isFile()).catch(() => false);
const macRelease = await readFile(join(root, 'downloads', 'release.json'), 'utf8').then(JSON.parse).then(value => localMacAvailable && /^\d+\.\d+\.\d+$/.test(value.version) ? { version: value.version, build: value.build } : null).catch(() => null);
const validLanguage = language => ['ru', 'en'].includes(language);
const downloads = Object.fromEntries(['mac', 'ios'].map(platform => { const raw = process.env['TRACKIT_' + platform.toUpperCase() + '_URL']; try { const url = new URL(raw); return [platform, url.protocol === 'https:' ? url.href : null]; } catch { return [platform, platform === 'mac' && localMacAvailable ? '/downloads/TrackIt-macOS.dmg' : null]; } }));
const escape = text => String(text).replace(/[&<>"']/g, char => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[char]));
const mime = { '.html':'text/html; charset=utf-8', '.css':'text/css; charset=utf-8', '.js':'text/javascript; charset=utf-8', '.mjs':'text/javascript; charset=utf-8', '.svg':'image/svg+xml', '.png':'image/png', '.ttf':'font/ttf', '.txt':'text/plain; charset=utf-8', '.json':'application/json; charset=utf-8' };
const cache = new Map();
const inflight = new Map();
function privateIP(ip) { return !isIP(ip) || /^(127\.|10\.|192\.168\.|169\.254\.|172\.(1[6-9]|2\d|3[01])\.|0\.)/.test(ip) || ip === '::1' || /^(fc|fd|fe80)/i.test(ip); }
async function geoLanguage(ip) {
  const key = privateIP(ip) ? 'local-preview' : ip;
  const previous = cache.get(key);
  if (previous && previous.expires > Date.now()) return previous.language;
  if (inflight.has(key)) return inflight.get(key);
  const lookup = (async () => {
    let language = null;
    try {
      const response = await fetch('https://ipwho.is/' + (key === 'local-preview' ? '' : encodeURIComponent(ip)) + '?fields=success,country_code', { signal: AbortSignal.timeout(1600) });
      if (response.ok) {
        const data = await response.json();
        if (data.success && /^[A-Z]{2}$/.test(data.country_code)) language = ['RU', 'BY'].includes(data.country_code) ? 'ru' : 'en';
      }
    } catch {}
    if (cache.size >= 512) cache.delete(cache.keys().next().value);
    cache.set(key, {language, expires:Date.now() + (language ? 6*60*60*1000 : 60*1000)});
    return language;
  })();
  inflight.set(key, lookup);
  try { return await lookup; } finally { inflight.delete(key); }
}
async function requestLanguage(req, url) {
  const query = url.searchParams.get('lang');
  if (validLanguage(query)) return query;
  const cookie = /(?:^|;\s*)trackit-language=(ru|en)(?:;|$)/.exec(req.headers.cookie || '')?.[1];
  if (cookie) return cookie;
  let ip = (req.socket.remoteAddress || '').replace(/^::ffff:/,'');
  if (process.env.TRUST_PROXY === 'loopback' && ['127.0.0.1','::1'].includes(ip)) {
    const forwarded = req.headers['x-real-ip'];
    if (typeof forwarded === 'string' && isIP(forwarded)) ip = forwarded;
  }
  const country = await geoLanguage(ip);
  if (country) return country;
  const accepted = String(req.headers['accept-language'] || '').split(',').map(item=>{const [tag,quality] = item.trim().split(';q=');return {tag:tag.split('-')[0], quality:quality === undefined ? 1 : Number(quality)};}).filter(item=>validLanguage(item.tag) && item.quality > 0).sort((a,b)=>b.quality-a.quality);
  return accepted[0]?.tag || 'en';
}
const server = createServer(async (req, res) => {
  res.setHeader('X-Content-Type-Options','nosniff');
  res.setHeader('Referrer-Policy','strict-origin-when-cross-origin');
  res.setHeader('Content-Security-Policy', "default-src 'self'; script-src 'self'; style-src 'self'; font-src 'self'; img-src 'self' data:; connect-src 'self'; object-src 'none'; base-uri 'none'; frame-ancestors 'none'; form-action 'self'");
  if (!['GET','HEAD'].includes(req.method)) {res.writeHead(405,{'Allow':'GET, HEAD'}); res.end(); return;}
  try {
    const url = new URL(req.url, 'http://localhost');
    const pathname = decodeURIComponent(url.pathname);
    if (pathname === '/healthz') { res.writeHead(204); res.end(); return; }
    const downloadFiles = { '/downloads/TrackIt-macOS.dmg': ['TrackIt-macOS.dmg', 'application/x-apple-diskimage'], '/downloads/release.json': ['release.json', 'application/json; charset=utf-8'], '/downloads/TrackIt-macOS.dmg.sha256': ['TrackIt-macOS.dmg.sha256', 'text/plain; charset=utf-8'] };
    if (Object.hasOwn(downloadFiles, pathname)) {
      const [name, contentType] = downloadFiles[pathname];
      const path = join(root, 'downloads', name);
      const image = await stat(path);
      if (!image.isFile()) { res.writeHead(404); res.end('Not found'); return; }
      res.writeHead(200, {
        'Content-Type': contentType,
        ...(name.endsWith('.dmg') ? { 'Content-Disposition': 'attachment; filename="TrackIt-macOS.dmg"' } : {}),
        'Content-Length': image.size,
        'Cache-Control': 'no-cache'
      });
      if (req.method === 'HEAD') res.end();
      else await pipeline(createReadStream(path), res);
      return;
    }
    // Only public source assets are served; runtime files and configuration stay private.
    if (pathname !== '/' && pathname !== '/index.html' && !['/styles.css','/app.js','/copy.mjs','/site-release.json'].includes(pathname) && !pathname.startsWith('/assets/')) { res.writeHead(404); res.end('Not found'); return; }
    const file = resolve(root, '.' + (pathname === '/' ? '/index.html' : pathname));
    if (!file.startsWith(root.endsWith(sep) ? root : root + sep)) {res.writeHead(404);res.end('Not found');return;}
    if (!(await stat(file)).isFile()) {res.writeHead(404);res.end('Not found');return;}
    let content = await readFile(file);
    if (extname(file) === '.html') {
      const language = await requestLanguage(req, url);
      const t = dictionary(language);
      content = content.toString()
        .replace('<html lang="en">', '<html lang="'+language+'">')
        .replace(/<title>.*?<\/title>/, '<title>'+escape(t.title)+'</title>')
        .replace(/(<meta name="description" content=")[^"]*/, '$1'+escape(t.description))
        .replace(/(<meta property="og:title" content=")[^"]*/, '$1'+escape(t.title))
        .replace(/(<meta property="og:description" content=")[^"]*/, '$1'+escape(t.description))
        .replace(/(<script id="site-config" type="application\/json">)[\s\S]*?(<\/script>)/, (_,open,close)=>open+JSON.stringify({language,downloads,macRelease}).replace(/</g,'\\u003c')+close)
        .replace(/<([a-z][a-z0-9]*)\b([^>]*\bdata-i18n="([^"]+)"[^>]*)>[\s\S]*?<\/\1>/gi, (match,tag,attrs,key)=>t[key] ? '<'+tag+attrs+'>'+escape(t[key])+'</'+tag+'>' : match);
      res.setHeader('Content-Language',language);
      res.setHeader('Cache-Control','private, no-store');
      res.setHeader('Vary','Accept-Language, Cookie');
    } else res.setHeader('Cache-Control',pathname === '/site-release.json' ? 'no-cache' : production?'public, max-age=3600':'no-store');
    res.setHeader('Content-Type',mime[extname(file)] || 'application/octet-stream');
    res.writeHead(200);
    res.end(req.method === 'HEAD' ? undefined : content);
  } catch (error) {
    if (res.headersSent) { res.destroy(); return; }
    const missing = ['ENOENT','ENOTDIR','ERR_INVALID_URL'].includes(error.code) || error instanceof URIError;
    res.writeHead(missing ? 404 : 500,{'Content-Type':'text/plain; charset=utf-8'});
    res.end(missing ? 'Not found' : 'Something went wrong. Please try again.');
  }
});
server.requestTimeout = 10000;
server.headersTimeout = 10000;
server.listen(port,host,()=>console.log(`TrackIt landing: http://${host}:${port}`));

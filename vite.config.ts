import tailwindcss from '@tailwindcss/vite';
import react from '@vitejs/plugin-react';
import path from 'path';
import {defineConfig} from 'vite';

let bonbastCache: { data: any; timestamp: number } | null = null;
const BONBAST_CACHE_TTL_MS = 45000;

const bonbastPlugin = () => ({
  name: 'bonbast-api-middleware',
  configureServer(server: any) {
    server.middlewares.use('/api/bonbast', async (_req: any, res: any) => {
      res.setHeader('Content-Type', 'application/json');
      res.setHeader('Access-Control-Allow-Origin', '*');

      const now = Date.now();
      if (bonbastCache && (now - bonbastCache.timestamp) < BONBAST_CACHE_TTL_MS) {
        res.end(JSON.stringify({ status: 'ok', source: 'bonbast.com (cached)', ...bonbastCache.data }));
        return;
      }

      try {
        const https = await import('https');
        const req1 = https.get('https://bonbast.com/', {
          headers: {
            'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
            'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
          },
        }, (res1) => {
          let html = '';
          const cookies = res1.headers['set-cookie'] || [];
          res1.on('data', chunk => html += chunk);
          res1.on('end', () => {
            const match = html.match(/param:\s*['\"]([^'\"]+)['\"]/);
            if (!match) {
              if (bonbastCache) {
                res.end(JSON.stringify({ status: 'ok', source: 'bonbast.com (stale)', ...bonbastCache.data }));
              } else {
                res.statusCode = 502;
                res.end(JSON.stringify({ error: 'Could not extract Bonbast session param' }));
              }
              return;
            }
            const postData = 'param=' + encodeURIComponent(match[1]);
            const req2 = https.request('https://bonbast.com/json', {
              method: 'POST',
              headers: {
                'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
                'Referer': 'https://bonbast.com/',
                'Origin': 'https://bonbast.com',
                'X-Requested-With': 'XMLHttpRequest',
                'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
                'Content-Length': Buffer.byteLength(postData),
                'Cookie': cookies.map(c => c.split(';')[0]).join('; '),
              },
            }, (res2) => {
              let data = '';
              res2.on('data', chunk => data += chunk);
              res2.on('end', () => {
                try {
                  const json = JSON.parse(data);
                  if (json && (json.usd1 || json.gol18 || json.mithqal)) {
                    bonbastCache = { data: json, timestamp: Date.now() };
                    res.end(JSON.stringify({ status: 'ok', source: 'bonbast.com (live)', ...json }));
                  } else if (bonbastCache) {
                    res.end(JSON.stringify({ status: 'ok', source: 'bonbast.com (fallback)', ...bonbastCache.data }));
                  } else {
                    res.statusCode = 502;
                    res.end(JSON.stringify({ error: 'Invalid Bonbast payload' }));
                  }
                } catch (e: any) {
                  if (bonbastCache) {
                    res.end(JSON.stringify({ status: 'ok', source: 'bonbast.com (fallback)', ...bonbastCache.data }));
                  } else {
                    res.statusCode = 502;
                    res.end(JSON.stringify({ error: 'Failed to parse Bonbast json', details: e?.message }));
                  }
                }
              });
            });
            req2.on('error', (err) => {
              if (bonbastCache) {
                res.end(JSON.stringify({ status: 'ok', source: 'bonbast.com (fallback)', ...bonbastCache.data }));
              } else {
                res.statusCode = 502;
                res.end(JSON.stringify({ error: 'Bonbast POST request error', details: err?.message }));
              }
            });
            req2.write(postData);
            req2.end();
          });
        });
        req1.on('error', (err) => {
          if (bonbastCache) {
            res.end(JSON.stringify({ status: 'ok', source: 'bonbast.com (fallback)', ...bonbastCache.data }));
          } else {
            res.statusCode = 502;
            res.end(JSON.stringify({ error: 'Bonbast GET request error', details: err?.message }));
          }
        });
      } catch (err: any) {
        if (bonbastCache) {
          res.end(JSON.stringify({ status: 'ok', source: 'bonbast.com (fallback)', ...bonbastCache.data }));
        } else {
          res.statusCode = 500;
          res.end(JSON.stringify({ error: 'Internal bonbast middleware error', details: err?.message }));
        }
      }
    });
  },
});

interface ProxyRoute {
  prefix: string;
  target: string;
}

const EXCHANGE_PROXY_ROUTES: ProxyRoute[] = [
  // Longest prefixes first so /api/tabdeal-plots matches before /api/tabdeal
  { prefix: '/api/tabdeal-plots', target: 'https://api1.tabdeal.org/r/plots' },
  { prefix: '/api/tabdeal', target: 'https://api1.tabdeal.org/r/api/v1' },
  { prefix: '/api/kifpool', target: 'https://api.kifpool.app/api' },
  // Canonical 16 International Spot Exchanges
  { prefix: '/api/binance', target: 'https://api.binance.com/api/v3' },
  { prefix: '/api/kucoin', target: 'https://api.kucoin.com/api/v1' },
  { prefix: '/api/mexc', target: 'https://api.mexc.com/api/v3' },
  { prefix: '/api/gateio', target: 'https://api.gateio.ws/api/v4' },
  { prefix: '/api/bybit', target: 'https://api.bybit.com/v5' },
  { prefix: '/api/okx', target: 'https://www.okx.com/api/v5' },
  { prefix: '/api/bitget', target: 'https://api.bitget.com/api/v2' },
  { prefix: '/api/lbank', target: 'https://api.lbank.info/v2' },
  { prefix: '/api/kraken', target: 'https://api.kraken.com' },
  { prefix: '/api/htx', target: 'https://api.huobi.pro' },
  { prefix: '/api/bingx', target: 'https://open-api.bingx.com/openApi' },
  { prefix: '/api/coinbase', target: 'https://api.exchange.coinbase.com' },
  { prefix: '/api/poloniex', target: 'https://api.poloniex.com' },
  { prefix: '/api/toobit', target: 'https://api.toobit.com/quote/v1' },
  { prefix: '/api/xt', target: 'https://sapi.xt.com/v4' },
  { prefix: '/api/bitfinex', target: 'https://api-pub.bitfinex.com/v2' },
];

const PROXY_CACHE_TTL_MS = 20_000;
const PROXY_CACHE_MAX_ENTRIES = 64;
const PROXY_TIMEOUT_MS = 8_000;
const proxyResponseCache = new Map<string, { body: Buffer; contentType: string; timestamp: number }>();

const setProxyCache = (key: string, body: Buffer, contentType: string) => {
  if (proxyResponseCache.size >= PROXY_CACHE_MAX_ENTRIES) {
    const oldestKey = proxyResponseCache.keys().next().value;
    if (oldestKey) proxyResponseCache.delete(oldestKey);
  }
  proxyResponseCache.set(key, { body, contentType, timestamp: Date.now() });
};

const fetchUpstream = async (urlStr: string, method: string): Promise<{ statusCode: number; contentType: string; body: Buffer }> => {
  const https = await import('https');
  return new Promise((resolve, reject) => {
    const targetUrl = new URL(urlStr);
    const req = https.request(
      {
        hostname: targetUrl.hostname,
        port: targetUrl.port || 443,
        path: targetUrl.pathname + targetUrl.search,
        method,
        agent: false, // Fresh socket avoids stale keep-alive ECONNRESET drops
        timeout: PROXY_TIMEOUT_MS,
        headers: {
          'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0.0.0 Safari/537.36',
          'Accept': 'application/json, text/plain, */*',
          'Connection': 'close',
        },
      },
      (upstreamRes) => {
        const chunks: Buffer[] = [];
        upstreamRes.on('data', (chunk: Buffer) => chunks.push(chunk));
        upstreamRes.on('end', () => {
          resolve({
            statusCode: upstreamRes.statusCode || 502,
            contentType: String(upstreamRes.headers['content-type'] || 'application/json'),
            body: Buffer.concat(chunks),
          });
        });
        upstreamRes.on('error', reject);
      },
    );
    req.on('timeout', () => {
      req.destroy(new Error('Upstream timeout'));
    });
    req.on('error', reject);
    req.end();
  });
};

const isTransientNetworkError = (err: any): boolean => {
  const code = String(err?.code || '');
  const msg = String(err?.message || '');
  return (
    code === 'ECONNRESET' ||
    code === 'ETIMEDOUT' ||
    code === 'ECONNREFUSED' ||
    code === 'EPIPE' ||
    msg.includes('ECONNRESET') ||
    msg.includes('socket hang up') ||
    msg.includes('timeout')
  );
};

const exchangeProxyPlugin = () => ({
  name: 'resilient-exchange-proxy-middleware',
  configureServer(server: any) {
    server.middlewares.use(async (req: any, res: any, next: any) => {
      const rawUrl: string = req.url || '';
      const qIndex = rawUrl.indexOf('?');
      const pathname = qIndex >= 0 ? rawUrl.slice(0, qIndex) : rawUrl;
      const search = qIndex >= 0 ? rawUrl.slice(qIndex) : '';

      const route = EXCHANGE_PROXY_ROUTES.find(
        (r) => pathname === r.prefix || pathname.startsWith(`${r.prefix}/`),
      );
      if (!route) return next();

      const method = (req.method || 'GET').toUpperCase();
      if (method !== 'GET' && method !== 'HEAD') {
        res.statusCode = 405;
        res.setHeader('Content-Type', 'application/json');
        res.end(JSON.stringify({ error: 'Method not allowed' }));
        return;
      }

      const suffix = pathname.slice(route.prefix.length);
      if (suffix.includes('..') || suffix.includes('\\')) {
        res.statusCode = 400;
        res.setHeader('Content-Type', 'application/json');
        res.end(JSON.stringify({ error: 'Invalid proxy path' }));
        return;
      }

      const base = new URL(route.target);
      const safePath = `${base.pathname.replace(/\/+$/, '')}${suffix.startsWith('/') || !suffix ? suffix : `/${suffix}`}`;
      const upstreamUrl = `${base.origin}${safePath}${search}`;
      const cacheKey = upstreamUrl;

      const cached = proxyResponseCache.get(cacheKey);
      if (cached && Date.now() - cached.timestamp < PROXY_CACHE_TTL_MS) {
        if (!res.headersSent && !res.writableEnded) {
          res.statusCode = 200;
          res.setHeader('Content-Type', cached.contentType);
          res.setHeader('Access-Control-Allow-Origin', '*');
          res.setHeader('X-Proxy-Cache', 'HIT');
          res.end(cached.body);
        }
        return;
      }

      let lastErr: any = null;
      for (let attempt = 0; attempt < 2; attempt++) {
        try {
          const result = await fetchUpstream(upstreamUrl, method);
          if (result.statusCode >= 200 && result.statusCode < 300 && method === 'GET' && result.body.length <= 2_500_000) {
            setProxyCache(cacheKey, result.body, result.contentType);
          }
          if (!res.headersSent && !res.writableEnded) {
            res.statusCode = result.statusCode;
            res.setHeader('Content-Type', result.contentType);
            res.setHeader('Access-Control-Allow-Origin', '*');
            res.end(method === 'HEAD' ? undefined : result.body);
          }
          return;
        } catch (err: any) {
          lastErr = err;
          if (attempt === 0 && isTransientNetworkError(err)) {
            continue;
          }
          break;
        }
      }

      if (cached && !res.headersSent && !res.writableEnded) {
        res.statusCode = 200;
        res.setHeader('Content-Type', cached.contentType);
        res.setHeader('Access-Control-Allow-Origin', '*');
        res.setHeader('X-Proxy-Cache', 'STALE');
        res.end(cached.body);
        return;
      }

      if (!res.headersSent && !res.writableEnded) {
        res.statusCode = 502;
        res.setHeader('Content-Type', 'application/json');
        res.setHeader('Access-Control-Allow-Origin', '*');
        res.end(
          JSON.stringify({
            error: 'Proxy upstream unavailable',
            details: lastErr?.message || 'Connection reset',
          }),
        );
      }
    });
  },
});

export default defineConfig(() => {
  return {
    plugins: [react(), tailwindcss(), bonbastPlugin(), exchangeProxyPlugin()],
    resolve: {
      alias: {
        '@': path.resolve(import.meta.dirname, '.'),
      },
    },
    server: {
      host: '0.0.0.0',
      port: 3000,
      allowedHosts: true as const,
      // HMR is disabled in AI Studio via DISABLE_HMR env var.
      // Do not modify—file watching is disabled to prevent flickering during agent edits.
      hmr: process.env.DISABLE_HMR !== 'true',
      // Disable file watching when DISABLE_HMR is true to save CPU during agent edits.
      watch: process.env.DISABLE_HMR === 'true' ? null : {},
    },
  };
});

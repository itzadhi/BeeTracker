import {
  edgeError,
  edgeJson,
  edgeMethodNotAllowed,
  edgeOptions,
} from '../../lib/http';
import {
  checkReleaseRateLimit,
  fetchLatestRelease,
} from '../../lib/releases';

export const config = {
  runtime: 'edge',
};

function getClientKey(req: Request): string {
  const fwd = req.headers.get('x-forwarded-for');
  if (fwd) return fwd.split(',')[0].trim();
  return req.headers.get('x-real-ip') ?? 'unknown';
}

export default async function handler(req: Request): Promise<Response> {
  if (req.method === 'OPTIONS') return edgeOptions('GET, OPTIONS');
  if (req.method !== 'GET') return edgeMethodNotAllowed('GET, OPTIONS');

  const limit = checkReleaseRateLimit(getClientKey(req));
  if (limit.limited) {
    return edgeError(
      'RATE_LIMITED',
      'Too many update checks. Please try again later.',
      429,
      { 'Retry-After': String(limit.retryAfterSec) },
    );
  }

  const url = new URL(req.url);
  const result = await fetchLatestRelease({ origin: url.origin });
  if (!result.ok) {
    return edgeError(result.code, result.message, result.status);
  }

  return edgeJson(result.state.payload, 200, {
    'Cache-Control': 'public, s-maxage=300, stale-while-revalidate=600',
    'X-Release-Cache': result.stale
      ? 'STALE'
      : result.cached
        ? 'HIT'
        : 'MISS',
  });
}

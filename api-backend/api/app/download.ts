import {
  BASE_SECURITY_HEADERS,
  edgeError,
  edgeMethodNotAllowed,
  edgeOptions,
} from '../../lib/http';
import {
  checkReleaseRateLimit,
  streamReleaseAsset,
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

  const limit = checkReleaseRateLimit(`dl:${getClientKey(req)}`);
  if (limit.limited) {
    return edgeError(
      'RATE_LIMITED',
      'Too many download requests. Please try again later.',
      429,
      { 'Retry-After': String(limit.retryAfterSec) },
    );
  }

  const url = new URL(req.url);
  const response = await streamReleaseAsset({
    origin: url.origin,
    rangeHeader: req.headers.get('range'),
    tag: url.searchParams.get('tag'),
  });

  const headers = new Headers(response.headers);
  for (const [k, v] of Object.entries(BASE_SECURITY_HEADERS)) {
    headers.set(k, v);
  }
  return new Response(response.body, {
    status: response.status,
    headers,
  });
}

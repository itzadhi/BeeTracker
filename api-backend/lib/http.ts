import type { VercelRequest, VercelResponse } from '@vercel/node';

export const BASE_SECURITY_HEADERS: Record<string, string> = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'GET, POST, DELETE, OPTIONS',
  'Access-Control-Allow-Headers': 'Authorization, Content-Type, X-Client-Info',
  'X-Content-Type-Options': 'nosniff',
  'X-Frame-Options': 'DENY',
  'Referrer-Policy': 'no-referrer',
};

export function edgeJson(
  payload: unknown,
  status = 200,
  extraHeaders: Record<string, string> = {},
): Response {
  return new Response(JSON.stringify(payload), {
    status,
    headers: {
      ...BASE_SECURITY_HEADERS,
      'Content-Type': 'application/json; charset=utf-8',
      ...extraHeaders,
    },
  });
}

export function edgeOptions(allowedMethods: string): Response {
  return new Response(null, {
    status: 204,
    headers: {
      ...BASE_SECURITY_HEADERS,
      'Access-Control-Allow-Methods': allowedMethods,
      'Access-Control-Max-Age': '86400',
    },
  });
}

export function edgeMethodNotAllowed(allowedMethods: string): Response {
  return edgeJson(
    { error: 'Method not allowed' },
    405,
    { Allow: allowedMethods },
  );
}

export function applyNodeCors(
  res: VercelResponse,
  allowedMethods = 'GET, POST, DELETE, OPTIONS',
): void {
  for (const [key, value] of Object.entries(BASE_SECURITY_HEADERS)) {
    res.setHeader(key, value);
  }
  res.setHeader('Access-Control-Allow-Methods', allowedMethods);
}

export function handleNodePreflight(
  req: VercelRequest,
  res: VercelResponse,
  allowedMethods: string,
): boolean {
  applyNodeCors(res, allowedMethods);
  if (req.method === 'OPTIONS') {
    res.setHeader('Access-Control-Max-Age', '86400');
    res.status(204).end();
    return true;
  }
  return false;
}

export function nodeJson(
  res: VercelResponse,
  status: number,
  payload: unknown,
): VercelResponse {
  applyNodeCors(res);
  res.setHeader('Cache-Control', 'no-store');
  return res.status(status).json(payload);
}

export function nodeMethodNotAllowed(
  res: VercelResponse,
  allowedMethods: string,
): VercelResponse {
  res.setHeader('Allow', allowedMethods);
  return nodeJson(res, 405, { error: 'Method not allowed' });
}

export async function fetchWithTimeout(
  url: string,
  init: RequestInit,
  timeoutMs: number,
): Promise<globalThis.Response> {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeoutMs);
  try {
    return await fetch(url, {
      ...init,
      signal: controller.signal,
    });
  } finally {
    clearTimeout(timer);
  }
}

export function isAbortOrTimeoutError(error: unknown): boolean {
  if (!(error instanceof Error)) return false;
  const msg = error.message.toLowerCase();
  return (
    error.name === 'AbortError' ||
    error.name === 'TimeoutError' ||
    msg.includes('aborted') ||
    msg.includes('timeout')
  );
}

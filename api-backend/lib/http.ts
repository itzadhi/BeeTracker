import type { VercelRequest, VercelResponse } from '@vercel/node';
import { z } from 'zod';

export const API_VERSION = '1.1.0';

export const BASE_SECURITY_HEADERS: Record<string, string> = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'GET, POST, DELETE, OPTIONS',
  'Access-Control-Allow-Headers': 'Authorization, Content-Type, X-Client-Info',
  'X-Content-Type-Options': 'nosniff',
  'X-Frame-Options': 'DENY',
  'Referrer-Policy': 'no-referrer',
  'Strict-Transport-Security': 'max-age=63072000; includeSubDomains',
};

const envSchema = z.object({
  SUPABASE_URL: z.string().url(),
  SUPABASE_ANON_KEY: z.string().min(16),
  SUPABASE_SERVICE_ROLE_KEY: z.string().min(16).optional(),
  SUPABASE_STORAGE_BUCKET: z.string().min(1).default('beetracker-backups'),
  CRON_SECRET: z.string().optional(),
  VERCEL_REGION: z.string().default('bom1'),
});

export type ApiEnv = z.infer<typeof envSchema>;

export function readApiEnv(): ApiEnv | null {
  const parsed = envSchema.safeParse({
    SUPABASE_URL: process.env.SUPABASE_URL?.trim(),
    SUPABASE_ANON_KEY: process.env.SUPABASE_ANON_KEY?.trim(),
    SUPABASE_SERVICE_ROLE_KEY: process.env.SUPABASE_SERVICE_ROLE_KEY?.trim() || undefined,
    SUPABASE_STORAGE_BUCKET: process.env.SUPABASE_STORAGE_BUCKET?.trim() || 'beetracker-backups',
    CRON_SECRET: process.env.CRON_SECRET?.trim() || undefined,
    VERCEL_REGION: process.env.VERCEL_REGION?.trim() || 'bom1',
  });
  return parsed.success ? parsed.data : null;
}

export function newRequestId(): string {
  return globalThis.crypto?.randomUUID?.() ?? `${Date.now()}-${Math.random().toString(16).slice(2)}`;
}

export function legacyDeprecationHeaders(urlPath: string): Record<string, string> {
  if (!urlPath.startsWith('/api/')) return {};
  const v1Path = urlPath.replace(/^\/api\//, '/v1/');
  return {
    Deprecation: 'true',
    Sunset: 'Wed, 30 Jun 2027 00:00:00 GMT',
    Link: `<${v1Path}>; rel="successor-version"`,
  };
}

export function edgeJson(
  payload: unknown,
  status = 200,
  extraHeaders: Record<string, string> = {},
  requestId = newRequestId(),
): Response {
  return new Response(JSON.stringify(payload), {
    status,
    headers: {
      ...BASE_SECURITY_HEADERS,
      'X-Request-Id': requestId,
      'Content-Type': 'application/json; charset=utf-8',
      ...extraHeaders,
    },
  });
}

export function edgeError(
  code: string,
  message: string,
  status: number,
  extraHeaders: Record<string, string> = {},
  requestId = newRequestId(),
): Response {
  return edgeJson(
    { error: { code, message }, requestId },
    status,
    { 'Cache-Control': 'no-store', ...extraHeaders },
    requestId,
  );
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
  return edgeError(
    'METHOD_NOT_ALLOWED',
    'HTTP method not allowed for this endpoint.',
    405,
    { Allow: allowedMethods },
  );
}

export function applyNodeCors(
  res: VercelResponse,
  allowedMethods = 'GET, POST, DELETE, OPTIONS',
  requestId = newRequestId(),
  reqUrl = '',
): string {
  for (const [key, value] of Object.entries(BASE_SECURITY_HEADERS)) {
    res.setHeader(key, value);
  }
  for (const [key, value] of Object.entries(legacyDeprecationHeaders(reqUrl))) {
    res.setHeader(key, value);
  }
  res.setHeader('Access-Control-Allow-Methods', allowedMethods);
  res.setHeader('X-Request-Id', requestId);
  return requestId;
}

export function handleNodePreflight(
  req: VercelRequest,
  res: VercelResponse,
  allowedMethods: string,
): boolean {
  const reqId = newRequestId();
  applyNodeCors(res, allowedMethods, reqId, req.url ?? '');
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
  requestId = newRequestId(),
): VercelResponse {
  applyNodeCors(res, 'GET, POST, DELETE, OPTIONS', requestId);
  res.setHeader('Cache-Control', 'no-store');
  return res.status(status).json(payload);
}

export function nodeError(
  res: VercelResponse,
  status: number,
  code: string,
  message: string,
  requestId = newRequestId(),
): VercelResponse {
  return nodeJson(res, status, { error: { code, message }, requestId }, requestId);
}

export function nodeMethodNotAllowed(
  res: VercelResponse,
  allowedMethods: string,
): VercelResponse {
  res.setHeader('Allow', allowedMethods);
  return nodeError(res, 405, 'METHOD_NOT_ALLOWED', 'HTTP method not allowed.');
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

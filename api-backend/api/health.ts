import {
  API_VERSION,
  edgeError,
  edgeJson,
  edgeMethodNotAllowed,
  edgeOptions,
  legacyDeprecationHeaders,
  newRequestId,
} from '../lib/http';

export const config = {
  runtime: 'edge',
};

const STARTED_AT_MS = Date.now();

export default function handler(req: Request): Response {
  if (req.method === 'OPTIONS') {
    return edgeOptions('GET, OPTIONS');
  }
  if (req.method !== 'GET') {
    return edgeMethodNotAllowed('GET, OPTIONS');
  }

  const reqId = newRequestId();
  const depHeaders = legacyDeprecationHeaders(new URL(req.url).pathname);

  try {
    const now = new Date();
    const uptimeSeconds = Math.max(
      0,
      Math.floor((now.getTime() - STARTED_AT_MS) / 1000),
    );

    return edgeJson(
      {
        status: 'ok',
        uptime: uptimeSeconds,
        version: API_VERSION,
        time: now.toISOString(),
      },
      200,
      {
        ...depHeaders,
        'Cache-Control': 'no-store',
      },
      reqId,
    );
  } catch {
    return edgeError(
      'INTERNAL_ERROR',
      'Internal server error.',
      500,
      depHeaders,
      reqId,
    );
  }
}

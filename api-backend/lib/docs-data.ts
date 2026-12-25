export interface EndpointDoc {
  id: string;
  method: 'GET' | 'POST' | 'DELETE';
  path: string;
  group: 'System' | 'Releases' | 'Config' | 'Sync & Auth';
  componentSlug: 'api' | 'database' | 'auth' | 'cloud-sync' | 'storage' | 'releases';
  componentName: string;
  auth: 'Public' | 'Bearer JWT' | 'CRON_SECRET';
  rateLimit: string;
  summary: string;
  legacyAlias?: string;
  pagination?: string;
  exampleResponse: string;
  errors: string[];
}

export const ENDPOINT_DOCS: EndpointDoc[] = [
  {
    id: 'health',
    method: 'GET',
    path: '/health',
    group: 'System',
    componentSlug: 'api',
    componentName: 'API',
    auth: 'Public',
    rateLimit: '60 req/min/IP',
    summary: 'Fast JSON liveness probe for uptime monitors and health checks.',
    legacyAlias: '/v1/health, /api/health',
    exampleResponse: '{"status":"ok","uptime":42,"version":"1.1.0","time":"2026-12-25T06:00:00.000Z"}',
    errors: ['405 METHOD_NOT_ALLOWED'],
  },
  {
    id: 'status-json',
    method: 'GET',
    path: '/v1/status.json',
    group: 'System',
    componentSlug: 'api',
    componentName: 'API',
    auth: 'Public',
    rateLimit: '30 req/min/IP',
    summary: 'Live component health, 90-day uptime bars, sparkline, and recent incidents.',
    legacyAlias: '/status.json',
    exampleResponse: '{"overall":"operational","banner":"All systems operational","version":"1.1.0","region":"bom1"}',
    errors: ['429 RATE_LIMITED', '503 SERVICE_UNAVAILABLE'],
  },
  {
    id: 'meta',
    method: 'GET',
    path: '/v1/meta',
    group: 'System',
    componentSlug: 'api',
    componentName: 'API',
    auth: 'Public',
    rateLimit: '60 req/min/IP',
    summary: 'API metadata: version, region, runtime, release channel, and supported app version.',
    exampleResponse: '{"api_version":"1.1.0","region":"bom1","release_channel":"stable","currency":"INR"}',
    errors: ['405 METHOD_NOT_ALLOWED', '429 RATE_LIMITED'],
  },
  {
    id: 'app-version',
    method: 'GET',
    path: '/v1/app/version',
    group: 'Releases',
    componentSlug: 'releases',
    componentName: 'Releases',
    auth: 'Public',
    rateLimit: '60 req/min/IP',
    summary: 'Latest Android release metadata from GitHub Releases (cached 5 min with ETag).',
    exampleResponse: '{"latest_version":"1.2.0","version_code":120,"mandatory":false,"apk_size":19900000,"sha256":"..."}',
    errors: ['404 NO_RELEASE_FOUND', '429 RATE_LIMITED', '502 UPSTREAM_BAD_RESPONSE', '503 RELEASE_CONFIG_MISSING'],
  },
  {
    id: 'app-download',
    method: 'GET',
    path: '/v1/app/download',
    group: 'Releases',
    componentSlug: 'releases',
    componentName: 'Releases',
    auth: 'Public',
    rateLimit: '60 req/min/IP',
    summary: 'Streams the latest APK with Range support (private repo) or redirects to public asset.',
    exampleResponse: '200 OK (application/vnd.android.package-archive) | 206 Partial Content',
    errors: ['404 NO_APK_ASSET', '429 RATE_LIMITED', '502 ASSET_FETCH_FAILED', '503 RELEASE_CONFIG_MISSING'],
  },
  {
    id: 'changelog',
    method: 'GET',
    path: '/v1/changelog',
    group: 'Releases',
    componentSlug: 'releases',
    componentName: 'Releases',
    auth: 'Public',
    rateLimit: '60 req/min/IP',
    summary: 'Parsed GitHub release notes grouped into Added, Changed, Fixed, and Security.',
    exampleResponse: '{"channel":"stable","releases":[{"version":"1.2.0","added":[],"changed":[],"fixed":[],"security":[]}]}',
    errors: ['429 RATE_LIMITED', '502 UPSTREAM_BAD_RESPONSE', '503 RELEASE_CONFIG_MISSING'],
  },
  {
    id: 'config',
    method: 'GET',
    path: '/v1/config',
    group: 'Config',
    componentSlug: 'api',
    componentName: 'API',
    auth: 'Public',
    rateLimit: '60 req/min/IP',
    summary: 'Public client configuration (Supabase URL, anon key, storage bucket, currency INR).',
    legacyAlias: '/api/config',
    exampleResponse: '{"supabaseUrl":"https://...","supabaseAnonKey":"...","storageBucket":"beetracker-backups","currency":"INR"}',
    errors: ['405 METHOD_NOT_ALLOWED', '503 CONFIG_MISSING'],
  },
  {
    id: 'sync-status',
    method: 'GET',
    path: '/v1/sync/status',
    group: 'Sync & Auth',
    componentSlug: 'cloud-sync',
    componentName: 'Cloud Sync',
    auth: 'Bearer JWT',
    rateLimit: '60 req/min/IP',
    summary: 'Authenticated per-user ledger and transaction counts for sync verification.',
    legacyAlias: '/api/sync/status',
    pagination: 'limit (1-100, default 50), offset (>= 0, default 0)',
    exampleResponse: '{"ledgerCount":2,"transactionCount":145,"syncedAt":"2026-12-25T06:00:00.000Z"}',
    errors: ['400 VALIDATION_ERROR', '401 UNAUTHORIZED', '405 METHOD_NOT_ALLOWED'],
  },
  {
    id: 'delete-account',
    method: 'POST',
    path: '/v1/auth/delete-account',
    group: 'Sync & Auth',
    componentSlug: 'auth',
    componentName: 'Auth',
    auth: 'Bearer JWT',
    rateLimit: '10 req/min/IP',
    summary: 'Permanently deletes the authenticated user storage objects and auth record.',
    legacyAlias: '/api/auth/delete-account',
    exampleResponse: '{"deleted":true}',
    errors: ['401 UNAUTHORIZED', '405 METHOD_NOT_ALLOWED', '503 SERVICE_UNAVAILABLE'],
  },
  {
    id: 'auth-callback',
    method: 'GET',
    path: '/v1/auth/callback',
    group: 'Sync & Auth',
    componentSlug: 'auth',
    componentName: 'Auth',
    auth: 'Public',
    rateLimit: '60 req/min/IP',
    summary: 'Handles OAuth and email verification redirect back to beetracker:// mobile app.',
    legacyAlias: '/api/auth/callback',
    exampleResponse: '302 Found -> beetracker://auth-callback?code=...',
    errors: ['400 INVALID_CALLBACK'],
  },
];

export const DOC_GUIDES: Record<string, { title: string; lead: string; sections: Array<{ heading: string; body: string }> }> = {
  errors: {
    title: 'Error Format & Codes',
    lead: 'Every API error uses one predictable JSON envelope with a request ID for debugging.',
    sections: [
      {
        heading: 'Envelope',
        body: '{"error":{"code":"UNAUTHORIZED","message":"Missing or invalid bearer token."},"requestId":"uuid"}',
      },
      {
        heading: 'Common Status Codes',
        body: '400 Validation error · 401 Unauthorized · 404 Not found · 405 Method not allowed · 429 Rate limited (includes Retry-After) · 502 Upstream error · 503 Unavailable.',
      },
    ],
  },
  authentication: {
    title: 'Authentication',
    lead: 'User routes require a short-lived Supabase Bearer JWT verified server-side on every request.',
    sections: [
      {
        heading: 'Passing the Token',
        body: 'Include header: Authorization: Bearer <access_token>. Public routes (/health, /v1/status.json, /v1/meta, /v1/config, /v1/app/version, /v1/changelog) require no token.',
      },
      {
        heading: 'Per-User Isolation',
        body: 'All database queries enforce PostgreSQL Row-Level Security (RLS). Service-role credentials exist only on the server for /v1/auth/delete-account and are never exposed.',
      },
    ],
  },
  'rate-limits': {
    title: 'Rate Limits',
    lead: 'Public and authenticated endpoints apply per-IP sliding window limits to protect reliability.',
    sections: [
      {
        heading: 'Default Limits',
        body: 'Status JSON: 30 req/min/IP · Releases, Changelog, Meta, Health, Config, Sync Status: 60 req/min/IP · Delete Account: 10 req/min/IP.',
      },
      {
        heading: 'Handling 429',
        body: 'When rate limited, the API returns HTTP 429 with error.code = "RATE_LIMITED" and a Retry-After header in seconds. Use exponential backoff on retries.',
      },
    ],
  },
  versioning: {
    title: 'Versioning & Deprecation',
    lead: 'All new routes live under /v1. Legacy /api/* aliases stay active with deprecation headers.',
    sections: [
      {
        heading: 'Deprecation Headers',
        body: 'Legacy /api/* endpoints return Deprecation: true, Sunset: Wed, 30 Jun 2027 00:00:00 GMT, and Link: </v1/...>; rel="successor-version".',
      },
      {
        heading: 'App Compatibility',
        body: 'The Android app compares integer version_code against min_supported_version_code from /v1/app/version to decide between optional and blocking updates.',
      },
    ],
  },
};

export const COMPONENT_META: Array<{
  slug: string;
  name: string;
  description: string;
  endpoints: string[];
}> = [
  {
    slug: 'api',
    name: 'API',
    description: 'Edge and Node serverless runtime routing, validation, and rate limiting in region bom1.',
    endpoints: ['health', 'status-json', 'meta', 'config'],
  },
  {
    slug: 'database',
    name: 'Database',
    description: 'PostgreSQL primary database with Row-Level Security across 11 user-scoped tables.',
    endpoints: ['sync-status', 'delete-account'],
  },
  {
    slug: 'auth',
    name: 'Auth',
    description: 'Supabase authentication, JWT verification, OAuth callbacks, and account deletion.',
    endpoints: ['delete-account', 'auth-callback'],
  },
  {
    slug: 'cloud-sync',
    name: 'Cloud Sync',
    description: 'Paginated ledger, category, account, and transaction synchronization endpoints.',
    endpoints: ['sync-status'],
  },
  {
    slug: 'storage',
    name: 'Storage',
    description: 'Object storage bucket for user avatars and encrypted ledger backups.',
    endpoints: ['config', 'delete-account'],
  },
  {
    slug: 'releases',
    name: 'Releases',
    description: 'GitHub-backed release metadata, SHA-256 verification info, and private APK proxy.',
    endpoints: ['app-version', 'app-download', 'changelog'],
  },
];

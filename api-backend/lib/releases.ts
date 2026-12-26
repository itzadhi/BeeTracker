import { z } from 'zod';

async function fetchWithTimeout(
  url: string,
  init: RequestInit,
  timeoutMs: number,
): Promise<globalThis.Response> {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeoutMs);
  try {
    return await fetch(url, { ...init, signal: controller.signal });
  } finally {
    clearTimeout(timer);
  }
}

function isAbortOrTimeoutError(error: unknown): boolean {
  if (!(error instanceof Error)) return false;
  const msg = error.message.toLowerCase();
  return (
    error.name === 'AbortError' ||
    error.name === 'TimeoutError' ||
    msg.includes('aborted') ||
    msg.includes('timeout')
  );
}

const GITHUB_API_HOST = 'https://api.github.com';
const REPO_PATTERN = /^[A-Za-z0-9_.-]+\/[A-Za-z0-9_.-]+$/;
const RELEASE_CACHE_TTL_MS = 60 * 1000; // 1 minute
const RELEASE_TIMEOUT_MS = 5_000;
const RATE_LIMIT_WINDOW_MS = 60_000;
const RATE_LIMIT_MAX_REQ = 60;

export const releaseEnvSchema = z.object({
  GITHUB_TOKEN: z.string().min(10, 'GITHUB_TOKEN is missing or too short'),
  GITHUB_REPO: z
    .string()
    .regex(REPO_PATTERN, 'GITHUB_REPO must match owner/name'),
  GITHUB_RELEASE_CHANNEL: z.enum(['stable', 'prerelease']).default('stable'),
  GITHUB_REPO_PRIVATE: z
    .enum(['true', 'false'])
    .default('true')
    .transform((v) => v === 'true'),
});

export type ReleaseEnv = z.infer<typeof releaseEnvSchema>;

export interface AppVersionPayload {
  latest_version: string;
  version_code: number;
  min_supported_version_code: number;
  release_notes: string;
  published_at: string | null;
  mandatory: boolean;
  apk_size: number;
  sha256: string | null;
  download_url: string | null;
}

export interface CachedReleaseState {
  etag: string | null;
  expiresAt: number;
  payload: AppVersionPayload;
  assetId: number | null;
  assetName: string | null;
  assetPublicUrl: string | null;
  isPrivate: boolean;
}

const updateManifestSchema = z.object({
  version: z.string().min(1).optional(),
  version_code: z.number().int().positive().optional(),
  min_supported_version_code: z.number().int().nonnegative().optional(),
  release_notes: z.string().optional(),
  mandatory: z.boolean().optional(),
  sha256: z
    .string()
    .regex(/^[a-fA-F0-9]{64}$/)
    .optional(),
});

const githubAssetSchema = z.object({
  id: z.number().int().positive(),
  name: z.string().min(1),
  size: z.number().int().nonnegative(),
  browser_download_url: z.string().url(),
});

const githubReleaseSchema = z.object({
  tag_name: z.string().min(1),
  name: z.string().nullable().optional(),
  body: z.string().nullable().optional(),
  draft: z.boolean(),
  prerelease: z.boolean(),
  published_at: z.string().nullable().optional(),
  assets: z.array(githubAssetSchema).default([]),
});

let cache: CachedReleaseState | null = null;
const rateBuckets = new Map<string, { count: number; resetAt: number }>();

export function resetReleaseCacheForTests(): void {
  cache = null;
  rateBuckets.clear();
}

export function readReleaseEnv(
  source: Record<string, string | undefined> = process.env,
): { ok: true; env: ReleaseEnv } | { ok: false; error: string } {
  const parsed = releaseEnvSchema.safeParse({
    GITHUB_TOKEN: source.GITHUB_TOKEN?.trim(),
    GITHUB_REPO: source.GITHUB_REPO?.trim(),
    GITHUB_RELEASE_CHANNEL: source.GITHUB_RELEASE_CHANNEL?.trim() || 'stable',
    GITHUB_REPO_PRIVATE: source.GITHUB_REPO_PRIVATE?.trim() || 'true',
  });
  if (!parsed.success) {
    const first = parsed.error.issues[0];
    const field = first?.path?.length ? first.path.join('.') : 'release config';
    return {
      ok: false,
      error: `${field} is missing or invalid: ${first?.message ?? 'invalid configuration'}.`,
    };
  }
  return { ok: true, env: parsed.data };
}

export function checkReleaseRateLimit(
  clientKey: string,
  now = Date.now(),
): { limited: boolean; retryAfterSec: number } {
  const bucket = rateBuckets.get(clientKey);
  if (!bucket || now >= bucket.resetAt) {
    rateBuckets.set(clientKey, {
      count: 1,
      resetAt: now + RATE_LIMIT_WINDOW_MS,
    });
    return { limited: false, retryAfterSec: 0 };
  }
  bucket.count += 1;
  if (bucket.count > RATE_LIMIT_MAX_REQ) {
    return {
      limited: true,
      retryAfterSec: Math.max(1, Math.ceil((bucket.resetAt - now) / 1000)),
    };
  }
  return { limited: false, retryAfterSec: 0 };
}

function normalizeVersionString(tag: string): string {
  return tag.trim().replace(/^v/i, '');
}

function deriveVersionCode(version: string): number {
  const match = version.match(/^(\d+)\.(\d+)\.(\d+)(?:\+(\d+))?$/);
  if (!match) return 1;
  if (match[4]) {
    const build = Number.parseInt(match[4], 10);
    if (Number.isFinite(build) && build > 0) return build;
  }
  const major = Number.parseInt(match[1], 10);
  const minor = Number.parseInt(match[2], 10);
  const patch = Number.parseInt(match[3], 10);
  return major * 10000 + minor * 100 + patch;
}

function selectApkAsset(assets: z.infer<typeof githubAssetSchema>[]) {
  const apks = assets.filter((a) => a.name.toLowerCase().endsWith('.apk'));
  if (apks.length === 0) return null;
  const waveTracker = apks.find((a) =>
    a.name.toLowerCase().startsWith('wavetracker-'),
  );
  if (waveTracker) return waveTracker;
  const arm64 = apks.find((a) => a.name.toLowerCase().includes('arm64'));
  return arm64 ?? apks[0];
}

function githubHeaders(token: string, etag?: string | null): Record<string, string> {
  const headers: Record<string, string> = {
    Accept: 'application/vnd.github+json',
    Authorization: `Bearer ${token}`,
    'X-GitHub-Api-Version': '2022-11-28',
    'User-Agent': 'BeeTracker-API/1.1.0',
  };
  if (etag) headers['If-None-Match'] = etag;
  return headers;
}

export async function fetchLatestRelease(options: {
  origin: string;
  env?: ReleaseEnv;
  fetchImpl?: typeof fetch;
  now?: number;
}): Promise<
  | {
      ok: true;
      state: CachedReleaseState;
      cached: boolean;
      stale: boolean;
    }
  | {
      ok: false;
      status: number;
      code: string;
      message: string;
    }
> {
  const now = options.now ?? Date.now();
  const envResult = options.env
    ? { ok: true as const, env: options.env }
    : readReleaseEnv();
  if (!envResult.ok) {
    return {
      ok: false,
      status: 503,
      code: 'RELEASE_CONFIG_MISSING',
      message: envResult.error,
    };
  }
  const env = envResult.env;
  const doFetch = options.fetchImpl ?? fetchWithTimeout;

  if (cache && now < cache.expiresAt) {
    return { ok: true, state: cache, cached: true, stale: false };
  }

  const listUrl = `${GITHUB_API_HOST}/repos/${env.GITHUB_REPO}/releases?per_page=10`;
  let res: Response;
  try {
    res = await doFetch(
      listUrl,
      {
        method: 'GET',
        headers: githubHeaders(env.GITHUB_TOKEN, cache?.etag),
      },
      RELEASE_TIMEOUT_MS,
    );
  } catch (err) {
    if (cache) {
      return { ok: true, state: cache, cached: true, stale: true };
    }
    return {
      ok: false,
      status: isAbortOrTimeoutError(err) ? 504 : 502,
      code: 'UPSTREAM_UNAVAILABLE',
      message: 'Release service is temporarily unavailable.',
    };
  }

  if (res.status === 304 && cache) {
    cache = { ...cache, expiresAt: now + RELEASE_CACHE_TTL_MS };
    return { ok: true, state: cache, cached: true, stale: false };
  }

  if (res.status === 403 || res.status === 429 || res.status >= 500) {
    if (cache) {
      return { ok: true, state: cache, cached: true, stale: true };
    }
    return {
      ok: false,
      status: res.status === 429 ? 429 : 503,
      code: res.status === 429 ? 'UPSTREAM_RATE_LIMITED' : 'UPSTREAM_ERROR',
      message: 'Release service is temporarily unavailable.',
    };
  }

  if (!res.ok) {
    return {
      ok: false,
      status: 502,
      code: 'UPSTREAM_BAD_RESPONSE',
      message: 'Unable to fetch release metadata.',
    };
  }

  let rawReleases: unknown;
  try {
    rawReleases = await res.json();
  } catch {
    return {
      ok: false,
      status: 502,
      code: 'MALFORMED_RELEASE',
      message: 'Release metadata could not be parsed.',
    };
  }

  const parsedList = z.array(githubReleaseSchema).safeParse(rawReleases);
  if (!parsedList.success) {
    return {
      ok: false,
      status: 502,
      code: 'MALFORMED_RELEASE',
      message: 'Release metadata does not match the expected schema.',
    };
  }

  const eligible = parsedList.data.filter((r) => {
    if (r.draft) return false;
    if (env.GITHUB_RELEASE_CHANNEL === 'stable' && r.prerelease) return false;
    return true;
  });

  const latest = eligible[0];
  if (!latest) {
    return {
      ok: false,
      status: 404,
      code: 'NO_RELEASE_FOUND',
      message: 'No published release is available for this channel.',
    };
  }

  const apkAsset = selectApkAsset(latest.assets);
  const manifestAsset = latest.assets.find(
    (a) => a.name.toLowerCase() === 'update.json',
  );

  let manifest: z.infer<typeof updateManifestSchema> = {};
  if (manifestAsset) {
    try {
      const mRes = await doFetch(
        `${GITHUB_API_HOST}/repos/${env.GITHUB_REPO}/releases/assets/${manifestAsset.id}`,
        {
          method: 'GET',
          headers: {
            Accept: 'application/octet-stream',
            Authorization: `Bearer ${env.GITHUB_TOKEN}`,
            'X-GitHub-Api-Version': '2022-11-28',
            'User-Agent': 'BeeTracker-API/1.1.0',
          },
        },
        RELEASE_TIMEOUT_MS,
      );
      if (mRes.ok) {
        const mJson = await mRes.json();
        const mParsed = updateManifestSchema.safeParse(mJson);
        if (mParsed.success) {
          manifest = mParsed.data;
        }
      }
    } catch {
      // Optional metadata manifest failure falls back to release tag/body.
    }
  }

  const version = manifest.version ?? normalizeVersionString(latest.tag_name);
  const versionCode = manifest.version_code ?? deriveVersionCode(version);
  const minSupported = manifest.min_supported_version_code ?? 0;
  const mandatory = manifest.mandatory ?? false;
  const releaseNotes = (
    manifest.release_notes ??
    latest.body ??
    'Bug fixes and performance improvements.'
  ).trim();

  const isPrivate = env.GITHUB_REPO_PRIVATE;
  const downloadUrl = apkAsset
    ? isPrivate
      ? `${options.origin.replace(/\/$/, '')}/v1/app/download?tag=${encodeURIComponent(latest.tag_name)}`
      : apkAsset.browser_download_url
    : null;

  const payload: AppVersionPayload = {
    latest_version: version,
    version_code: versionCode,
    min_supported_version_code: minSupported,
    release_notes: releaseNotes,
    published_at: latest.published_at ?? null,
    mandatory,
    apk_size: apkAsset?.size ?? 0,
    sha256: manifest.sha256?.toLowerCase() ?? null,
    download_url: downloadUrl,
  };

  cache = {
    etag: res.headers.get('etag'),
    expiresAt: now + RELEASE_CACHE_TTL_MS,
    payload,
    assetId: apkAsset?.id ?? null,
    assetName: apkAsset?.name ?? null,
    assetPublicUrl: apkAsset?.browser_download_url ?? null,
    isPrivate,
  };

  return { ok: true, state: cache, cached: false, stale: false };
}

export async function streamReleaseAsset(options: {
  origin: string;
  rangeHeader: string | null;
  tag?: string | null;
  env?: ReleaseEnv;
  fetchImpl?: typeof fetch;
}): Promise<Response> {
  const envResult = options.env
    ? { ok: true as const, env: options.env }
    : readReleaseEnv();
  if (!envResult.ok) {
    return new Response(
      JSON.stringify({
        error: { code: 'RELEASE_CONFIG_MISSING', message: envResult.error },
      }),
      { status: 503, headers: { 'Content-Type': 'application/json' } },
    );
  }
  const env = envResult.env;
  const doFetch = options.fetchImpl ?? fetchWithTimeout;

  let assetId: number | null = null;
  let assetName: string | null = null;
  let assetPublicUrl: string | null = null;
  const isPrivate = env.GITHUB_REPO_PRIVATE;

  const requestedTag = options.tag?.trim() ?? '';
  if (requestedTag && /^[A-Za-z0-9._-]+$/.test(requestedTag)) {
    const tagRes = await doFetch(
      `${GITHUB_API_HOST}/repos/${env.GITHUB_REPO}/releases/tags/${encodeURIComponent(requestedTag)}`,
      { method: 'GET', headers: githubHeaders(env.GITHUB_TOKEN) },
      RELEASE_TIMEOUT_MS,
    );
    if (!tagRes.ok) {
      return new Response(
        JSON.stringify({
          error: {
            code: tagRes.status === 404 ? 'NO_RELEASE_FOUND' : 'UPSTREAM_ERROR',
            message: 'Requested release could not be found.',
          },
        }),
        { status: tagRes.status === 404 ? 404 : 502, headers: { 'Content-Type': 'application/json' } },
      );
    }
    const parsedTag = githubReleaseSchema.safeParse(await tagRes.json());
    if (!parsedTag.success) {
      return new Response(
        JSON.stringify({
          error: {
            code: 'MALFORMED_RELEASE',
            message: 'Release metadata does not match the expected schema.',
          },
        }),
        { status: 502, headers: { 'Content-Type': 'application/json' } },
      );
    }
    const apkAsset = selectApkAsset(parsedTag.data.assets);
    assetId = apkAsset?.id ?? null;
    assetName = apkAsset?.name ?? null;
    assetPublicUrl = apkAsset?.browser_download_url ?? null;
  } else {
    const release = await fetchLatestRelease({
      origin: options.origin,
      env,
      fetchImpl: options.fetchImpl,
    });
    if (!release.ok) {
      return new Response(
        JSON.stringify({
          error: { code: release.code, message: release.message },
        }),
        { status: release.status, headers: { 'Content-Type': 'application/json' } },
      );
    }
    assetId = release.state.assetId;
    assetName = release.state.assetName;
    assetPublicUrl = release.state.assetPublicUrl;
  }
  if (!assetId) {
    return new Response(
      JSON.stringify({
        error: {
          code: 'NO_APK_ASSET',
          message: 'No APK asset is attached to the latest release.',
        },
      }),
      { status: 404, headers: { 'Content-Type': 'application/json' } },
    );
  }

  if (!isPrivate && assetPublicUrl) {
    return Response.redirect(assetPublicUrl, 302);
  }

  const headers: Record<string, string> = {
    Accept: 'application/octet-stream',
    Authorization: `Bearer ${env.GITHUB_TOKEN}`,
    'X-GitHub-Api-Version': '2022-11-28',
    'User-Agent': 'BeeTracker-API/1.1.0',
  };
  if (options.rangeHeader) {
    headers.Range = options.rangeHeader;
  }

  const assetUrl = `${GITHUB_API_HOST}/repos/${env.GITHUB_REPO}/releases/assets/${assetId}`;
  const upstream = await doFetch(
    assetUrl,
    { method: 'GET', headers, redirect: 'follow' },
    30_000,
  );

  if (!upstream.ok && upstream.status !== 206) {
    return new Response(
      JSON.stringify({
        error: {
          code: 'ASSET_FETCH_FAILED',
          message: 'Unable to download the release package right now.',
        },
      }),
      { status: 502, headers: { 'Content-Type': 'application/json' } },
    );
  }

  const outHeaders = new Headers({
    'Content-Type': 'application/vnd.android.package-archive',
    'Content-Disposition': `attachment; filename="${assetName ?? 'WaveTracker.apk'}"`,
    'X-Content-Type-Options': 'nosniff',
    'Cache-Control': 'private, no-store',
  });
  for (const h of ['content-length', 'content-range', 'accept-ranges']) {
    const v = upstream.headers.get(h);
    if (v) outHeaders.set(h, v);
  }
  return new Response(upstream.body, {
    status: upstream.status,
    headers: outHeaders,
  });
}

import { z } from 'zod';

import { readReleaseEnv } from './releases';

export interface ChangelogEntry {
  version: string;
  published_at: string | null;
  url: string | null;
  added: string[];
  changed: string[];
  fixed: string[];
  security: string[];
}

export interface ChangelogPayload {
  channel: string;
  checked_at: string;
  releases: ChangelogEntry[];
  stale: boolean;
}

const releaseItemSchema = z.object({
  tag_name: z.string().min(1),
  body: z.string().nullable().optional(),
  draft: z.boolean(),
  prerelease: z.boolean(),
  published_at: z.string().nullable().optional(),
  html_url: z.string().url().optional(),
});

const CACHE_TTL_MS = 5 * 60 * 1000;
let cachedChangelog: { expiresAt: number; payload: ChangelogPayload } | null = null;

function parseGroups(body: string): Pick<ChangelogEntry, 'added' | 'changed' | 'fixed' | 'security'> {
  const groups = {
    added: [] as string[],
    changed: [] as string[],
    fixed: [] as string[],
    security: [] as string[],
  };
  let current: keyof typeof groups = 'changed';
  for (const rawLine of body.split(/\r?\n/)) {
    const line = rawLine.trim();
    if (!line) continue;
    if (/^#+\s*added/i.test(line)) {
      current = 'added';
      continue;
    }
    if (/^#+\s*changed/i.test(line)) {
      current = 'changed';
      continue;
    }
    if (/^#+\s*fixed/i.test(line)) {
      current = 'fixed';
      continue;
    }
    if (/^#+\s*security/i.test(line)) {
      current = 'security';
      continue;
    }
    const bullet = line.replace(/^[-*]\s+/, '').trim();
    if (bullet && !bullet.startsWith('#')) {
      groups[current].push(bullet);
    }
  }
  return groups;
}

export async function fetchChangelog(): Promise<ChangelogPayload> {
  const now = Date.now();
  if (cachedChangelog && now < cachedChangelog.expiresAt) {
    return cachedChangelog.payload;
  }

  const envRes = readReleaseEnv();
  const checkedAt = new Date(now).toISOString();
  if (!envRes.ok) {
    return {
      channel: 'stable',
      checked_at: checkedAt,
      releases: cachedChangelog?.payload.releases ?? [],
      stale: Boolean(cachedChangelog),
    };
  }
  const env = envRes.env;
  try {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), 5000);
    const res = await fetch(
      `https://api.github.com/repos/${env.GITHUB_REPO}/releases?per_page=15`,
      {
        headers: {
          Accept: 'application/vnd.github+json',
          Authorization: `Bearer ${env.GITHUB_TOKEN}`,
          'X-GitHub-Api-Version': '2022-11-28',
          'User-Agent': 'BeeTracker-API/1.1.0',
        },
        signal: controller.signal,
      },
    ).finally(() => clearTimeout(timer));

    if (!res.ok) {
      return {
        channel: env.GITHUB_RELEASE_CHANNEL,
        checked_at: checkedAt,
        releases: cachedChangelog?.payload.releases ?? [],
        stale: true,
      };
    }

    const parsed = z.array(releaseItemSchema).safeParse(await res.json());
    if (!parsed.success) {
      return {
        channel: env.GITHUB_RELEASE_CHANNEL,
        checked_at: checkedAt,
        releases: cachedChangelog?.payload.releases ?? [],
        stale: true,
      };
    }

    const releases: ChangelogEntry[] = parsed.data
      .filter((r) => !r.draft && (env.GITHUB_RELEASE_CHANNEL !== 'stable' || !r.prerelease))
      .map((r) => ({
        version: r.tag_name.replace(/^v/i, ''),
        published_at: r.published_at ?? null,
        url: r.html_url ?? null,
        ...parseGroups(r.body ?? ''),
      }));

    const payload: ChangelogPayload = {
      channel: env.GITHUB_RELEASE_CHANNEL,
      checked_at: checkedAt,
      releases,
      stale: false,
    };
    cachedChangelog = { expiresAt: now + CACHE_TTL_MS, payload };
    return payload;
  } catch {
    return {
      channel: env.GITHUB_RELEASE_CHANNEL,
      checked_at: checkedAt,
      releases: cachedChangelog?.payload.releases ?? [],
      stale: true,
    };
  }
}

import {
  edgeJson,
  edgeMethodNotAllowed,
  edgeOptions,
} from '../lib/http';

export const config = {
  runtime: 'edge',
};

export default function handler(req: Request): Response {
  if (req.method === 'OPTIONS') {
    return edgeOptions('GET, OPTIONS');
  }
  if (req.method !== 'GET') {
    return edgeMethodNotAllowed('GET, OPTIONS');
  }

  try {
    const supabaseUrl = process.env.SUPABASE_URL?.trim();
    const supabaseAnonKey = process.env.SUPABASE_ANON_KEY?.trim();

    if (!supabaseUrl || !supabaseAnonKey) {
      return edgeJson({ error: 'Server configuration missing' }, 503);
    }

    return edgeJson(
      {
        supabaseUrl,
        supabaseAnonKey,
        storageBucket: process.env.SUPABASE_STORAGE_BUCKET?.trim() || 'beetracker-backups',
        defaultCurrency: 'INR',
        apiVersion: '1.0.0',
      },
      200,
      { 'Cache-Control': 'public, max-age=300, s-maxage=300' },
    );
  } catch {
    return edgeJson({ error: 'Internal server error' }, 500);
  }
}

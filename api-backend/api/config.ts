export const config = {
  runtime: 'edge',
};

export default function handler(req: Request): Response {
  if (req.method !== 'GET') {
    return Response.json({ error: 'Method not allowed' }, { status: 405 });
  }

  const supabaseUrl = process.env.SUPABASE_URL ?? '';
  const supabaseAnonKey = process.env.SUPABASE_ANON_KEY ?? '';
  const storageBucket = process.env.SUPABASE_STORAGE_BUCKET ?? 'beetracker-backups';

  if (!supabaseUrl || !supabaseAnonKey) {
    return Response.json({ error: 'API environment not configured' }, { status: 500 });
  }

  return Response.json(
    {
      supabaseUrl,
      supabaseAnonKey,
      storageBucket,
      defaultCurrency: 'INR',
      apiVersion: '1.0.0',
    },
    {
      status: 200,
      headers: {
        'Cache-Control': 'public, s-maxage=300, stale-while-revalidate=86400',
      },
    },
  );
}

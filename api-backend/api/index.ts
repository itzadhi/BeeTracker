import type { VercelRequest, VercelResponse } from '@vercel/node';

export default function handler(req: VercelRequest, res: VercelResponse) {
  if (req.method !== 'GET') {
    return res.status(405).json({ error: 'Method not allowed' });
  }
  return res.status(200).json({
    service: 'beetracker-api',
    status: 'ok',
    version: '1.0.0',
    defaultCurrency: 'INR',
    endpoints: [
      '/api/health',
      '/api/config',
      '/api/sync/status',
      '/api/auth/delete-account',
    ],
  });
}

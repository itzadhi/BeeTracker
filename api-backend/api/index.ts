export const config = {
  runtime: 'edge',
};

export default function handler(req: Request): Response {
  if (req.method !== 'GET') {
    return Response.json({ error: 'Method not allowed' }, { status: 405 });
  }
  return Response.json({
    service: 'beetracker-api',
    status: 'ok',
    version: '1.0.0',
    runtime: 'edge',
    defaultCurrency: 'INR',
    endpoints: [
      '/health',
      '/status',
      '/api/health',
      '/api/status',
      '/api/config',
      '/api/sync/status',
      '/api/auth/delete-account',
    ],
  });
}

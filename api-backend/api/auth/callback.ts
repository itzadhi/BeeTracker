import type { VercelRequest, VercelResponse } from '@vercel/node';

export default function handler(req: VercelRequest, res: VercelResponse) {
  const query = req.url?.split('?')[1] ?? '';
  const deepLinkBase = 'beetracker://auth-callback';
  const queryPart = query ? `?${query}` : '';

  res.setHeader('Content-Type', 'text/html; charset=utf-8');
  res.status(200).send(`<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1" />
  <title>BeeTracker Verification</title>
  <style>
    body {
      margin: 0; font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;
      background: #000; color: #fff; display: flex; min-height: 100vh;
      align-items: center; justify-content: center; padding: 24px; text-align: center;
    }
    .card {
      max-width: 380px; width: 100%; background: #0d0d0d; border: 1px solid #222;
      border-radius: 16px; padding: 28px 24px;
    }
    h1 { font-size: 20px; margin: 0 0 10px; color: #f8c91c; }
    p { font-size: 14px; color: #bbb; line-height: 1.5; margin: 0 0 22px; }
    a.btn {
      display: inline-block; background: #f8c91c; color: #000; font-weight: 600;
      text-decoration: none; padding: 12px 22px; border-radius: 10px; font-size: 15px;
    }
  </style>
</head>
<body>
  <div class="card">
    <h1>BeeTracker Verified</h1>
    <p>Opening BeeTracker on your device. If the app does not open automatically, tap the button below.</p>
    <a id="openBtn" class="btn" href="${deepLinkBase}${queryPart}">Open BeeTracker</a>
  </div>
  <script>
    (function () {
      var hash = window.location.hash || '';
      var target = ${JSON.stringify(deepLinkBase + queryPart)} + hash;
      document.getElementById('openBtn').setAttribute('href', target);
      window.location.replace(target);
    })();
  </script>
</body>
</html>`);
}

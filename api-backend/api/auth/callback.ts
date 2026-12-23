import {
  BASE_SECURITY_HEADERS,
  edgeJson,
  edgeMethodNotAllowed,
  edgeOptions,
} from '../../lib/http';

export const config = {
  runtime: 'edge',
};

function escapeHtmlAttr(value: string): string {
  return value
    .replaceAll('&', '&amp;')
    .replaceAll('"', '&quot;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;');
}

export default function handler(req: Request): Response {
  if (req.method === 'OPTIONS') {
    return edgeOptions('GET, OPTIONS');
  }
  if (req.method !== 'GET') {
    return edgeMethodNotAllowed('GET, OPTIONS');
  }

  try {
    const url = new URL(req.url);
    const queryPart = url.search || '';
    const deepLinkBase = 'beetracker://auth-callback';
    const rawTarget = `${deepLinkBase}${queryPart}`;
    const safeHref = escapeHtmlAttr(rawTarget);
    const safeJsTarget = JSON.stringify(rawTarget).replaceAll('<', '\\u003c');

    const html = `<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1" />
  <title>BeeTracker Verification</title>
  <style>
    body {
      margin: 0; font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;
      background: #0B0B0B; color: #fff; display: flex; min-height: 100vh;
      align-items: center; justify-content: center; padding: 24px; text-align: center;
    }
    .card {
      max-width: 380px; width: 100%; background: #161616; border: 1px solid #242424;
      border-radius: 16px; padding: 28px 24px;
    }
    h1 { font-size: 20px; margin: 0 0 10px; color: #3DDC3D; }
    p { font-size: 14px; color: #8A8A8A; line-height: 1.5; margin: 0 0 22px; }
    a.btn {
      display: inline-block; background: #fff; color: #000; font-weight: 600;
      text-decoration: none; padding: 12px 22px; border-radius: 8px; font-size: 15px;
    }
  </style>
</head>
<body>
  <div class="card">
    <h1>BeeTracker Verified</h1>
    <p>Opening BeeTracker on your device. If the app does not open automatically, tap the button below.</p>
    <a id="openBtn" class="btn" href="${safeHref}">Open BeeTracker</a>
  </div>
  <script>
    (function () {
      var hash = window.location.hash || '';
      var target = ${safeJsTarget} + hash;
      document.getElementById('openBtn').setAttribute('href', target);
      window.location.replace(target);
    })();
  </script>
</body>
</html>`;

    return new Response(html, {
      status: 200,
      headers: {
        ...BASE_SECURITY_HEADERS,
        'Content-Type': 'text/html; charset=utf-8',
        'Cache-Control': 'no-store',
      },
    });
  } catch {
    return edgeJson({ error: 'Internal server error' }, 500);
  }
}

import { createServer } from "node:http";

const HOST = process.env.HOST || "0.0.0.0";
const PORT = Number(process.env.PORT || 3000);
const API_URL = process.env.NEXT_PUBLIC_API_URL || "http://api.__PROJECT__.localhost";
const AUTH_URL = process.env.NEXT_PUBLIC_KEYCLOAK_URL || "http://auth.__PROJECT__.localhost/auth";

const server = createServer((req, res) => {
  if (req.url === "/health") {
    res.writeHead(200, { "Content-Type": "application/json; charset=utf-8" });
    res.end(JSON.stringify({ status: "ok", project: "__PROJECT__", service: "frontend" }));
    return;
  }

  res.writeHead(200, { "Content-Type": "text/html; charset=utf-8" });
  res.end(`<!doctype html>
<html lang="es">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1" />
  <title>__PROJECT__ — CachyOS Podman Quadlets</title>
  <style>
    body { font-family: system-ui, sans-serif; background: #0f172a; color: #e2e8f0; margin: 0; padding: 3rem 1.5rem; }
    main { max-width: 680px; margin: 0 auto; background: #1e293b; border: 1px solid #334155; border-radius: 12px; padding: 2rem; }
    h1 { margin-top: 0; color: #38bdf8; }
    code, a { color: #7dd3fc; }
    ul { line-height: 1.8; }
  </style>
</head>
<body>
  <main>
    <h1>🚀 __PROJECT__ (Fullstack Quadlet)</h1>
    <p>Servidor de desarrollo Frontend activo en Podman Rootless + Systemd Quadlets.</p>
    <ul>
      <li>Backend API: <a href="${API_URL}/health">${API_URL}/health</a></li>
      <li>Keycloak Auth: <a href="${AUTH_URL}">${AUTH_URL}</a></li>
      <li>Healthcheck local: <code>/health</code></li>
    </ul>
  </main>
</body>
</html>`);
});

server.listen(PORT, HOST, () => {
  console.log(`[__PROJECT__-frontend] Escuchando en http://${HOST}:${PORT}`);
});

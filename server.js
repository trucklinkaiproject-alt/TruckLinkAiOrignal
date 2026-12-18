const http = require('http');
const fs = require('fs');
const path = require('path');

const PORT = parseInt(process.env.PORT || '10000', 10);
const HOST = '0.0.0.0';
const ROOT_DIR = __dirname;
const PUBLIC_DIR = path.join(ROOT_DIR, 'public');
const INDEX_PATH = path.join(PUBLIC_DIR, 'index.html');
const METADATA_PATH = path.join(ROOT_DIR, 'metadata.json');
const APK_CANDIDATES = [
  path.join(ROOT_DIR, 'app-release.apk'),
  path.join(PUBLIC_DIR, 'app-release.apk'),
];

function resolveApkPath() {
  for (const candidate of APK_CANDIDATES) {
    try {
      const stat = fs.statSync(candidate);
      if (stat.isFile() && stat.size > 0) {
        return { filePath: candidate, stat };
      }
    } catch (_) {}
  }
  return null;
}

function readMetadata(apkInfo) {
  let meta = {
    appName: 'TruckLink AI',
    packageId: 'com.example.trucklinkai_orignal',
    version: '1.0.0',
    buildNumber: '1',
    sizeBytes: apkInfo ? apkInfo.stat.size : 0,
    sizeFormatted: apkInfo
      ? `${(apkInfo.stat.size / (1024 * 1024)).toFixed(2)} MB`
      : 'Unavailable',
    sha256: 'Pending build',
    updatedAt: apkInfo ? apkInfo.stat.mtime.toISOString() : new Date().toISOString(),
    commitSha: '',
  };

  try {
    if (fs.existsSync(METADATA_PATH)) {
      const content = fs.readFileSync(METADATA_PATH, 'utf8').replace(/^\uFEFF/, '');
      const raw = JSON.parse(content);
      meta = { ...meta, ...raw };
    }
  } catch (_) {}

  meta.apkAvailable = Boolean(apkInfo);
  meta.downloadPath = '/download/trucklink-ai.apk';
  return meta;
}

function escapeHtml(value) {
  return String(value ?? '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

function formatDisplayDate(iso) {
  try {
    const d = new Date(iso);
    if (Number.isNaN(d.getTime())) return 'Recently updated';
    return d.toLocaleDateString('en-US', {
      year: 'numeric',
      month: 'short',
      day: '2-digit',
      timeZone: 'UTC',
    }) + ' (UTC)';
  } catch (_) {
    return 'Recently updated';
  }
}

function renderIndexHtml(meta) {
  let html = fs.readFileSync(INDEX_PATH, 'utf8');
  const replacements = {
    '{{APP_NAME}}': escapeHtml(meta.appName || 'TruckLink AI'),
    '{{VERSION}}': escapeHtml(meta.version || '1.0.0'),
    '{{BUILD_NUMBER}}': escapeHtml(meta.buildNumber || '1'),
    '{{SIZE_FORMATTED}}': escapeHtml(meta.sizeFormatted || 'Unavailable'),
    '{{SIZE_BYTES}}': escapeHtml(String(meta.sizeBytes || 0)),
    '{{SHA256}}': escapeHtml(meta.sha256 || 'Pending'),
    '{{UPDATED_AT}}': escapeHtml(formatDisplayDate(meta.updatedAt)),
    '{{COMMIT_SHORT}}': escapeHtml(
      meta.commitSha ? String(meta.commitSha).slice(0, 7) : 'release'
    ),
    '{{STATUS_TEXT}}': meta.apkAvailable
      ? 'Verified Release Build Ready'
      : 'APK Build Pending',
    '{{DOWNLOAD_DISABLED_ATTR}}': meta.apkAvailable ? '' : 'aria-disabled="true"',
  };

  for (const [token, val] of Object.entries(replacements)) {
    html = html.split(token).join(val);
  }
  return html;
}

function sendJson(res, statusCode, payload) {
  const body = JSON.stringify(payload, null, 2);
  res.writeHead(statusCode, {
    'Content-Type': 'application/json; charset=utf-8',
    'Content-Length': Buffer.byteLength(body),
    'Cache-Control': 'no-cache, must-revalidate',
  });
  res.end(body);
}

function serveApk(req, res) {
  const apkInfo = resolveApkPath();
  if (!apkInfo) {
    return sendJson(res, 404, {
      error: 'APK not found',
      message: 'No verified release APK is currently published on this server.',
    });
  }

  const meta = readMetadata(apkInfo);
  const totalSize = apkInfo.stat.size;
  const safeVersion = String(meta.version || '1.0.0').replace(/[^a-zA-Z0-9._-]/g, '');
  const downloadFilename = `TruckLinkAI-v${safeVersion}.apk`;

  const baseHeaders = {
    'Content-Type': 'application/vnd.android.package-archive',
    'Content-Disposition': `attachment; filename="${downloadFilename}"`,
    'Accept-Ranges': 'bytes',
    'Cache-Control': 'no-cache, must-revalidate',
    'X-Content-Type-Options': 'nosniff',
  };

  const rangeHeader = req.headers.range;
  if (rangeHeader && /^bytes=\d*-\d*$/.test(rangeHeader)) {
    const [startStr, endStr] = rangeHeader.replace('bytes=', '').split('-');
    let start = startStr ? parseInt(startStr, 10) : 0;
    let end = endStr ? parseInt(endStr, 10) : totalSize - 1;

    if (Number.isNaN(start) || start < 0) start = 0;
    if (Number.isNaN(end) || end >= totalSize) end = totalSize - 1;

    if (start > end || start >= totalSize) {
      res.writeHead(416, { 'Content-Range': `bytes */${totalSize}` });
      return res.end();
    }

    const chunkSize = end - start + 1;
    res.writeHead(206, {
      ...baseHeaders,
      'Content-Range': `bytes ${start}-${end}/${totalSize}`,
      'Content-Length': chunkSize,
    });

    if (req.method === 'HEAD') return res.end();
    return fs.createReadStream(apkInfo.filePath, { start, end }).pipe(res);
  }

  res.writeHead(200, {
    ...baseHeaders,
    'Content-Length': totalSize,
  });

  if (req.method === 'HEAD') return res.end();
  return fs.createReadStream(apkInfo.filePath).pipe(res);
}

const server = http.createServer((req, res) => {
  const urlPath = (req.url || '/').split('?')[0];

  if (req.method !== 'GET' && req.method !== 'HEAD') {
    return sendJson(res, 405, { error: 'Method not allowed' });
  }

  if (urlPath === '/health') {
    const apkInfo = resolveApkPath();
    const meta = readMetadata(apkInfo);
    return sendJson(res, 200, {
      status: 'ok',
      service: 'trucklink-ai-apk-hosting',
      apkAvailable: meta.apkAvailable,
      version: meta.version,
      buildNumber: meta.buildNumber,
      sha256: meta.sha256,
    });
  }

  if (urlPath === '/api/metadata') {
    const apkInfo = resolveApkPath();
    return sendJson(res, 200, readMetadata(apkInfo));
  }

  if (
    urlPath === '/download/trucklink-ai.apk' ||
    urlPath === '/app-release.apk'
  ) {
    return serveApk(req, res);
  }

  if (urlPath === '/' || urlPath === '/index.html') {
    try {
      const apkInfo = resolveApkPath();
      const html = renderIndexHtml(readMetadata(apkInfo));
      res.writeHead(200, {
        'Content-Type': 'text/html; charset=utf-8',
        'Content-Length': Buffer.byteLength(html),
        'Cache-Control': 'no-cache, must-revalidate',
      });
      if (req.method === 'HEAD') return res.end();
      return res.end(html);
    } catch (err) {
      return sendJson(res, 500, { error: 'Failed to render download page' });
    }
  }

  return sendJson(res, 404, { error: 'Not found' });
});

server.listen(PORT, HOST, () => {
  console.log(`TruckLink AI APK Hosting listening on http://${HOST}:${PORT}`);
});

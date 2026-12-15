// SPDX-License-Identifier: GPL-3.0-or-later
// Self-hosted Cloudflare Worker lyrics aggregator for Rayhum.
// Exposes POST/GET /v2/lyrics returning the SSE event format parsed by
// Rayhum's LyricsManager::parseBetterLyricsSse().

const WORKER_UA = "Rayhum-Lyrics-Worker/1.0";
const PROVIDER_TIMEOUT_MS = 7500;

function xmlEscape(str) {
  return String(str ?? "")
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;");
}

function msToTtmlTime(ms) {
  const safe = Math.max(0, Math.round(Number(ms) || 0));
  const hrs = Math.floor(safe / 3600000);
  const mins = Math.floor((safe % 3600000) / 60000);
  const secs = Math.floor((safe % 60000) / 1000);
  const rem = safe % 1000;
  const secPart = `${String(secs).padStart(2, "0")}.${String(rem).padStart(3, "0")}`;
  if (hrs > 0) {
    return `${hrs}:${String(mins).padStart(2, "0")}:${secPart}`;
  }
  return `${mins}:${secPart}`;
}

// Convert LyricsPlus / BiniLyrics JSON payload into standard TTML so Rayhum's
// LyricsManager::parseTtml() preserves syllable timing, background vocals & songwriters.
function lyricsPlusJsonToTtml(json) {
  if (!json || !Array.isArray(json.lyrics) || json.lyrics.length === 0) {
    return null;
  }

  const rawType = String(json.type || "").toLowerCase();
  const hasSyllables =
    rawType.includes("syllable") ||
    rawType.includes("word") ||
    json.lyrics.some((l) => Array.isArray(l.syllabus) && l.syllabus.length > 0);
  const timingType = hasSyllables ? "syllable" : "line";

  const writers = [];
  if (json.metadata && Array.isArray(json.metadata.songWriters)) {
    for (const w of json.metadata.songWriters) {
      const clean = String(w || "").trim();
      if (clean && !writers.includes(clean)) writers.push(clean);
    }
  }

  const headParts = [];
  if (writers.length > 0) {
    headParts.push(
      "<head><metadata><songwriters>" +
        writers.map((w) => `<songwriter>${xmlEscape(w)}</songwriter>`).join("") +
        "</songwriters></metadata></head>"
    );
  }

  const pLines = [];
  for (const line of json.lyrics) {
    const lineStart = Number(line.time) || 0;
    const lineDur = Math.max(0, Number(line.duration) || 0);
    const lineEnd = lineStart + (lineDur > 0 ? lineDur : 3000);
    const agent = line.element && line.element.singer ? ` ttm:agent="${xmlEscape(line.element.singer)}"` : "";

    if (Array.isArray(line.syllabus) && line.syllabus.length > 0) {
      const spans = [];
      for (const syl of line.syllabus) {
        const sStart = Number(syl.time) || lineStart;
        const sDur = Math.max(10, Number(syl.duration) || 150);
        const sEnd = sStart + sDur;
        const txt = xmlEscape(syl.text ?? "");
        if (syl.isBackground) {
          spans.push(`<span ttm:role="x-bg"><span begin="${msToTtmlTime(sStart)}" end="${msToTtmlTime(sEnd)}">${txt}</span></span>`);
        } else {
          spans.push(`<span begin="${msToTtmlTime(sStart)}" end="${msToTtmlTime(sEnd)}">${txt}</span>`);
        }
      }
      pLines.push(`<p begin="${msToTtmlTime(lineStart)}" end="${msToTtmlTime(lineEnd)}"${agent}>${spans.join("")}</p>`);
    } else {
      const txt = xmlEscape(line.text ?? "");
      if (txt.trim().length > 0) {
        pLines.push(`<p begin="${msToTtmlTime(lineStart)}" end="${msToTtmlTime(lineEnd)}"${agent}>${txt}</p>`);
      }
    }
  }

  if (pLines.length === 0) return null;

  const langAttr = json.metadata && json.metadata.language ? ` xml:lang="${xmlEscape(json.metadata.language)}"` : "";
  const ttml =
    `<?xml version="1.0" encoding="utf-8"?>` +
    `<tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata" xmlns:itunes="http://music.apple.com/lyric-ttml-internal"${langAttr} itunes:timing="${timingType}">` +
    headParts.join("") +
    `<body><div>${pLines.join("")}</div></body></tt>`;

  return { ttml, timingType };
}

async function fetchWithTimeout(url, headers = {}) {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), PROVIDER_TIMEOUT_MS);
  try {
    return await fetch(url, {
      headers: {
        "User-Agent": WORKER_UA,
        Accept: "application/json, text/plain, application/xml, */*",
        ...headers,
      },
      signal: controller.signal,
    });
  } finally {
    clearTimeout(timer);
  }
}

async function queryBetterLyrics(env, q) {
  const base = (env.UPSTREAM_BETTER_LYRICS || "").trim();
  if (!base) return null;
  const u = new URL(base);
  u.searchParams.set("s", q.song);
  if (q.artist) u.searchParams.set("a", q.artist);
  if (q.album) u.searchParams.set("al", q.album);
  if (q.duration > 0) u.searchParams.set("d", String(q.duration));

  const resp = await fetchWithTimeout(u.toString());
  if (!resp.ok) return null;
  const text = (await resp.text()).trim();
  if (!text) return null;

  // Accept either JSON { ttml: "..." } or raw TTML XML
  try {
    const obj = JSON.parse(text);
    const ttml = obj.ttml || obj.lyrics || "";
    if (typeof ttml === "string" && ttml.trim().length > 0) {
      return { provider: "golyrics", results: { lyrics: ttml } };
    }
    return null;
  } catch {
    if (text.includes("<tt")) {
      return { provider: "golyrics", results: { lyrics: text } };
    }
    return null;
  }
}

async function queryBiniLyrics(env, q) {
  const base = (env.UPSTREAM_LYRICSPLUS || "").trim();
  if (!base) return null;
  const u = new URL(base);
  u.searchParams.set("title", q.song);
  if (q.artist) u.searchParams.set("artist", q.artist);
  if (q.album) u.searchParams.set("album", q.album);
  if (q.duration > 0) u.searchParams.set("duration", String(q.duration));
  u.searchParams.set("source", "apple,lyricsplus,musixmatch,spotify");

  const resp = await fetchWithTimeout(u.toString());
  if (!resp.ok) return null;
  const text = (await resp.text()).trim();
  if (!text) return null;

  if (text.includes("<tt")) {
    return { provider: "binimum", results: { lyrics: text } };
  }
  try {
    const json = JSON.parse(text);
    if (typeof json.ttml === "string" && json.ttml.includes("<tt")) {
      return {
        provider: "binimum",
        results: { lyrics: json.ttml, timingType: json.timingType || "" },
      };
    }
    const converted = lyricsPlusJsonToTtml(json);
    if (converted) {
      return {
        provider: "binimum",
        results: { lyrics: converted.ttml, timingType: converted.timingType },
      };
    }
  } catch {
    return null;
  }
  return null;
}

async function queryQqMusic(env, q) {
  const base = (env.UPSTREAM_QQ || "").trim();
  if (!base) return null;
  const u = new URL(base);
  u.searchParams.set("s", q.song);
  if (q.artist) u.searchParams.set("a", q.artist);
  if (q.duration > 0) u.searchParams.set("d", String(q.duration));

  const resp = await fetchWithTimeout(u.toString());
  if (!resp.ok) return null;
  const text = (await resp.text()).trim();
  if (!text) return null;
  return { provider: "qq", results: { lyrics: text } };
}

async function queryKuGou(env, q) {
  const base = (env.UPSTREAM_KUGOU || "").trim();
  if (!base) return null;
  const u = new URL(base);
  u.searchParams.set("s", q.song);
  if (q.artist) u.searchParams.set("a", q.artist);
  if (q.duration > 0) u.searchParams.set("d", String(q.duration));

  const resp = await fetchWithTimeout(u.toString());
  if (!resp.ok) return null;
  const text = (await resp.text()).trim();
  if (!text) return null;
  return { provider: "kugou", results: { lyrics: text } };
}

async function queryLrclib(env, q) {
  const base = (env.UPSTREAM_LRCLIB || "").trim();
  if (!base) return null;
  const u = new URL(base);
  u.searchParams.set("track_name", q.song);
  if (q.artist) u.searchParams.set("artist_name", q.artist);

  const resp = await fetchWithTimeout(u.toString());
  if (!resp.ok) return null;
  const hits = await resp.json();
  if (!Array.isArray(hits) || hits.length === 0) return null;

  let best = null;
  let bestDelta = Number.POSITIVE_INFINITY;
  let bestHasSynced = false;
  for (const h of hits) {
    if (!h || h.instrumental) continue;
    const synced = String(h.syncedLyrics || "").trim();
    const plain = String(h.plainLyrics || "").trim();
    if (!synced && !plain) continue;
    const hasSynced = synced.length > 0;
    const delta = q.duration > 0 && h.duration > 0 ? Math.abs(Number(h.duration) - q.duration) : 0;
    if (q.duration > 0 && h.duration > 0 && delta > 8) continue;
    if (!best || (hasSynced && !bestHasSynced) || (hasSynced === bestHasSynced && delta < bestDelta)) {
      best = h;
      bestHasSynced = hasSynced;
      bestDelta = delta;
    }
  }
  if (!best) return null;
  return {
    provider: "lrclib",
    results: {
      synced: String(best.syncedLyrics || "").trim(),
      plain: String(best.plainLyrics || "").trim(),
    },
  };
}

function sseEvent(name, payload) {
  return `event: ${name}\ndata: ${JSON.stringify(payload)}\n\n`;
}

async function parseQuery(request, url) {
  let song = "";
  let artist = "";
  let album = "";
  let duration = 0;

  if (request.method === "POST") {
    const ct = (request.headers.get("Content-Type") || "").toLowerCase();
    if (ct.includes("application/json")) {
      const body = await request.json().catch(() => ({}));
      song = String(body.song || body.title || "").trim();
      artist = String(body.artist || "").trim();
      album = String(body.album || "").trim();
      duration = Math.max(0, Math.round(Number(body.duration) || 0));
    } else {
      const text = await request.text();
      const form = new URLSearchParams(text);
      song = (form.get("song") || form.get("title") || "").trim();
      artist = (form.get("artist") || "").trim();
      album = (form.get("album") || "").trim();
      duration = Math.max(0, Math.round(Number(form.get("duration")) || 0));
    }
  } else {
    song = (url.searchParams.get("song") || url.searchParams.get("title") || "").trim();
    artist = (url.searchParams.get("artist") || "").trim();
    album = (url.searchParams.get("album") || "").trim();
    duration = Math.max(0, Math.round(Number(url.searchParams.get("duration")) || 0));
  }

  return { song, artist, album, duration };
}

export default {
  async fetch(request, env, ctx) {
    const url = new URL(request.url);

    if (request.method === "OPTIONS") {
      return new Response(null, {
        status: 204,
        headers: {
          "Access-Control-Allow-Origin": "*",
          "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
          "Access-Control-Allow-Headers": "Content-Type",
        },
      });
    }

    if (url.pathname === "/health" || url.pathname === "/") {
      return Response.json({
        ok: true,
        service: "rayhum-lyrics-worker",
        endpoint: "/v2/lyrics",
      });
    }

    if (url.pathname !== "/v2/lyrics") {
      return Response.json({ error: "Not found" }, { status: 404 });
    }

    const reqPrefix = (env.REQUIRED_UA_PREFIX || "").trim();
    if (reqPrefix) {
      const ua = request.headers.get("User-Agent") || "";
      if (!ua.startsWith(reqPrefix)) {
        return Response.json({ error: "Forbidden" }, { status: 403 });
      }
    }

    const q = await parseQuery(request, url);
    if (!q.song) {
      return Response.json({ error: "Missing required 'song' parameter" }, { status: 400 });
    }

    // Normalized GET cache key so both POST and GET share Cloudflare Edge Cache
    const cacheUrl = new URL(`${url.origin}/__cache/v2/lyrics`);
    cacheUrl.searchParams.set("s", q.song.toLowerCase());
    cacheUrl.searchParams.set("a", q.artist.toLowerCase());
    cacheUrl.searchParams.set("al", q.album.toLowerCase());
    cacheUrl.searchParams.set("d", String(q.duration));
    const cacheKey = new Request(cacheUrl.toString(), { method: "GET" });

    const cache = caches.default;
    const cached = await cache.match(cacheKey);
    if (cached) {
      const hitHeaders = new Headers(cached.headers);
      hitHeaders.set("X-Rayhum-Cache", "HIT");
      return new Response(cached.body, { status: cached.status, headers: hitHeaders });
    }

    // Fan out to all enabled upstream providers in parallel
    const settled = await Promise.allSettled([
      queryBetterLyrics(env, q),
      queryBiniLyrics(env, q),
      queryQqMusic(env, q),
      queryKuGou(env, q),
      queryLrclib(env, q),
    ]);

    const chunks = [];
    if (q.duration > 0) {
      chunks.push(sseEvent("metadata", { duration: q.duration }));
    }

    let foundCount = 0;
    for (const item of settled) {
      if (item.status === "fulfilled" && item.value) {
        chunks.push(sseEvent("provider", item.value));
        foundCount++;
      }
    }
    chunks.push(sseEvent("done", { providers: foundCount }));

    const ttlFound = Number(env.CACHE_TTL_FOUND_SEC) || 604800;
    const ttlEmpty = Number(env.CACHE_TTL_EMPTY_SEC) || 3600;
    const ttl = foundCount > 0 ? ttlFound : ttlEmpty;

    const response = new Response(chunks.join(""), {
      status: 200,
      headers: {
        "Content-Type": "text/event-stream; charset=utf-8",
        "Cache-Control": `public, max-age=${ttl}`,
        "X-Rayhum-Cache": "MISS",
        "X-Rayhum-Providers": String(foundCount),
      },
    });

    ctx.waitUntil(cache.put(cacheKey, response.clone()));
    return response;
  },
};

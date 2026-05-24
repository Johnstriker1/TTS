const http = require("http");
const fs = require("fs");
const path = require("path");
const crypto = require("crypto");

const PORT = Number(process.env.PORT || 3000);
const HOST = process.env.HOST || "0.0.0.0";
const PUBLIC_DIR = path.join(__dirname, "public");

const mimeTypes = {
  ".html": "text/html; charset=utf-8",
  ".css": "text/css; charset=utf-8",
  ".js": "application/javascript; charset=utf-8",
  ".json": "application/json; charset=utf-8",
  ".svg": "image/svg+xml",
  ".png": "image/png",
  ".jpg": "image/jpeg",
  ".jpeg": "image/jpeg",
  ".webp": "image/webp",
  ".mp3": "audio/mpeg",
  ".wav": "audio/wav"
};

const voiceCatalog = [
  {
    id: "aria_global_f",
    name: "Aria Global",
    gender: "female",
    accent: "International English",
    languages: ["en-US", "en-GB", "ur-PK", "hi-IN", "ar-SA", "fr-FR", "es-ES"],
    tone: "Warm narrator",
    provider: "Browser preview / premium-ready"
  },
  {
    id: "zayn_south_asia_m",
    name: "Zayn Studio",
    gender: "male",
    accent: "South Asian English",
    languages: ["en-IN", "en-PK", "ur-PK", "hi-IN"],
    tone: "Confident commercial",
    provider: "Browser preview / premium-ready"
  },
  {
    id: "sofia_latam_f",
    name: "Sofia LatAm",
    gender: "female",
    accent: "Latin American Spanish",
    languages: ["es-MX", "es-ES", "en-US"],
    tone: "Bright conversational",
    provider: "Browser preview / premium-ready"
  },
  {
    id: "noah_british_m",
    name: "Noah Editorial",
    gender: "male",
    accent: "British English",
    languages: ["en-GB", "en-US", "fr-FR", "de-DE"],
    tone: "Calm documentary",
    provider: "Browser preview / premium-ready"
  }
];

function sendJson(res, status, payload) {
  const body = JSON.stringify(payload, null, 2);
  res.writeHead(status, {
    "Content-Type": "application/json; charset=utf-8",
    "Content-Length": Buffer.byteLength(body)
  });
  res.end(body);
}

function readBody(req) {
  return new Promise((resolve, reject) => {
    let body = "";
    req.on("data", chunk => {
      body += chunk;
      if (body.length > 15_000_000) {
        reject(new Error("Payload is too large."));
        req.destroy();
      }
    });
    req.on("end", () => resolve(body));
    req.on("error", reject);
  });
}

function escapeXml(value) {
  return String(value)
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&apos;");
}

function splitText(text, maxLength) {
  const clean = text.trim().replace(/\s+/g, " ");
  if (clean.length <= maxLength) return [clean];

  const chunks = [];
  let current = "";
  clean.split(/(?<=[.!?۔؟])\s+/).forEach(sentence => {
    if ((current + " " + sentence).trim().length <= maxLength) {
      current = (current + " " + sentence).trim();
      return;
    }
    if (current) chunks.push(current);
    if (sentence.length <= maxLength) {
      current = sentence;
      return;
    }
    for (let index = 0; index < sentence.length; index += maxLength) {
      chunks.push(sentence.slice(index, index + maxLength));
    }
    current = "";
  });
  if (current) chunks.push(current);
  return chunks;
}

function buildSsml({ text, language, rate, pitch, emotion, pauseMs, emphasis }) {
  const emotionStyle = {
    neutral: "calm",
    happy: "cheerful",
    excited: "excited",
    sad: "sad",
    serious: "serious",
    whisper: "soft"
  }[emotion] || "calm";

  const safeText = escapeXml(text);
  const breakTag = pauseMs > 0 ? `<break time="${Number(pauseMs)}ms"/>` : "";
  const emphasisOpen = emphasis ? '<emphasis level="strong">' : "";
  const emphasisClose = emphasis ? "</emphasis>" : "";

  return [
    `<speak version="1.0" xml:lang="${escapeXml(language)}">`,
    `  <voice name="selected-voice">`,
    `    <prosody rate="${Number(rate)}%" pitch="${Number(pitch)}%">`,
    `      <mstts:express-as style="${emotionStyle}">`,
    `        ${emphasisOpen}${safeText}${emphasisClose}${breakTag}`,
    "      </mstts:express-as>",
    "    </prosody>",
    "  </voice>",
    "</speak>"
  ].join("\n");
}

async function handleApi(req, res) {
  if (req.method === "GET" && req.url === "/api/health") {
    sendJson(res, 200, { status: "ok", service: "human-voice-studio" });
    return;
  }

  if (req.method === "GET" && req.url === "/api/voices") {
    sendJson(res, 200, {
      voices: voiceCatalog,
      limits: {
        browserPreviewCharacters: 32000,
        recommendedChunkCharacters: 4500,
        cloneSampleSeconds: "30-180",
        note: "True premium synthesis and cloning require a provider API key and speaker consent."
      }
    });
    return;
  }

  if (req.method === "POST" && req.url === "/api/generate") {
    try {
      const body = JSON.parse(await readBody(req) || "{}");
      const text = String(body.text || "");
      if (!text.trim()) {
        sendJson(res, 400, { error: "Text is required." });
        return;
      }

      const chunks = splitText(text, Number(body.maxChunkLength || 4500));
      const ssml = chunks.map(chunk => buildSsml({
        text: chunk,
        language: body.language || "en-US",
        rate: body.rate || 100,
        pitch: body.pitch || 0,
        emotion: body.emotion || "neutral",
        pauseMs: body.pauseMs || 0,
        emphasis: Boolean(body.emphasis)
      }));

      sendJson(res, 200, {
        mode: process.env.TTS_PROVIDER ? "provider-ready" : "browser-preview",
        provider: process.env.TTS_PROVIDER || "none",
        requestId: crypto.randomUUID(),
        characters: text.length,
        chunks: chunks.length,
        ssml,
        audioUrl: null,
        message: "Generated SSML and chunk plan. Add a provider adapter in server.js to return premium audio."
      });
    } catch (error) {
      sendJson(res, 500, { error: error.message });
    }
    return;
  }

  if (req.method === "POST" && req.url === "/api/clone") {
    try {
      const body = JSON.parse(await readBody(req) || "{}");
      const consent = Boolean(body.consent);
      if (!consent) {
        sendJson(res, 400, { error: "Voice cloning requires explicit speaker consent." });
        return;
      }

      sendJson(res, 200, {
        cloneId: `clone_${crypto.randomBytes(6).toString("hex")}`,
        status: "profile-ready-for-provider",
        name: body.name || "Untitled Clone",
        message: "Clone profile created. Connect a cloning provider to train or register the uploaded samples."
      });
    } catch (error) {
      sendJson(res, 500, { error: error.message });
    }
    return;
  }

  sendJson(res, 404, { error: "API route not found." });
}

function serveStatic(req, res) {
  const requested = decodeURIComponent(req.url.split("?")[0]);
  const relativePath = requested === "/" ? "/index.html" : requested;
  const filePath = path.normalize(path.join(PUBLIC_DIR, relativePath));

  if (!filePath.startsWith(PUBLIC_DIR)) {
    res.writeHead(403);
    res.end("Forbidden");
    return;
  }

  fs.readFile(filePath, (error, data) => {
    if (error) {
      res.writeHead(404);
      res.end("Not found");
      return;
    }
    res.writeHead(200, {
      "Content-Type": mimeTypes[path.extname(filePath)] || "application/octet-stream"
    });
    res.end(data);
  });
}

const server = http.createServer((req, res) => {
  if (req.url.startsWith("/api/")) {
    handleApi(req, res);
    return;
  }
  serveStatic(req, res);
});

server.listen(PORT, HOST, () => {
  console.log(`Human Voice Studio is running on ${HOST}:${PORT}`);
});

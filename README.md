# Human Voice Studio

A full-stack text-to-speech studio starter inspired by premium TTS products. It includes:

- Multilingual voice profile controls
- Accent, gender, pace, tone pitch, emotion, emphasis and pause controls
- Browser speech preview for immediate testing
- Backend endpoints for voice catalogs, SSML generation and clone-profile workflow
- Long-script chunk planning for provider limits
- Consent gate for voice cloning

## Run

```powershell
npm start
```

If Node is blocked on your Windows machine, run the built-in PowerShell server:

```powershell
powershell -ExecutionPolicy Bypass -File .\server.ps1
```

Open:

```text
http://localhost:3000
```

## Deploy Externally

Recommended: Render or Railway. This app is a long-running Node web service, so these platforms fit without changing the backend.

### Render

1. Push this folder to a GitHub repository.
2. Go to Render and create a new Web Service from that repo.
3. Render can read `render.yaml`, or use these settings manually:
   - Build Command: `npm install`
   - Start Command: `npm start`
   - Health Check Path: `/api/health`
4. After deploy, Render gives you a public `onrender.com` URL.

### Railway

1. Push this folder to a GitHub repository.
2. Create a Railway project from the repo.
3. Railway can use `railway.json`; if it asks for a start command, use `npm start`.
4. Generate a public domain from the service settings.

## Real Premium Audio

The app works immediately using the browser's built-in speech engine, but true ElevenLabs-like quality, downloadable audio and trained voice clones require a paid TTS provider API. Add your provider adapter inside `server.js` in the `/api/generate` and `/api/clone` routes.

Recommended production path:

1. Keep the current UI and request shape.
2. Add provider environment variables such as `TTS_PROVIDER`, `TTS_API_KEY` and default model IDs.
3. Replace the current SSML-only response with real audio generation.
4. Store generated audio in object storage and return `audioUrl`.
5. Store clone consent records and voice ownership proof before training clones.

Voice cloning should only be enabled for voices you own or have explicit permission to use.

# NOVA AI

A Flutter AI assistant with a Node.js API powered by Groq.

## Project layout
- `mobile/`: Flutter Android/iOS application.
- `server/`: Node.js API for chat streaming, image understanding, audio transcription, and a starter credits endpoint.

## Requirements
- Flutter stable (3.3+)
- Node.js 20+
- A Groq API key

## Backend setup
1. Open a terminal in `server`.
2. Run `npm install`.
3. Copy `.env.example` to `.env`.
4. Add your Groq API key to `GROQ_API_KEY`.
5. Run `npm run dev`.

The API listens on port 3000 by default. Never put the Groq key in the Flutter app or commit your real `.env` file.

## Mobile setup
1. Open `mobile` in a Flutter environment.
2. Run `flutter pub get`.
3. Set the API base URL in `lib/config.dart`.
4. Run `flutter run`.

## Current implementation status
This is the first project foundation. Chat streaming, image upload, and audio transcription are wired to the backend. Credits are an in-memory development demonstration and reset when the server restarts. PRO is represented as an entitlement placeholder; production accounts, persistent credit ledger, subscription verification, and payment integration must be added before launch.

## API routes
- `GET /health`
- `POST /api/chat/stream` (SSE)
- `POST /api/vision` (multipart image upload)
- `POST /api/audio/transcribe` (multipart audio upload)
- `GET /api/credits/:userId` (development demo)

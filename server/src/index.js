import "dotenv/config";
import express from "express";
import cors from "cors";
import multer from "multer";
import Groq from "groq-sdk";

const app = express();
const upload = multer({
  storage: multer.memoryStorage(),
  limits: { fileSize: 8 * 1024 * 1024 }
});

app.use(cors());
app.use(express.json({ limit: "1mb" }));

const groq = process.env.GROQ_API_KEY
  ? new Groq({ apiKey: process.env.GROQ_API_KEY })
  : null;

const demoCredits = new Map();

function requireGroq(req, res, next) {
  if (!groq) return res.status(503).json({ error: "The AI service is not configured yet." });
  next();
}

app.get("/health", (_req, res) => {
  res.json({ service: "NOVA AI API", status: "online", groqConfigured: Boolean(groq) });
});

app.post("/api/chat/stream", requireGroq, async (req, res) => {
  const { messages } = req.body ?? {};
  if (!Array.isArray(messages) || messages.length === 0) {
    return res.status(400).json({ error: "A non-empty messages array is required." });
  }

  res.setHeader("Content-Type", "text/event-stream; charset=utf-8");
  res.setHeader("Cache-Control", "no-cache, no-transform");
  res.setHeader("Connection", "keep-alive");
  res.flushHeaders?.();

  try {
    const stream = await groq.chat.completions.create({
      model: process.env.GROQ_CHAT_MODEL || "llama-3.3-70b-versatile",
      messages: messages.map((m) => ({
        role: ["system", "user", "assistant"].includes(m.role) ? m.role : "user",
        content: String(m.content ?? "")
      })),
      temperature: 0.7,
      max_tokens: 2048,
      stream: true
    });

    for await (const chunk of stream) {
      const token = chunk.choices?.[0]?.delta?.content ?? "";
      if (token) res.write(`data: ${JSON.stringify({ token })}\n\n`);
    }
    res.write("data: [DONE]\n\n");
    res.end();
  } catch (error) {
    res.write(`data: ${JSON.stringify({ error: "The AI request failed." })}\n\n`);
    res.end();
  }
});

app.post("/api/vision", requireGroq, upload.single("image"), async (req, res) => {
  if (!req.file) return res.status(400).json({ error: "Please attach an image." });
  const mime = req.file.mimetype;
  if (!["image/jpeg", "image/png", "image/webp"].includes(mime)) {
    return res.status(415).json({ error: "Use a JPG, PNG, or WEBP image." });
  }

  try {
    const dataUrl = `data:${mime};base64,${req.file.buffer.toString("base64")}`;
    const completion = await groq.chat.completions.create({
      model: process.env.GROQ_VISION_MODEL || "meta-llama/llama-4-scout-17b-16e-instruct",
      messages: [{
        role: "user",
        content: [
          { type: "text", text: String(req.body.prompt || "Describe this image and answer carefully.") },
          { type: "image_url", image_url: { url: dataUrl } }
        ]
      }],
      max_tokens: 1200
    });
    res.json({ answer: completion.choices?.[0]?.message?.content ?? "" });
  } catch (error) {
    res.status(502).json({ error: "Image analysis failed. Check the configured vision model." });
  }
});

app.post("/api/audio/transcribe", requireGroq, upload.single("audio"), async (req, res) => {
  if (!req.file) return res.status(400).json({ error: "Please attach an audio recording." });
  try {
    const transcription = await groq.audio.transcriptions.create({
      file: new File([req.file.buffer], req.file.originalname || "recording.webm", { type: req.file.mimetype }),
      model: process.env.GROQ_AUDIO_MODEL || "whisper-large-v3-turbo",
      response_format: "json"
    });
    res.json({ text: transcription.text ?? "" });
  } catch (error) {
    res.status(502).json({ error: "Audio transcription failed." });
  }
});

// Development-only demo. Replace with authenticated, persistent ledger before launch.
app.get("/api/credits/:userId", (req, res) => {
  const userId = String(req.params.userId).slice(0, 80);
  if (!demoCredits.has(userId)) demoCredits.set(userId, { credits: 100, plan: "FREE" });
  res.json(demoCredits.get(userId));
});

export default app;

// Run a local HTTP server outside Vercel; Vercel imports the Express app as a function.
if (process.env.VERCEL !== "1") {
  const port = Number(process.env.PORT || 3000);
  app.listen(port, () => console.log(`NOVA AI API listening on ${port}`));
}

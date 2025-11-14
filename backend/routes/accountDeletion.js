import express from "express";
import crypto from "crypto";

const router = express.Router();
const VERIFY_TOKEN = process.env.EBAY_DELETION_VERIFICATION_TOKEN || "TEST_TOKEN";

router.get("/callback", (req, res) => {
  const challenge = req.query.challenge_code || req.query.challenge;
  if (!challenge) {
    return res.status(400).json({ error: "Missing challenge_code" });
  }
  const responseToken = crypto
    .createHash("sha256")
    .update(challenge + VERIFY_TOKEN)
    .digest("hex");

  res.json({ challengeResponse: responseToken });
});

router.post("/callback", (req, res) => {
  res.json({ ok: true });
});

export default router;

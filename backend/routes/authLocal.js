import express from "express";
import jwt from "jsonwebtoken";
import { findUser, verifyPassword } from "../userStore.js";

const router = express.Router();
const JWT_SECRET = process.env.JWT_SECRET || "jwt_secret_change_me";

router.post("/login", (req, res) => {
  const { username, password } = req.body;
  const user = findUser(username);
  if (!user || !verifyPassword(user, password)) {
    return res.status(401).json({ ok: false, error: "Invalid credentials" });
  }

  const token = jwt.sign(
    { username: user.username, role: user.role },
    JWT_SECRET,
    { expiresIn: "8h" }
  );

  res.json({ ok: true, token, role: user.role });
});

export default router;

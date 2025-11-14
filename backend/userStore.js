import fs from "fs";
import path from "path";
import bcrypt from "bcryptjs";
import crypto from "crypto";

const __dirname = path.dirname(new URL(import.meta.url).pathname);
const USER_FILE = path.join(__dirname, "users.json.enc");
const ENC_KEY = process.env.USERSTORE_KEY || "default_32_byte_key_change_me";
const IV_LENGTH = 16;

function encryptData(data) {
  const iv = crypto.randomBytes(IV_LENGTH);
  const cipher = crypto.createCipheriv(
    "aes-256-gcm",
    Buffer.from(ENC_KEY.padEnd(32, "_").slice(0, 32)),
    iv
  );
  let encrypted = cipher.update(JSON.stringify(data), "utf8", "base64");
  encrypted += cipher.final("base64");
  const tag = cipher.getAuthTag().toString("base64");
  return JSON.stringify({ iv: iv.toString("base64"), tag, data: encrypted });
}

function decryptData(payload) {
  const obj = JSON.parse(payload);
  const decipher = crypto.createDecipheriv(
    "aes-256-gcm",
    Buffer.from(ENC_KEY.padEnd(32, "_").slice(0, 32)),
    Buffer.from(obj.iv, "base64")
  );
  decipher.setAuthTag(Buffer.from(obj.tag, "base64"));
  let decrypted = decipher.update(obj.data, "base64", "utf8");
  decrypted += decipher.final("utf8");
  return JSON.parse(decrypted);
}

function saveUsers(users) {
  const enc = encryptData(users);
  fs.writeFileSync(USER_FILE, enc, "utf8");
}

function loadUsers() {
  if (!fs.existsSync(USER_FILE)) {
    const defaults = [
      { username: "admin", passwordHash: bcrypt.hashSync("admin123", 10), role: "ADMIN" },
      { username: "user",  passwordHash: bcrypt.hashSync("user123", 10),  role: "USER" }
    ];
    saveUsers(defaults);
    return defaults;
  }
  const enc = fs.readFileSync(USER_FILE, "utf8");
  return decryptData(enc);
}

export function findUser(username) {
  return loadUsers().find(u => u.username === username);
}

export function verifyPassword(user, password) {
  return bcrypt.compareSync(password, user.passwordHash);
}

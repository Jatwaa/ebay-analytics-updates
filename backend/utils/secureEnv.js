import fs from "fs";
import CryptoJS from "crypto-js";
import dotenv from "dotenv";
import path from "path";

const ENV_PATH = path.resolve("./backend/.env");
const ENCRYPTED_PATH = path.resolve("./backend/.env.enc");

/**
 * Encrypt .env using a passphrase
 */
export function encryptEnv(passphrase) {
  const envData = fs.readFileSync(ENV_PATH, "utf-8");
  const ciphertext = CryptoJS.AES.encrypt(envData, passphrase).toString();
  fs.writeFileSync(ENCRYPTED_PATH, ciphertext);
  console.log("🔐 .env encrypted → .env.enc");
}

/**
 * Decrypt .env.enc at runtime and load into process.env
 */
export function decryptEnv(passphrase) {
  const ciphertext = fs.readFileSync(ENCRYPTED_PATH, "utf-8");
  const bytes = CryptoJS.AES.decrypt(ciphertext, passphrase);
  const decrypted = bytes.toString(CryptoJS.enc.Utf8);
  const parsed = dotenv.parse(decrypted);
  for (const [k, v] of Object.entries(parsed)) process.env[k] = v;
  console.log("✅ Decrypted .env.enc and loaded into environment.");
}

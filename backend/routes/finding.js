import express from "express";
import axios from "axios";
import fs from "fs";
import path from "path";

const router = express.Router();
const __dirname = path.dirname(new URL(import.meta.url).pathname);
const configPath = path.join(__dirname, "../config.json");

function getEnv() {
  try {
    const cfg = JSON.parse(fs.readFileSync(configPath, "utf-8"));
    return (cfg.environment || "PRODUCTION").toUpperCase();
  } catch {
    return "PRODUCTION";
  }
}

function getEndpoint(env) {
  return env === "SANDBOX"
    ? "https://svcs.sandbox.ebay.com/services/search/FindingService/v1"
    : "https://svcs.ebay.com/services/search/FindingService/v1";
}

router.get("/search", async (req, res) => {
  const q = req.query.q || "";
  if (!q.trim()) {
    return res.status(400).json({ ok: false, error: "Missing query." });
  }

  const env = getEnv();
  const appId = process.env.EBAY_APP_ID;
  if (!appId) {
    return res.status(500).json({ ok: false, error: "Missing EBAY_APP_ID" });
  }

  try {
    const endpoint = getEndpoint(env);
    const response = await axios.post(
      endpoint,
      {
        findItemsByKeywordsRequest: {
          keywords: q,
          paginationInput: { entriesPerPage: 10 }
        }
      },
      {
        headers: {
          "X-EBAY-SOA-SECURITY-APPNAME": appId,
          "X-EBAY-SOA-OPERATION-NAME": "findItemsByKeywords",
          "X-EBAY-SOA-SERVICE-VERSION": "1.13.0",
          "X-EBAY-SOA-REQUEST-DATA-FORMAT": "JSON",
          "Content-Type": "application/json"
        }
      }
    );

    const outer = response.data?.findItemsByKeywordsResponse?.[0];
    const items = outer?.searchResult?.[0]?.item || [];

    res.json({
      ok: true,
      environment: env,
      count: items.length,
      items: items.map(i => ({
        title: i.title?.[0] || "",
        price: i.sellingStatus?.[0]?.currentPrice?.[0]?.__value__ || null,
        currency: i.sellingStatus?.[0]?.currentPrice?.[0]?.["@currencyId"] || null,
        viewItemURL: i.viewItemURL?.[0] || ""
      }))
    });
  } catch (err) {
    res.status(500).json({
      ok: false,
      error: "Finding API error",
      raw: err.response?.data || err.message
    });
  }
});

export default router;

import axios from 'axios';
let cached = { token: null, expiresAt: 0 };
export async function getAppToken({ clientId, clientSecret, env }) {
  const now = Math.floor(Date.now() / 1000);
  if (cached.token && now < cached.expiresAt - 60) return cached.token;
  const base = env?.toUpperCase() === 'SANDBOX' ? 'https://api.sandbox.ebay.com' : 'https://api.ebay.com';
  const url = `${base}/identity/v1/oauth2/token`;
  const params = new URLSearchParams();
  params.append('grant_type', 'client_credentials');
  params.append('scope', 'https://api.ebay.com/oauth/api_scope');
  const basic = Buffer.from(`${clientId}:${clientSecret}`).toString('base64');
  const res = await axios.post(url, params, {
    headers: { 'Authorization': `Basic ${basic}`, 'Content-Type': 'application/x-www-form-urlencoded' },
    timeout: 20000
  });
  cached.token = res.data.access_token;
  cached.expiresAt = Math.floor(Date.now() / 1000) + (res.data.expires_in || 7200);
  return cached.token;
}

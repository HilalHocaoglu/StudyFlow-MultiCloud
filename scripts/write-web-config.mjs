import { writeFile } from "node:fs/promises";

const required = [
  "STUDYFLOW_TENANT_ID",
  "STUDYFLOW_SPA_CLIENT_ID",
  "STUDYFLOW_API_SCOPE",
  "STUDYFLOW_API_BASE_URL",
  "STUDYFLOW_GA4_MEASUREMENT_ID"
];

const missing = required.filter((name) => !process.env[name]);
if (missing.length) throw new Error(`Missing public app configuration: ${missing.join(", ")}`);

const config = {
  tenantId: process.env.STUDYFLOW_TENANT_ID,
  clientId: process.env.STUDYFLOW_SPA_CLIENT_ID,
  apiScope: process.env.STUDYFLOW_API_SCOPE,
  apiBaseUrl: process.env.STUDYFLOW_API_BASE_URL,
  measurementId: process.env.STUDYFLOW_GA4_MEASUREMENT_ID
};

await writeFile(
  new URL("../app/web/public/config.js", import.meta.url),
  `window.STUDYFLOW_CONFIG = ${JSON.stringify(config)};\n`,
  { mode: 0o600 }
);

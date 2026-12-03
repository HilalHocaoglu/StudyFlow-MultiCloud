import { writeFile } from "node:fs/promises";

const {
  STUDYFLOW_TENANT_ID: tenantId,
  STUDYFLOW_CLIENT_ID: clientId,
  STUDYFLOW_API_SCOPE: apiScope,
  STUDYFLOW_API_BASE_URL: apiBaseUrl,
  STUDYFLOW_GA4_MEASUREMENT_ID: measurementId = ""
} = process.env;

for (const [name, value] of Object.entries({ tenantId, clientId, apiScope, apiBaseUrl })) {
  if (!value || value.includes("replace-at-deploy")) throw new Error(`Missing public deployment value: ${name}`);
}
if (!/^https:\/\//.test(apiBaseUrl)) throw new Error("API base URL must use HTTPS.");
if (measurementId && !/^G-[A-Z0-9]+$/.test(measurementId)) throw new Error("GA4 measurement ID is invalid.");

const config = { tenantId, clientId, apiScope, apiBaseUrl, measurementId };
const contents = `// Generated from Terraform outputs. All values here are public SPA configuration.\nwindow.STUDYFLOW_CONFIG = Object.freeze(${JSON.stringify(config)});\n`;
await writeFile(new URL("../public/config.js", import.meta.url), contents, { mode: 0o644 });

import {
  BrowserCacheLocation,
  PublicClientApplication
} from "@azure/msal-browser";

const config = window.STUDYFLOW_CONFIG ?? {};
const configured = Boolean(config.tenantId && config.clientId && config.apiScope
  && config.tenantId !== "replace-at-deploy" && config.clientId !== "replace-at-deploy");
const redirectUri = `${window.location.origin}/`;

const msalApp = configured
  ? new PublicClientApplication({
      auth: {
        clientId: config.clientId,
        authority: `https://login.microsoftonline.com/${config.tenantId}`,
        redirectUri,
        postLogoutRedirectUri: redirectUri
      },
      cache: { cacheLocation: BrowserCacheLocation.SessionStorage }
    })
  : null;

export async function initializeAuth() {
  if (!msalApp) return { configured: false, account: null };
  await msalApp.initialize();
  const result = await msalApp.handleRedirectPromise();
  const account = result?.account ?? msalApp.getActiveAccount() ?? msalApp.getAllAccounts()[0] ?? null;
  if (account) msalApp.setActiveAccount(account);
  return { configured: true, account };
}

export async function signIn() {
  if (!msalApp) throw new Error("Microsoft Entra yapılandırması dağıtımda henüz eklenmemiş.");
  await msalApp.loginRedirect({ scopes: ["openid", "profile", config.apiScope] });
}

export async function signOut() {
  const account = msalApp?.getActiveAccount();
  if (account) await msalApp.logoutRedirect({ account, postLogoutRedirectUri: redirectUri });
}

function shouldUseRedirectAfterSilentFailure(error) {
  const code = String(error?.errorCode ?? error?.code ?? "").toLowerCase();
  const message = String(error?.message ?? "").toLowerCase();
  const timeoutCodes = ["timed_out", "monitor_window_timeout", "monitor_iframe_timeout", "monitor_popup_timeout"];
  return error?.name === "InteractionRequiredAuthError"
    || timeoutCodes.some((timeoutCode) => code === timeoutCode || message.includes(timeoutCode));
}

export async function getAccessToken() {
  if (!msalApp) throw new Error("Microsoft Entra yapılandırması bulunamadı.");
  const account = msalApp.getActiveAccount() ?? msalApp.getAllAccounts()[0];
  if (!account) throw new Error("Önce Microsoft hesabınla giriş yap.");
  try {
    const result = await msalApp.acquireTokenSilent({ account, scopes: [config.apiScope] });
    return result.accessToken;
  } catch (error) {
    if (shouldUseRedirectAfterSilentFailure(error)) {
      // Safari privacy protections can time out MSAL's hidden iframe. Retry interactively.
      await msalApp.acquireTokenRedirect({ account, scopes: [config.apiScope] });
      return "";
    }
    throw error;
  }
}

export function isAuthConfigured() {
  return configured;
}

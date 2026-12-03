const measurementId = window.STUDYFLOW_CONFIG?.measurementId ?? "";
const enabled = /^G-[A-Z0-9]+$/.test(measurementId);

if (enabled) {
  window.dataLayer = window.dataLayer || [];
  window.gtag = function gtag() { window.dataLayer.push(arguments); };
  window.gtag("js", new Date());
  window.gtag("config", measurementId, { send_page_view: true });
  const script = document.createElement("script");
  script.async = true;
  script.src = `https://www.googletagmanager.com/gtag/js?id=${encodeURIComponent(measurementId)}`;
  document.head.append(script);
}

export function track(name, parameters = {}) {
  if (enabled) window.gtag("event", name, parameters);
}

export function getClientId() {
  if (!enabled) return Promise.resolve(crypto.randomUUID());
  return new Promise((resolve) => {
    let finished = false;
    const fallback = () => {
      if (!finished) {
        finished = true;
        resolve(crypto.randomUUID());
      }
    };
    window.gtag("get", measurementId, "client_id", (value) => {
      if (!finished) {
        finished = true;
        resolve(value || crypto.randomUUID());
      }
    });
    window.setTimeout(fallback, 800);
  });
}

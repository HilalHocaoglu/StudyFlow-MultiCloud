import { getAccessToken } from "./auth.js";

const API_BASE = window.STUDYFLOW_CONFIG?.apiBaseUrl?.replace(/\/$/, "");

async function request(path, { method = "GET", body, token } = {}) {
  if (!API_BASE || API_BASE === "replace-at-deploy") {
    throw new Error("API adresi dağıtım yapılandırmasında bulunamadı.");
  }
  const accessToken = token ?? await getAccessToken();
  if (!accessToken) throw new Error("Oturum yenilemesi başlatıldı; Microsoft girişi tamamlanınca işlemi yeniden dene.");
  const response = await fetch(`${API_BASE}${path}`, {
    method,
    headers: {
      Authorization: `Bearer ${accessToken}`,
      ...(body ? { "Content-Type": "application/json" } : {})
    },
    ...(body ? { body: JSON.stringify(body) } : {})
  });
  const payload = response.status === 204 ? null : await response.json().catch(() => ({}));
  if (!response.ok) throw new Error(payload?.message ?? `API isteği başarısız (${response.status}).`);
  return payload;
}

export const listTasks = () => request("/tasks");
export const createTask = (task) => request("/tasks", { method: "POST", body: task });
export const updateTask = (taskId, changes) => request(`/tasks/${encodeURIComponent(taskId)}`, { method: "PATCH", body: changes });
export const deleteTask = (taskId) => request(`/tasks/${encodeURIComponent(taskId)}`, { method: "DELETE" });
export const requestUpload = (taskId, file, clientId) => request(`/tasks/${encodeURIComponent(taskId)}/upload`, {
  method: "POST",
  body: { fileName: file.name, contentType: file.type, size: file.size, clientId }
});

export async function uploadFile(upload, file) {
  const form = new FormData();
  for (const [key, value] of Object.entries(upload.fields)) form.append(key, value);
  form.append("file", file);
  const response = await fetch(upload.url, { method: "POST", body: form });
  if (!response.ok) throw new Error("Dosya özel depoya yüklenemedi.");
}

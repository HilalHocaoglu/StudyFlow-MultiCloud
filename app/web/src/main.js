import { initializeAuth, isAuthConfigured, signIn, signOut } from "./auth.js";
import { createTask, deleteTask, listTasks, requestUpload, updateTask, uploadFile } from "./api.js";
import { getClientId, track } from "./analytics.js";
import "./styles.css";

const app = document.querySelector("#app");
const state = { account: null, tasks: [], filter: "all", busy: false, notice: "", deletePending: null };

function escapeHtml(value = "") {
  return String(value).replace(/[&<>"']/g, (character) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[character]);
}

function formatDate(value) {
  if (!value) return "Tarih yok";
  return new Intl.DateTimeFormat("tr-TR", { day: "numeric", month: "short" }).format(new Date(`${value}T12:00:00`));
}

function render() {
  const completed = state.tasks.filter((task) => task.completed).length;
  const visible = state.tasks.filter((task) => state.filter === "all" || (state.filter === "done") === task.completed);
  app.innerHTML = `
    <div class="page-shell">
      <header class="topbar">
        <a class="brand" href="#" aria-label="StudyFlow ana sayfa"><span class="brand-mark">S</span><span>studyflow<span class="brand-dot">.</span></span></a>
        <div class="topbar-right">
          <span class="secure-label"><span class="secure-dot"></span>Özel çalışma alanın</span>
          ${state.account ? `<div class="profile"><span class="avatar">${escapeHtml((state.account.name ?? "S").slice(0, 1).toUpperCase())}</span><span class="profile-name">${escapeHtml(state.account.name ?? state.account.username)}</span><button class="link-button" data-action="logout">Çıkış</button></div>` : `<button class="button button-dark button-small" data-action="login" ${!isAuthConfigured() ? "disabled" : ""}>Microsoft ile giriş</button>`}
        </div>
      </header>
      <main>
        <section class="hero">
          <div class="hero-copy">
            <p class="eyebrow"><span class="eyebrow-line"></span>DAHA SAKİN BİR DÖNEM</p>
            <h1>Bugün küçük bir adım,<br /><em>yarın büyük ilerleme.</em></h1>
            <p class="hero-subtitle">Derslerini planla, notlarını görevlere ekle ve odağını koru.</p>
            ${!state.account ? `<button class="button button-dark" data-action="login" ${!isAuthConfigured() ? "disabled" : ""}>${isAuthConfigured() ? "Microsoft hesabınla başla" : "Dağıtım yapılandırması bekleniyor"}<span aria-hidden="true">↗</span></button>` : `<div class="welcome-chip"><span class="welcome-spark">✦</span> Tekrar hoş geldin, ${escapeHtml((state.account.name ?? "").split(" ")[0] || "öğrenci")}</div>`}
          </div>
          <div class="hero-illustration" aria-hidden="true">
            <div class="sun-glow"></div><div class="orbit orbit-one"></div><div class="orbit orbit-two"></div>
            <div class="book-card"><div class="book-ribbon"></div><span class="book-title">odak<br />zamanı</span><span class="book-mark">✳</span></div>
            <span class="float-note note-one">✦</span><span class="float-note note-two">✧</span><span class="float-note note-three">·</span>
            <div class="mini-card"><span class="mini-check">✓</span><span>Planına devam et</span></div>
          </div>
        </section>
        <section class="workspace" aria-labelledby="tasks-title">
          <div class="section-heading"><div><p class="eyebrow eyebrow-muted">ÇALIŞMA MASAN</p><h2 id="tasks-title">Görevlerin</h2></div><div class="progress-summary"><span class="progress-ring">${completed}<small>/${state.tasks.length}</small></span><span><strong>${state.tasks.length ? Math.round(completed / state.tasks.length * 100) : 0}%</strong><small>tamamlandı</small></span></div></div>
          ${state.notice ? `<div class="notice" role="status">${escapeHtml(state.notice)}</div>` : ""}
          ${state.account ? `<form class="task-form" id="task-form"><label class="sr-only" for="task-title">Yeni görev</label><span class="plus-icon">＋</span><input id="task-title" name="title" maxlength="100" placeholder="Yeni görev ekle…" required /><label class="date-control"><span>Son tarih</span><input name="dueDate" type="date" aria-label="Son tarih" /></label><button class="button button-accent" type="submit" ${state.busy ? "disabled" : ""}>Ekle <span aria-hidden="true">↗</span></button></form>` : `<div class="sign-in-callout"><span class="callout-icon">✳</span><span>Görevlerini görmek ve kaydetmek için Microsoft hesabınla giriş yap.</span></div>`}
          <div class="task-toolbar"><div class="filters" role="tablist" aria-label="Görev filtresi"><button class="filter ${state.filter === "all" ? "active" : ""}" data-filter="all">Tümü <span>${state.tasks.length}</span></button><button class="filter ${state.filter === "open" ? "active" : ""}" data-filter="open">Devam eden</button><button class="filter ${state.filter === "done" ? "active" : ""}" data-filter="done">Tamamlanan <span>${completed}</span></button></div><span class="storage-note"><span class="lock-icon">⌑</span> Dosyalar özel bulut alanında saklanır</span></div>
          <div class="task-list">${visible.length ? visible.map(renderTask).join("") : `<div class="empty-state"><span class="empty-icon">☼</span><h3>${state.account ? (state.tasks.length ? "Bu görünümde görev yok" : "Burada yer açıldı.") : "Planın seni bekliyor."}</h3><p>${state.account ? (state.tasks.length ? "Diğer filtreleri kontrol et veya yeni bir görev ekle." : "İlk küçük adımını eklediğinde burası dolmaya başlayacak.") : "Giriş yaptıktan sonra görevlerin burada görünecek."}</p></div>`}</div>
        </section>
      </main>
      <footer><span>StudyFlow</span><span>Odaklan, tamamla, ilerle.</span></footer>
    </div>`;
}

function renderTask(task) {
  const title = escapeHtml(task.title);
  const taskId = escapeHtml(task.id);
  const due = formatDate(task.dueDate);
  return `<article class="task-card ${task.completed ? "is-complete" : ""}">
    <button class="task-check ${task.completed ? "checked" : ""}" data-action="toggle" data-task="${taskId}" aria-label="${task.completed ? "Görevi yeniden aç" : "Görevi tamamla"}">${task.completed ? "✓" : ""}</button>
    <div class="task-content"><div class="task-title-row"><h3>${title}</h3><span class="task-date ${task.dueDate ? "" : "date-empty"}"><span>◷</span>${escapeHtml(due)}</span></div>
      ${task.noteName ? `<div class="note-attachment"><span>▤</span><span>${escapeHtml(task.noteName)}</span><span class="processed-badge">eklendi</span></div>` : `<div class="task-hint">Çalışma notu ekle</div>`}
    </div>
    <div class="task-actions"><input class="file-input" type="file" data-file-for="${taskId}" accept=".pdf,.txt,.png,.jpg,.jpeg,application/pdf,text/plain,image/png,image/jpeg" hidden /><button class="icon-button" data-action="upload" data-task="${taskId}" aria-label="Not dosyası ekle" title="Not dosyası ekle">＋<span>Not ekle</span></button>${state.deletePending === task.id ? `<span class="delete-confirm" role="group" aria-label="Görevi silme onayı"><span>Silinsin mi?</span><button class="delete-confirm-button" data-action="confirm-delete" data-task="${taskId}">Sil</button><button class="delete-cancel-button" data-action="cancel-delete" data-task="${taskId}">İptal</button></span>` : `<button class="icon-button delete-button" data-action="delete" data-task="${taskId}" aria-label="Görevi sil" title="Görevi sil">×</button>`}</div>
  </article>`;
}

async function refreshTasks() {
  if (!state.account) return;
  const result = await listTasks();
  state.tasks = result?.tasks ?? [];
  render();
}

function notify(message) {
  state.notice = message;
  render();
  window.setTimeout(() => { if (state.notice === message) { state.notice = ""; render(); } }, 4500);
}

app.addEventListener("click", async (event) => {
  const button = event.target.closest("button");
  if (!button) return;
  try {
    if (button.dataset.filter) {
      state.filter = button.dataset.filter;
      render();
    } else if (button.dataset.action === "login") {
      await signIn();
    } else if (button.dataset.action === "logout") {
      await signOut();
    } else if (button.dataset.action === "upload") {
      app.querySelector(`[data-file-for="${CSS.escape(button.dataset.task)}"]`)?.click();
    } else if (button.dataset.action === "toggle") {
      const task = state.tasks.find((item) => item.id === button.dataset.task);
      if (!task) return;
      await updateTask(task.id, { completed: !task.completed });
      await refreshTasks();
      track(task.completed ? "task_reopened" : "task_completed");
    } else if (button.dataset.action === "delete") {
      state.deletePending = button.dataset.task;
      render();
    } else if (button.dataset.action === "cancel-delete") {
      state.deletePending = null;
      render();
    } else if (button.dataset.action === "confirm-delete") {
      const task = state.tasks.find((item) => item.id === button.dataset.task);
      if (!task) return;
      state.deletePending = null;
      await deleteTask(task.id);
      await refreshTasks();
    }
  } catch (error) {
    notify(error.message || "İşlem tamamlanamadı.");
  }
});

app.addEventListener("submit", async (event) => {
  if (event.target.id !== "task-form") return;
  event.preventDefault();
  const form = new FormData(event.target);
  const title = String(form.get("title") ?? "").trim();
  if (!title) return;
  state.busy = true;
  render();
  try {
    await createTask({ title, dueDate: form.get("dueDate") || null });
    track("task_created", { task_category: "study" });
    state.notice = "Görev planına eklendi.";
    await refreshTasks();
    notify("Görev planına eklendi.");
  } catch (error) {
    notify(error.message || "Görev eklenemedi.");
  } finally {
    state.busy = false;
    render();
  }
});

app.addEventListener("change", async (event) => {
  const input = event.target.closest("input[type=file]");
  if (!input?.files?.[0]) return;
  const file = input.files[0];
  const taskId = input.dataset.fileFor;
  input.value = "";
  try {
    notify("Dosya için güvenli yükleme hazırlanıyor…");
    const clientId = await getClientId();
    const { upload } = await requestUpload(taskId, file, clientId);
    await uploadFile(upload, file);
    track("note_uploaded", { file_extension: file.name.split(".").pop().slice(0, 12) });
    notify("Not yüklendi. İşleme tamamlanınca görev kartında görünecek.");
    window.setTimeout(() => refreshTasks().catch(() => {}), 1800);
  } catch (error) {
    notify(error.message || "Not yüklenemedi.");
  }
});

async function start() {
  render();
  try {
    const auth = await initializeAuth();
    state.account = auth.account;
    render();
    if (state.account) await refreshTasks();
  } catch (error) {
    notify(error.message || "Giriş başlatılamadı.");
  }
}

start();

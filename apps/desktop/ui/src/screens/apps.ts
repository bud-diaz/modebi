import { api } from "../api";

export function renderApps(root: HTMLElement) {
  const container = document.createElement("div");
  container.innerHTML = `<h1>Apps</h1><div id="apps-grid">Loading…</div>`;
  root.appendChild(container);
  const grid = container.querySelector<HTMLDivElement>("#apps-grid")!;

  (async () => {
    const profiles = await api.listProfiles();
    if (profiles.length === 0) {
      grid.textContent = "Pair a machine first.";
      return;
    }
    const profileId = profiles[0].id;
    try {
      const apps = await api.listApps(profileId);
      grid.innerHTML = apps.length
        ? apps
            .map(
              (app) => `
            <div class="app-tile">
              <span>${escapeHtml(app.name)}</span>
              <button data-launch="${escapeHtml(app.id)}" ${app.launchable ? "" : "disabled"}>Launch</button>
            </div>`
            )
            .join("")
        : "<p>No apps found.</p>";
      grid.querySelectorAll<HTMLButtonElement>("button[data-launch]").forEach((button) => {
        button.addEventListener("click", () => api.launchApp(profileId, button.dataset.launch!));
      });
    } catch (err) {
      grid.textContent = `Failed to load apps: ${err}`;
    }
  })();
}

function escapeHtml(value: string): string {
  return value.replace(/[&<>"']/g, (ch) =>
    ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[ch] ?? ch
  );
}

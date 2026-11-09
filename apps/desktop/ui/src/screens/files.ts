import { api } from "../api";

export function renderFiles(root: HTMLElement) {
  const container = document.createElement("div");
  container.innerHTML = `
    <h1>Files</h1>
    <div id="listing">Loading…</div>
    <pre id="preview"></pre>
  `;
  root.appendChild(container);
  const listing = container.querySelector<HTMLDivElement>("#listing")!;
  const preview = container.querySelector<HTMLPreElement>("#preview")!;

  (async () => {
    const profiles = await api.listProfiles();
    if (profiles.length === 0) {
      listing.textContent = "Pair a machine first.";
      return;
    }
    const profileId = profiles[0].id;

    async function load(path?: string) {
      try {
        const result = await api.listFiles(profileId, path);
        listing.innerHTML = `
          <p>${escapeHtml(result.path)}</p>
          <ul>
            ${result.entries
              .map(
                (entry) =>
                  `<li data-kind="${entry.kind}" data-path="${escapeHtml(entry.path)}">${escapeHtml(entry.name)}</li>`
              )
              .join("")}
          </ul>
        `;
        listing.querySelectorAll<HTMLLIElement>("li").forEach((item) => {
          item.addEventListener("click", async () => {
            const path = item.dataset.path!;
            if (item.dataset.kind === "directory") {
              await load(path);
            } else {
              const file = await api.readFile(profileId, path);
              preview.textContent = file.content;
            }
          });
        });
      } catch (err) {
        listing.textContent = `Failed to list files: ${err}`;
      }
    }

    await load();
  })();
}

function escapeHtml(value: string): string {
  return value.replace(/[&<>"']/g, (ch) =>
    ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[ch] ?? ch
  );
}

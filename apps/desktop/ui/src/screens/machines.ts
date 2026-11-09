import { api, type HostProfile } from "../api";

export function renderMachines(root: HTMLElement) {
  const container = document.createElement("div");
  container.innerHTML = `
    <h1>Machines</h1>
    <div id="profile-list">Loading…</div>
    <h2>Add a machine</h2>
    <form id="add-profile">
      <input name="displayName" placeholder="Name (e.g. potna)" required />
      <input name="host" placeholder="Host (e.g. potna.local)" required />
      <button type="submit">Save</button>
    </form>
    <h2>Pair</h2>
    <form id="pair-form">
      <select name="profileId" id="pair-profile"></select>
      <input name="code" placeholder="Pairing code" required />
      <button type="submit">Pair</button>
    </form>
    <pre id="pair-result"></pre>
  `;
  root.appendChild(container);

  const list = container.querySelector<HTMLDivElement>("#profile-list")!;
  const pairSelect = container.querySelector<HTMLSelectElement>("#pair-profile")!;

  async function refresh() {
    const profiles = await api.listProfiles();
    list.innerHTML = profiles.length
      ? profiles
          .map(
            (p) =>
              `<div class="profile"><strong>${escapeHtml(p.displayName)}</strong> — ${escapeHtml(p.host)}
                <button data-delete="${p.id}">Delete</button></div>`
          )
          .join("")
      : "<p>No machines yet.</p>";
    pairSelect.innerHTML = profiles
      .map((p) => `<option value="${p.id}">${escapeHtml(p.displayName)}</option>`)
      .join("");

    list.querySelectorAll<HTMLButtonElement>("button[data-delete]").forEach((button) => {
      button.addEventListener("click", async () => {
        await api.deleteProfile(button.dataset.delete!);
        await refresh();
      });
    });
  }

  container.querySelector<HTMLFormElement>("#add-profile")!.addEventListener("submit", async (event) => {
    event.preventDefault();
    const form = event.target as HTMLFormElement;
    const data = new FormData(form);
    const profile: HostProfile = {
      id: crypto.randomUUID(),
      displayName: String(data.get("displayName")),
      host: String(data.get("host")),
      rdpPort: 3389,
      username: "",
      security: "automatic",
    };
    await api.saveProfile(profile);
    form.reset();
    await refresh();
  });

  container.querySelector<HTMLFormElement>("#pair-form")!.addEventListener("submit", async (event) => {
    event.preventDefault();
    const form = event.target as HTMLFormElement;
    const data = new FormData(form);
    const resultEl = container.querySelector<HTMLPreElement>("#pair-result")!;
    try {
      const response = await api.pair(String(data.get("profileId")), String(data.get("code")));
      resultEl.textContent = `Paired. Desktop server: ${response.desktopServer ? "yes" : "no"}`;
    } catch (err) {
      resultEl.textContent = `Pairing failed: ${err}`;
    }
  });

  refresh();
}

function escapeHtml(value: string): string {
  return value.replace(/[&<>"']/g, (ch) =>
    ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[ch] ?? ch
  );
}

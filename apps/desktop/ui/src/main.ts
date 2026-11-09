import { renderMachines } from "./screens/machines";
import { renderApps } from "./screens/apps";
import { renderFiles } from "./screens/files";

type Route = "machines" | "apps" | "files" | "terminal";

const routes: Record<Route, (el: HTMLElement) => void> = {
  machines: renderMachines,
  apps: renderApps,
  files: renderFiles,
  terminal: (el) => {
    el.textContent = "Terminal (Phase B)";
  },
};

function currentRoute(): Route {
  const hash = window.location.hash.replace("#", "") as Route;
  return hash in routes ? hash : "machines";
}

function render() {
  const screen = document.getElementById("screen");
  if (!screen) return;
  screen.innerHTML = "";
  routes[currentRoute()](screen);
}

document.querySelectorAll<HTMLButtonElement>("#nav button").forEach((button) => {
  button.addEventListener("click", () => {
    window.location.hash = button.dataset.route ?? "machines";
  });
});

window.addEventListener("hashchange", render);
render();

import { renderMachines } from "./screens/machines";
import { renderApps } from "./screens/apps";
import { renderFiles } from "./screens/files";
import { renderTerminal } from "./screens/terminal";
import { renderDesktop } from "./screens/desktop";

type Cleanup = (() => void) | void;
type Route = "machines" | "apps" | "files" | "terminal" | "desktop";

const routes: Record<Route, (el: HTMLElement) => Cleanup> = {
  machines: renderMachines,
  apps: renderApps,
  files: renderFiles,
  terminal: renderTerminal,
  desktop: renderDesktop,
};

function currentRoute(): Route {
  const hash = window.location.hash.replace("#", "") as Route;
  return hash in routes ? hash : "machines";
}

let cleanupCurrentScreen: Cleanup;

function render() {
  const screen = document.getElementById("screen");
  if (!screen) return;
  cleanupCurrentScreen?.();
  screen.innerHTML = "";
  cleanupCurrentScreen = routes[currentRoute()](screen);
}

document.querySelectorAll<HTMLButtonElement>("#nav button").forEach((button) => {
  button.addEventListener("click", () => {
    window.location.hash = button.dataset.route ?? "machines";
  });
});

window.addEventListener("hashchange", render);
render();

// No GNOME imports: the matching policy can be unit-tested outside Shell.
const DOCK_ACTOR_NAME = 'dashtodockContainer';
const REQUEST_TTL_MS = 5000;

export function dockLaunchSource(source) {
    let icon = null;
    let inUbuntuDock = false;
    for (let actor = source; actor; actor = actor.get_parent?.()) {
        if (actor.get_name?.() === DOCK_ACTOR_NAME)
            inUbuntuDock = true;
        if (!icon && Number.isInteger(actor.monitorIndex) && actor.app?.get_id)
            icon = actor;
    }
    const appId = icon?.app?.get_id?.();
    if (!inUbuntuDock || !appId || !Number.isInteger(icon.monitorIndex))
        return null;
    return {appId, monitorIndex: icon.monitorIndex};
}

export class PlacementRequests {
    #pending = new Map();

    record(source, phoneIndex, monitorCount, now) {
        if (!source?.appId || monitorCount !== 2 ||
            phoneIndex < 0 || phoneIndex >= monitorCount ||
            !Number.isInteger(source.monitorIndex) ||
            source.monitorIndex < 0 || source.monitorIndex >= monitorCount)
            return;

        const existing = this.#pending.get(source.appId);
        if (existing && now - existing.when <= REQUEST_TTL_MS) {
            // Two taps could produce two windows, and no launch id identifies them.
            // Do not guess which window belongs to which dock.
            this.#pending.set(source.appId, {ambiguous: true, when: now});
            return;
        }
        this.#pending.set(source.appId, {
            monitorIndex: source.monitorIndex,
            phoneIndex,
            when: now,
        });
    }

    consume(appId, now, phoneIndex = null) {
        const request = this.#pending.get(appId);
        if (!request)
            return null;
        this.#pending.delete(appId);
        if (request.ambiguous || now - request.when > REQUEST_TTL_MS ||
            now < request.when ||
            (phoneIndex !== null && request.phoneIndex !== phoneIndex))
            return null;
        return request.monitorIndex;
    }

    clear() {
        this.#pending.clear();
    }
}

// Returns true only when GNOME was actually asked to correct a misplacement.
export function placeWindow(requests, window, appId, now, phoneIndex, monitorCount, normalType) {
    if (!appId || monitorCount !== 2 || phoneIndex < 0 ||
        phoneIndex >= monitorCount || window.get_window_type() !== normalType ||
        window.get_transient_for() || window.is_skip_taskbar())
        return false;
    const target = requests.consume(appId, now, phoneIndex);
    if (target === null || target < 0 || target >= monitorCount ||
        window.get_monitor() === target)
        return false;
    window.move_to_monitor(target);
    return true;
}

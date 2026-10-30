// No GNOME imports: the eligibility/placement policy can be unit-tested outside Shell.

// Returns true only when GNOME was actually asked to move the window.
export function placeWindow(window, meta0Index, normalType) {
    if (meta0Index < 0 ||
        window.get_window_type() !== normalType ||
        window.get_transient_for() || window.is_skip_taskbar())
        return false;
    if (window.get_monitor() === meta0Index)
        return false;
    window.move_to_monitor(meta0Index);
    return true;
}

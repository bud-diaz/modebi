Feature: Native Direct-Touch Input

Objective

Implement a touchscreen-native interaction mode for Modebi’s mobile-oriented Ubuntu desktop.

Modebi should translate touchscreen interactions from the iOS client into direct input events on the remote Ubuntu desktop.

The goal is to make the remote desktop behave as though Ubuntu is running on a touchscreen device, rather than being controlled through a traditional remote desktop mouse or trackpad.

This feature should complement Modebi’s mobile-oriented desktop layout.

Core Behavior

1. Absolute Touch Positioning

* A tap anywhere on the iPhone display should interact directly with the corresponding element on the remote desktop.
* Do not implement relative mouse movement or trackpad-style controls.
* Map touchscreen coordinates to the remote desktop’s actual display coordinates.
* Account for viewport scaling, aspect ratio, orientation, safe areas, and display resolution.
* Do not require users to move a cursor before selecting an element.

2. Native Touch Event Injection

Where supported, transmit actual touchscreen events rather than translating every interaction into mouse input.

The Ubuntu environment should recognize:

* Touch down
* Touch movement
* Touch release
* Multiple simultaneous touch points
* Touch cancellation

Preserve touch identifiers throughout each gesture.

Use the appropriate input mechanisms for the active Ubuntu display server (Wayland or X11).

For RDP connections, investigate support for the RDP Multitouch Input Protocol (MS-RDPEI).

If native touchscreen injection is unavailable, provide an explicitly identified compatibility fallback using absolute-position mouse events.

3. Gesture Support

Implement the following interactions:

Single tap

* Select buttons, icons, links, and other interactive elements.

Double tap

* Trigger the target application’s double-tap or double-click behavior.

Long press

* Invoke context menus where supported.

Swipe

* Support native touch scrolling in scrollable interfaces.
* Preserve continuous touch movement for applications that support touch gestures.

Drag and drop

* Allow users to press, hold, and move objects across the desktop.

Pinch to zoom

* Transmit simultaneous touch points to applications that support multitouch zooming.

Multifinger gestures

* Preserve multiple simultaneous touch contacts.
* Allow the remote desktop environment to interpret supported gestures.

Avoid hardcoding mouse-wheel or keyboard shortcuts as substitutes for native gestures unless compatibility mode requires them.

4. Cursor Behavior

In Direct-Touch Mode:

* Hide the traditional mouse cursor by default.
* Do not display a virtual trackpad.
* Do not display an artificial touch pointer.
* Provide optional cursor visibility for debugging and compatibility.
* Preserve standard mouse controls in a separate optional input mode.

5. Keyboard Integration

When the user taps an editable text field:

* Focus the corresponding remote application.
* Allow text entry using the native iOS keyboard.
* Support text insertion, deletion, modifier keys, and common keyboard shortcuts.
* Provide a method to dismiss the keyboard.
* Ensure the remote viewport adjusts appropriately when the keyboard appears.

Keyboard presentation must be coordinated with remote focus state rather than assuming every tap opens the keyboard.

6. Mobile Desktop Integration

Direct-Touch Mode should work with Modebi’s mobile-oriented Ubuntu desktop.

Requirements:

* Accurate coordinate mapping at the configured mobile desktop resolution.
* Support portrait and landscape orientations.
* Respect iPhone safe areas and rounded display corners.
* Maintain correct input positioning after resizing or rotating the display.
* Support touch-friendly application launchers, menus, window controls, and navigation.

7. Input Modes

Provide two selectable modes:

Direct Touch (Default)

* Absolute positioning
* Native touch injection where supported
* Multitouch support
* Hidden cursor
* Tablet-like interaction

Mouse Compatibility

* Traditional mouse emulation
* Relative pointer movement when requested
* Mouse clicks and scrolling
* Available for applications that do not support touch input

8. Architecture

Separate the input implementation into three layers:

iOS Touch Capture

* Capture native iOS touch events.
* Track multiple simultaneous contacts.
* Convert touch locations into normalized viewport coordinates.

Input Transport

* Transmit touch events through the existing remote desktop connection when supported.
* Prefer standardized RDP multitouch extensions.
* Preserve touch identifiers, event ordering, and gesture continuity.
* Avoid introducing unnecessary latency.

Ubuntu Input Injection

* Deliver events to the remote desktop session using supported display-server or RDP input mechanisms.
* Prefer genuine touchscreen events.
* Support fallback mouse injection where necessary.

9. Acceptance Criteria

The feature is complete when:

1. Tapping an Ubuntu application icon launches it without moving a cursor.
2. Tapping buttons activates them at the correct screen coordinates.
3. Swiping a scrollable interface scrolls its content naturally.
4. Dragging a window works without a virtual mouse.
5. Two-finger pinch gestures work in compatible applications.
6. Text fields can be focused and edited using the iOS keyboard.
7. Input coordinates remain accurate after orientation and resolution changes.
8. Users can switch between Direct Touch and Mouse Compatibility modes.
9. Touch interactions remain responsive over typical remote desktop connections.
10. Unsupported native-touch functionality is reported accurately rather than silently presented as supported.

Implementation Instructions

Before implementing:

1. Inspect Modebi’s existing RDP client architecture.
2. Identify the RDP library and determine whether it supports MS-RDPEI.
3. Determine how the Ubuntu host handles remote touchscreen input.
4. Identify whether additional host-side components are necessary.
5. Document technical limitations and compatibility requirements.
6. Propose an implementation plan before modifying the codebase.

Prioritize genuine touchscreen input over simulated mouse behavior.

Design principle: Modebi should make Ubuntu feel like it’s running on the phone, not like the phone is controlling a distant computer.

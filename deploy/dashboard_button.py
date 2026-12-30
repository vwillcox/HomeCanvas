#!/usr/bin/env python3
"""A button that stays above everything, to get back to the dashboard.

Another program with the whole screen, such as an Android app, covers the
kiosk, and the kiosk cannot draw over it. This can: it is a layer-shell
surface, which the compositor keeps above full-screen windows. The kiosk starts
it when it is wanted and ends it when it is not (lib/services/guest_screen.dart).

It decides nothing. A touch prints "dashboard" on its output, and the kiosk
does the rest. It goes when its input closes, so it never outlives the kiosk.

    dashboard_button.py --label Dashboard

Needs GTK 3 and gtk-layer-shell, with their Python bindings:
    Raspberry Pi OS   python3-gi gir1.2-gtk-3.0 gir1.2-gtklayershell-0.1
    Arch              python-gobject gtk3 gtk-layer-shell
"""

import argparse
import sys

import gi

gi.require_version("Gdk", "3.0")
gi.require_version("Gtk", "3.0")
gi.require_version("GtkLayerShell", "0.1")
from gi.repository import Gdk, GLib, Gtk, GtkLayerShell  # noqa: E402

CSS = b"""
window { background: transparent; }
button {
  background: rgba(18, 22, 30, 0.82);
  color: #ffffff;
  border: 1px solid rgba(255, 255, 255, 0.35);
  border-right-width: 0;
  border-radius: 18px 0 0 18px;
  padding: 26px 18px;
  font-size: 19px;
  font-weight: 600;
  box-shadow: none;
  text-shadow: none;
}
button:active { background: rgba(70, 90, 130, 0.95); }
"""


def main():
    args = argparse.ArgumentParser()
    args.add_argument("--label", default="Dashboard")
    label = args.parse_args().label

    style = Gtk.CssProvider()
    style.load_from_data(CSS)
    Gtk.StyleContext.add_provider_for_screen(
        Gdk.Screen.get_default(), style, Gtk.STYLE_PROVIDER_PRIORITY_USER)

    window = Gtk.Window()
    window.set_app_paintable(True)
    visual = window.get_screen().get_rgba_visual()
    if visual:
        window.set_visual(visual)
    GtkLayerShell.init_for_window(window)
    GtkLayerShell.set_namespace(window, "homecanvas-dashboard-button")
    GtkLayerShell.set_layer(window, GtkLayerShell.Layer.OVERLAY)
    # Halfway down the right edge: clear of most apps' own buttons, which keep
    # to the corners, and of lcarsOS's swipe strip on the left.
    GtkLayerShell.set_anchor(window, GtkLayerShell.Edge.RIGHT, True)
    # Over the app rather than beside it, and never holding the keyboard.
    GtkLayerShell.set_exclusive_zone(window, -1)
    GtkLayerShell.set_keyboard_mode(window, GtkLayerShell.KeyboardMode.NONE)

    text = Gtk.Label(label=label)
    text.set_angle(90)
    button = Gtk.Button()
    button.set_can_focus(False)
    button.add(text)
    button.get_accessible().set_name(label)
    button.connect("clicked", lambda _: print("dashboard", flush=True))
    window.add(button)
    window.connect("destroy", Gtk.main_quit)

    def gone(*_):
        Gtk.main_quit()
        return False

    GLib.io_add_watch(sys.stdin.fileno(), GLib.PRIORITY_DEFAULT,
                      GLib.IOCondition.HUP | GLib.IOCondition.ERR, gone)
    window.show_all()
    Gtk.main()


if __name__ == "__main__":
    main()

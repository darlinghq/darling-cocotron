/* Native Wayland and xkbcommon functions used by the Wayland backend.

 Permission is hereby granted, free of charge, to any person obtaining a copy of
 this software and associated documentation files (the "Software"), to deal in
 the Software without restriction, including without limitation the rights to
 use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies
 of the Software, and to permit persons to whom the Software is furnished to do
 so, subject to the following conditions:

 The above copyright notice and this permission notice shall be included in all
 copies or substantial portions of the Software.

 THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
 AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
 LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
 OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
 SOFTWARE. */

#import "WaylandLibrary.h"
#import "WaylandProtocol.h"
#import <CoreGraphics/CGSHostSession.h>
#import <Foundation/NSString.h>
#include <elfcalls.h>
#include <errno.h>
#include <sys/mman.h>
#include <stdio.h>
#include <string.h>
#include <strings.h>
#include <unistd.h>

extern struct elf_calls *_elfcalls;

struct WaylandLibrary WL;

static void *openLibrary(const char *name) {
    void *handle = ELFCALL(_elfcalls, dlopen)(name);
    if (handle == NULL) {
        const char *error = ELFCALL(_elfcalls, dlerror)();
        NSLog(@"Wayland backend: cannot load %s: %s", name,
              error ? error : "unknown error");
    }
    return handle;
}

static bool resolve(void *handle, const char *name, void **slot) {
    void *raw = ELFCALL(_elfcalls, dlsym)(handle, name);
    if (raw == NULL) {
        *slot = NULL;
        NSLog(@"Wayland backend: missing native function %s", name);
        return false;
    }
    *slot = ELFCALLS_SIGN(raw);
    return true;
}

// A string preference of the user's org.darlinghq.AppKit domain, copied into buf. These
// are Darling's own settings for behaviour macOS does not have.
bool WaylandCopyPreference(const char *key, char *buf, size_t size) {
    CFStringRef name = CFStringCreateWithCString(NULL, key, kCFStringEncodingUTF8);
    CFPropertyListRef value = name ? CFPreferencesCopyAppValue(name, CFSTR("org.darlinghq.AppKit"))
                                   : NULL;
    bool found = value != NULL && CFGetTypeID(value) == CFStringGetTypeID() &&
                 CFStringGetCString(value, buf, size, kCFStringEncodingUTF8) && buf[0] != '\0';
    if (value)
        CFRelease(value);
    if (name)
        CFRelease(name);
    return found;
}

// Interprets a backend name: 1 for "wayland", 0 for "x11", -1 for anything else.
static int backendFromName(const char *name) {
    if (strcasecmp(name, "wayland") == 0)
        return 1;
    if (strcasecmp(name, "x11") == 0)
        return 0;
    return -1;
}

bool WaylandBackendSelected(void) {
    // Precedence, strongest first: the environment, the DisplayBackend preference, then
    // detection. An unrecognised value is a configuration error worth surfacing, but
    // guessing beats refusing to start.
    const char *requested = _CGSHostSessionVariable("DARLING_APPKIT_BACKEND");
    if (requested != NULL && *requested != '\0') {
        int choice = backendFromName(requested);
        if (choice >= 0)
            return choice == 1;
        NSLog(@"Wayland backend: ignoring unknown DARLING_APPKIT_BACKEND=%s", requested);
    }

    char preference[32];
    if (WaylandCopyPreference("DisplayBackend", preference, sizeof(preference))) {
        int choice = backendFromName(preference);
        if (choice >= 0)
            return choice == 1;
        NSLog(@"Wayland backend: ignoring unknown DisplayBackend preference %s", preference);
    }

    // Nothing asked for either backend, so use Wayland when a compositor is advertised.
    // Whether the connection then succeeds is WaylandDisplay's problem to report, and it
    // falls back to X11.
    return _CGSHostSessionVariable("WAYLAND_DISPLAY") != NULL;
}

bool WaylandLibraryLoad(void) {
    static int loaded; // 0: not tried yet, 1: loaded, -1: failed

    if (loaded != 0)
        return loaded > 0;
    loaded = -1;

    if (_elfcalls == NULL) {
        NSLog(@"Wayland backend: native library loading isn't available");
        return false;
    }

    void *handle = openLibrary("libwayland-client.so.0");
    if (handle == NULL)
        return false;
#define WAYLAND_RESOLVE(name)                                                  \
    if (!resolve(handle, #name, (void **) &WL.name))                           \
        return false;
    WAYLAND_CLIENT_FUNCTIONS(WAYLAND_RESOLVE)

    handle = openLibrary("libxkbcommon.so.0");
    if (handle == NULL)
        return false;
    XKBCOMMON_FUNCTIONS(WAYLAND_RESOLVE)
#undef WAYLAND_RESOLVE

    // Optional: without it the pointer keeps whatever cursor the compositor shows.
    handle = openLibrary("libwayland-cursor.so.0");
    WL.hasCursor = handle != NULL;
#define WAYLAND_RESOLVE_OPTIONAL(name)                                         \
    if (WL.hasCursor && !resolve(handle, #name, (void **) &WL.name))           \
        WL.hasCursor = false;
    WAYLAND_CURSOR_FUNCTIONS(WAYLAND_RESOLVE_OPTIONAL)
#undef WAYLAND_RESOLVE_OPTIONAL

    // Optional: CPU windows remain usable without EGL window support.
    handle = openLibrary("libwayland-egl.so.1");
    WL.hasEGL = handle != NULL;
#define WAYLAND_RESOLVE_EGL(name) \
    if (WL.hasEGL && !resolve(handle, #name, (void **) &WL.name)) \
        WL.hasEGL = false;
    WAYLAND_EGL_FUNCTIONS(WAYLAND_RESOLVE_EGL)
#undef WAYLAND_RESOLVE_EGL

    void *rawMemfd = ELFCALL(_elfcalls, dlsym)(NULL, "memfd_create");
    WL.memfd_create = rawMemfd != NULL ? ELFCALLS_SIGN(rawMemfd) : NULL;

    loaded = 1;
    return true;
}

struct OpcodeCheck {
    const struct wl_interface *interface;
    bool event;
    int opcode;
    const char *name;
};

bool WaylandCheckOpcodes(void) {
    static const struct OpcodeCheck checks[] = {
            {&zwp_pointer_gestures_v1_interface, false, WP_GESTURES_GET_PINCH, "get_pinch_gesture"},
            {&zwp_pointer_gestures_v1_interface, false, WP_GESTURES_RELEASE, "release"},
            {&zwp_pointer_gesture_pinch_v1_interface, false, WP_PINCH_DESTROY, "destroy"},
            {&zwp_pointer_gesture_pinch_v1_interface, true, WP_PINCH_EV_BEGIN, "begin"},
            {&zwp_pointer_gesture_pinch_v1_interface, true, WP_PINCH_EV_UPDATE, "update"},
            {&zwp_pointer_gesture_pinch_v1_interface, true, WP_PINCH_EV_END, "end"},
            {&zwp_pointer_gestures_v1_interface, false, WP_GESTURES_GET_HOLD, "get_hold_gesture"},
            {&zwp_pointer_gesture_hold_v1_interface, false, WP_HOLD_DESTROY, "destroy"},
            {&zwp_pointer_gesture_hold_v1_interface, true, WP_HOLD_EV_BEGIN, "begin"},
            {&zwp_pointer_gesture_hold_v1_interface, true, WP_HOLD_EV_END, "end"},
            {&zwp_text_input_manager_v3_interface, false, WP_TEXT_INPUT_MANAGER_DESTROY, "destroy"},
            {&zwp_text_input_manager_v3_interface, false, WP_TEXT_INPUT_MANAGER_GET_TEXT_INPUT, "get_text_input"},
            {&zwp_text_input_v3_interface, false, WP_TEXT_INPUT_DESTROY, "destroy"},
            {&zwp_text_input_v3_interface, false, WP_TEXT_INPUT_ENABLE, "enable"},
            {&zwp_text_input_v3_interface, false, WP_TEXT_INPUT_DISABLE, "disable"},
            {&zwp_text_input_v3_interface, false, WP_TEXT_INPUT_SET_SURROUNDING_TEXT, "set_surrounding_text"},
            {&zwp_text_input_v3_interface, false, WP_TEXT_INPUT_SET_CONTENT_TYPE, "set_content_type"},
            {&zwp_text_input_v3_interface, false, WP_TEXT_INPUT_SET_CURSOR_RECTANGLE, "set_cursor_rectangle"},
            {&zwp_text_input_v3_interface, false, WP_TEXT_INPUT_COMMIT, "commit"},
            {&zwp_text_input_v3_interface, true, WP_TEXT_INPUT_EV_ENTER, "enter"},
            {&zwp_text_input_v3_interface, true, WP_TEXT_INPUT_EV_LEAVE, "leave"},
            {&zwp_text_input_v3_interface, true, WP_TEXT_INPUT_EV_PREEDIT_STRING, "preedit_string"},
            {&zwp_text_input_v3_interface, true, WP_TEXT_INPUT_EV_COMMIT_STRING, "commit_string"},
            {&zwp_text_input_v3_interface, true, WP_TEXT_INPUT_EV_DELETE_SURROUNDING_TEXT, "delete_surrounding_text"},
            {&zwp_text_input_v3_interface, true, WP_TEXT_INPUT_EV_DONE, "done"},
            {&wl_display_interface, false, WP_DISPLAY_SYNC, "sync"},
            {&ext_data_control_manager_v1_interface, false, WP_DATA_CONTROL_GET_DEVICE, "get_data_device"},
            {&ext_data_control_manager_v1_interface, false, WP_DATA_CONTROL_DESTROY_MANAGER, "destroy"},
            {&ext_data_control_device_v1_interface, false, WP_DATA_CONTROL_DESTROY_DEVICE, "destroy"},
            {&ext_data_control_device_v1_interface, true, WP_DATA_CONTROL_EV_OFFER, "data_offer"},
            {&ext_data_control_device_v1_interface, true, WP_DATA_CONTROL_EV_SELECTION, "selection"},
            {&ext_data_control_device_v1_interface, true, WP_DATA_CONTROL_EV_FINISHED, "finished"},
            {&ext_data_control_device_v1_interface, true, WP_DATA_CONTROL_EV_PRIMARY, "primary_selection"},
            {&ext_data_control_offer_v1_interface, false, WP_DATA_CONTROL_OFFER_RECEIVE, "receive"},
            {&ext_data_control_offer_v1_interface, false, WP_DATA_CONTROL_OFFER_DESTROY, "destroy"},
            {&zwlr_data_control_manager_v1_interface, false, WP_DATA_CONTROL_GET_DEVICE, "get_data_device"},
            {&zwlr_data_control_manager_v1_interface, false, WP_DATA_CONTROL_DESTROY_MANAGER, "destroy"},
            {&zwlr_data_control_device_v1_interface, false, WP_DATA_CONTROL_DESTROY_DEVICE, "destroy"},
            {&zwlr_data_control_device_v1_interface, true, WP_DATA_CONTROL_EV_OFFER, "data_offer"},
            {&zwlr_data_control_device_v1_interface, true, WP_DATA_CONTROL_EV_SELECTION, "selection"},
            {&zwlr_data_control_device_v1_interface, true, WP_DATA_CONTROL_EV_FINISHED, "finished"},
            {&zwlr_data_control_device_v1_interface, true, WP_DATA_CONTROL_EV_PRIMARY, "primary_selection"},
            {&zwlr_data_control_offer_v1_interface, false, WP_DATA_CONTROL_OFFER_RECEIVE, "receive"},
            {&zwlr_data_control_offer_v1_interface, false, WP_DATA_CONTROL_OFFER_DESTROY, "destroy"},
            {&wl_data_device_interface, false, WP_DATA_DEVICE_START_DRAG, "start_drag"},
            {&wl_data_source_interface, false, WP_DATA_SOURCE_SET_ACTIONS, "set_actions"},
            {&wl_data_source_interface, true, WP_DATA_SOURCE_EV_DROP_PERFORMED, "dnd_drop_performed"},
            {&wl_data_source_interface, true, WP_DATA_SOURCE_EV_FINISHED, "dnd_finished"},
            {&wl_data_source_interface, true, WP_DATA_SOURCE_EV_ACTION, "action"},
            {&wl_subsurface_interface, false, WP_SUBSURFACE_PLACE_ABOVE, "place_above"},
            {&zwp_relative_pointer_manager_v1_interface, false, WP_RELATIVE_POINTER_MANAGER_DESTROY, "destroy"},
            {&zwp_relative_pointer_manager_v1_interface, false, WP_RELATIVE_POINTER_MANAGER_GET_RELATIVE_POINTER, "get_relative_pointer"},
            {&zwp_relative_pointer_v1_interface, false, WP_RELATIVE_POINTER_DESTROY, "destroy"},
            {&zwp_relative_pointer_v1_interface, true, WP_RELATIVE_POINTER_EV_RELATIVE_MOTION, "relative_motion"},
            {&zwp_pointer_constraints_v1_interface, false, WP_POINTER_CONSTRAINTS_DESTROY, "destroy"},
            {&zwp_pointer_constraints_v1_interface, false, WP_POINTER_CONSTRAINTS_LOCK_POINTER, "lock_pointer"},
            {&zwp_locked_pointer_v1_interface, false, WP_LOCKED_POINTER_DESTROY, "destroy"},
            {&zwp_locked_pointer_v1_interface, false, WP_LOCKED_POINTER_SET_CURSOR_POSITION_HINT, "set_cursor_position_hint"},
            {&zwp_locked_pointer_v1_interface, true, WP_LOCKED_POINTER_EV_LOCKED, "locked"},
            {&zwp_locked_pointer_v1_interface, true, WP_LOCKED_POINTER_EV_UNLOCKED, "unlocked"},
            {&wp_pointer_warp_v1_interface, false, WP_POINTER_WARP_DESTROY, "destroy"},
            {&wp_pointer_warp_v1_interface, false, WP_POINTER_WARP_WARP_POINTER, "warp_pointer"},
            {&wp_cursor_shape_manager_v1_interface, false, WP_CURSOR_SHAPE_MANAGER_DESTROY, "destroy"},
            {&wp_cursor_shape_manager_v1_interface, false, WP_CURSOR_SHAPE_MANAGER_GET_POINTER, "get_pointer"},
            {&wp_cursor_shape_manager_v1_interface, false,
             WP_CURSOR_SHAPE_MANAGER_GET_TABLET_TOOL_V2, "get_tablet_tool_v2"},
            {&wp_cursor_shape_device_v1_interface, false, WP_CURSOR_SHAPE_DEVICE_DESTROY, "destroy"},
            {&wp_cursor_shape_device_v1_interface, false, WP_CURSOR_SHAPE_DEVICE_SET_SHAPE, "set_shape"},
            {&xdg_wm_dialog_v1_interface, false, XDG_WM_DIALOG_DESTROY, "destroy"},
            {&xdg_wm_dialog_v1_interface, false, XDG_WM_DIALOG_GET_XDG_DIALOG, "get_xdg_dialog"},
            {&xdg_dialog_v1_interface, false, XDG_DIALOG_DESTROY, "destroy"},
            {&xdg_dialog_v1_interface, false, XDG_DIALOG_SET_MODAL, "set_modal"},
            {&xdg_dialog_v1_interface, false, XDG_DIALOG_UNSET_MODAL, "unset_modal"},
            {&xdg_system_bell_v1_interface, false, XDG_SYSTEM_BELL_DESTROY, "destroy"},
            {&xdg_system_bell_v1_interface, false, XDG_SYSTEM_BELL_RING, "ring"},
            {&wp_alpha_modifier_v1_interface, false, WP_ALPHA_MODIFIER_DESTROY, "destroy"},
            {&wp_alpha_modifier_v1_interface, false, WP_ALPHA_MODIFIER_GET_SURFACE, "get_surface"},
            {&wp_alpha_modifier_surface_v1_interface, false,
             WP_ALPHA_MODIFIER_SURFACE_DESTROY, "destroy"},
            {&wp_alpha_modifier_surface_v1_interface, false,
             WP_ALPHA_MODIFIER_SURFACE_SET_MULTIPLIER, "set_multiplier"},
            {&xdg_toplevel_tag_manager_v1_interface, false,
             XDG_TOPLEVEL_TAG_MANAGER_DESTROY, "destroy"},
            {&xdg_toplevel_tag_manager_v1_interface, false,
             XDG_TOPLEVEL_TAG_MANAGER_SET_TOPLEVEL_TAG, "set_toplevel_tag"},
            {&xdg_toplevel_tag_manager_v1_interface, false,
             XDG_TOPLEVEL_TAG_MANAGER_SET_TOPLEVEL_DESCRIPTION, "set_toplevel_description"},
            {&zwp_idle_inhibit_manager_v1_interface, false,
             ZWP_IDLE_INHIBIT_MANAGER_DESTROY, "destroy"},
            {&zwp_idle_inhibit_manager_v1_interface, false,
             ZWP_IDLE_INHIBIT_MANAGER_CREATE_INHIBITOR, "create_inhibitor"},
            {&zwp_idle_inhibitor_v1_interface, false, ZWP_IDLE_INHIBITOR_DESTROY, "destroy"},

            {&zwp_tablet_manager_v2_interface, false, ZWP_TABLET_MANAGER_GET_TABLET_SEAT, "get_tablet_seat"},
            {&zwp_tablet_manager_v2_interface, false, ZWP_TABLET_MANAGER_DESTROY, "destroy"},
            {&zwp_tablet_seat_v2_interface, false, ZWP_TABLET_SEAT_DESTROY, "destroy"},
            {&zwp_tablet_seat_v2_interface, true, ZWP_TABLET_SEAT_EV_TABLET_ADDED, "tablet_added"},
            {&zwp_tablet_seat_v2_interface, true, ZWP_TABLET_SEAT_EV_TOOL_ADDED, "tool_added"},
            {&zwp_tablet_seat_v2_interface, true, ZWP_TABLET_SEAT_EV_PAD_ADDED, "pad_added"},
            {&zwp_tablet_v2_interface, false, ZWP_TABLET_DESTROY, "destroy"},
            {&zwp_tablet_v2_interface, true, ZWP_TABLET_EV_NAME, "name"},
            {&zwp_tablet_v2_interface, true, ZWP_TABLET_EV_ID, "id"},
            {&zwp_tablet_v2_interface, true, ZWP_TABLET_EV_PATH, "path"},
            {&zwp_tablet_v2_interface, true, ZWP_TABLET_EV_DONE, "done"},
            {&zwp_tablet_v2_interface, true, ZWP_TABLET_EV_REMOVED, "removed"},
            {&zwp_tablet_tool_v2_interface, false, ZWP_TABLET_TOOL_SET_CURSOR, "set_cursor"},
            {&zwp_tablet_tool_v2_interface, false, ZWP_TABLET_TOOL_DESTROY, "destroy"},
            {&zwp_tablet_tool_v2_interface, true, ZWP_TABLET_TOOL_EV_TYPE, "type"},
            {&zwp_tablet_tool_v2_interface, true, ZWP_TABLET_TOOL_EV_HARDWARE_SERIAL, "hardware_serial"},
            {&zwp_tablet_tool_v2_interface, true, ZWP_TABLET_TOOL_EV_HARDWARE_ID_WACOM, "hardware_id_wacom"},
            {&zwp_tablet_tool_v2_interface, true, ZWP_TABLET_TOOL_EV_CAPABILITY, "capability"},
            {&zwp_tablet_tool_v2_interface, true, ZWP_TABLET_TOOL_EV_DONE, "done"},
            {&zwp_tablet_tool_v2_interface, true, ZWP_TABLET_TOOL_EV_REMOVED, "removed"},
            {&zwp_tablet_tool_v2_interface, true, ZWP_TABLET_TOOL_EV_PROXIMITY_IN, "proximity_in"},
            {&zwp_tablet_tool_v2_interface, true, ZWP_TABLET_TOOL_EV_PROXIMITY_OUT, "proximity_out"},
            {&zwp_tablet_tool_v2_interface, true, ZWP_TABLET_TOOL_EV_DOWN, "down"},
            {&zwp_tablet_tool_v2_interface, true, ZWP_TABLET_TOOL_EV_UP, "up"},
            {&zwp_tablet_tool_v2_interface, true, ZWP_TABLET_TOOL_EV_MOTION, "motion"},
            {&zwp_tablet_tool_v2_interface, true, ZWP_TABLET_TOOL_EV_PRESSURE, "pressure"},
            {&zwp_tablet_tool_v2_interface, true, ZWP_TABLET_TOOL_EV_DISTANCE, "distance"},
            {&zwp_tablet_tool_v2_interface, true, ZWP_TABLET_TOOL_EV_TILT, "tilt"},
            {&zwp_tablet_tool_v2_interface, true, ZWP_TABLET_TOOL_EV_ROTATION, "rotation"},
            {&zwp_tablet_tool_v2_interface, true, ZWP_TABLET_TOOL_EV_SLIDER, "slider"},
            {&zwp_tablet_tool_v2_interface, true, ZWP_TABLET_TOOL_EV_WHEEL, "wheel"},
            {&zwp_tablet_tool_v2_interface, true, ZWP_TABLET_TOOL_EV_BUTTON, "button"},
            {&zwp_tablet_tool_v2_interface, true, ZWP_TABLET_TOOL_EV_FRAME, "frame"},

            {&wp_content_type_manager_v1_interface, false, WP_CONTENT_TYPE_MANAGER_DESTROY, "destroy"},
            {&wp_content_type_manager_v1_interface, false,
             WP_CONTENT_TYPE_MANAGER_GET_SURFACE_CONTENT_TYPE, "get_surface_content_type"},
            {&wp_content_type_v1_interface, false, WP_CONTENT_TYPE_DESTROY, "destroy"},
            {&wp_content_type_v1_interface, false, WP_CONTENT_TYPE_SET_CONTENT_TYPE, "set_content_type"},

            {&zwp_input_timestamps_manager_v1_interface, false,
             WP_INPUT_TIMESTAMPS_MANAGER_DESTROY, "destroy"},
            {&zwp_input_timestamps_manager_v1_interface, false,
             WP_INPUT_TIMESTAMPS_MANAGER_GET_KEYBOARD_TIMESTAMPS, "get_keyboard_timestamps"},
            {&zwp_input_timestamps_manager_v1_interface, false,
             WP_INPUT_TIMESTAMPS_MANAGER_GET_POINTER_TIMESTAMPS, "get_pointer_timestamps"},
            {&zwp_input_timestamps_manager_v1_interface, false,
             WP_INPUT_TIMESTAMPS_MANAGER_GET_TOUCH_TIMESTAMPS, "get_touch_timestamps"},
            {&zwp_input_timestamps_v1_interface, false, WP_INPUT_TIMESTAMPS_DESTROY, "destroy"},
            {&zwp_input_timestamps_v1_interface, true, WP_INPUT_TIMESTAMPS_EV_TIMESTAMP, "timestamp"},

            {&zwp_keyboard_shortcuts_inhibit_manager_v1_interface, false,
             ZWP_KEYBOARD_SHORTCUTS_INHIBIT_MANAGER_DESTROY, "destroy"},
            {&zwp_keyboard_shortcuts_inhibit_manager_v1_interface, false,
             ZWP_KEYBOARD_SHORTCUTS_INHIBIT_MANAGER_INHIBIT_SHORTCUTS, "inhibit_shortcuts"},
            {&zwp_keyboard_shortcuts_inhibitor_v1_interface, false,
             ZWP_KEYBOARD_SHORTCUTS_INHIBITOR_DESTROY, "destroy"},
            {&zwp_keyboard_shortcuts_inhibitor_v1_interface, true,
             ZWP_KEYBOARD_SHORTCUTS_INHIBITOR_EV_ACTIVE, "active"},
            {&zwp_keyboard_shortcuts_inhibitor_v1_interface, true,
             ZWP_KEYBOARD_SHORTCUTS_INHIBITOR_EV_INACTIVE, "inactive"},
            {&wp_fractional_scale_manager_v1_interface, false, WP_FRACTIONAL_MANAGER_DESTROY, "destroy"},
            {&wp_fractional_scale_manager_v1_interface, false, WP_FRACTIONAL_MANAGER_GET_SCALE, "get_fractional_scale"},
            {&wp_fractional_scale_v1_interface, false, WP_FRACTIONAL_DESTROY, "destroy"},
            {&wp_fractional_scale_v1_interface, true, WP_FRACTIONAL_EV_PREFERRED, "preferred_scale"},
            {&xdg_activation_v1_interface, false, WP_ACTIVATION_DESTROY, "destroy"},
            {&xdg_activation_v1_interface, false, WP_ACTIVATION_GET_TOKEN, "get_activation_token"},
            {&xdg_activation_v1_interface, false, WP_ACTIVATION_ACTIVATE, "activate"},
            {&xdg_activation_token_v1_interface, false, WP_ACTIVATION_TOKEN_SET_SERIAL, "set_serial"},
            {&xdg_activation_token_v1_interface, false, WP_ACTIVATION_TOKEN_SET_APP_ID, "set_app_id"},
            {&xdg_activation_token_v1_interface, false, WP_ACTIVATION_TOKEN_SET_SURFACE, "set_surface"},
            {&xdg_activation_token_v1_interface, false, WP_ACTIVATION_TOKEN_COMMIT, "commit"},
            {&xdg_activation_token_v1_interface, false, WP_ACTIVATION_TOKEN_DESTROY, "destroy"},
            {&xdg_activation_token_v1_interface, true, WP_ACTIVATION_TOKEN_EV_DONE, "done"},
            {&wp_viewporter_interface, false, WP_VIEWPORTER_DESTROY, "destroy"},
            {&wp_viewport_interface, false, WP_VIEWPORT_SET_DESTINATION, "set_destination"},
            {&wp_viewporter_interface, false, WP_VIEWPORTER_GET_VIEWPORT, "get_viewport"},
            {&wp_viewport_interface, false, WP_VIEWPORT_DESTROY, "destroy"},
            {&wp_viewport_interface, false, WP_VIEWPORT_SET_SOURCE, "set_source"},
            {&wl_compositor_interface, false, WP_COMPOSITOR_CREATE_REGION, "create_region"},
            {&wl_region_interface, false, WP_REGION_DESTROY, "destroy"},
            {&wl_subcompositor_interface, false, WP_SUBCOMPOSITOR_GET_SUBSURFACE, "get_subsurface"},
            {&wl_subsurface_interface, false, WP_SUBSURFACE_DESTROY, "destroy"},
            {&wl_subsurface_interface, false, WP_SUBSURFACE_SET_POSITION, "set_position"},
            {&wl_surface_interface, false, WP_SURFACE_SET_INPUT_REGION, "set_input_region"},

            {&org_kde_kwin_appmenu_manager_interface, false, WP_APPMENU_MANAGER_CREATE, "create"},
            {&org_kde_kwin_appmenu_manager_interface, false, WP_APPMENU_MANAGER_RELEASE, "release"},
            {&org_kde_kwin_appmenu_interface, false, WP_APPMENU_SET_ADDRESS, "set_address"},
            {&org_kde_kwin_appmenu_interface, false, WP_APPMENU_RELEASE, "release"},
            {&org_kde_kwin_server_decoration_palette_manager_interface, false, WP_DECORATION_PALETTE_MANAGER_CREATE, "create"},
            {&org_kde_kwin_server_decoration_palette_interface, false, WP_DECORATION_PALETTE_SET_PALETTE, "set_palette"},
            {&org_kde_kwin_server_decoration_palette_interface, false, WP_DECORATION_PALETTE_RELEASE, "release"},

            {&org_kde_plasma_shell_interface, false, WP_PLASMA_SHELL_GET_SURFACE, "get_surface"},
            {&org_kde_plasma_surface_interface, false, WP_PLASMA_SURFACE_DESTROY, "destroy"},
            {&org_kde_plasma_surface_interface, false, WP_PLASMA_SURFACE_SET_POSITION, "set_position"},
            {&org_kde_plasma_surface_interface, false, WP_PLASMA_SURFACE_SET_SKIP_TASKBAR, "set_skip_taskbar"},
            {&org_kde_plasma_surface_interface, false, WP_PLASMA_SURFACE_SET_SKIP_SWITCHER, "set_skip_switcher"},
            {&xdg_toplevel_icon_manager_v1_interface, false, WP_ICON_MANAGER_DESTROY, "destroy"},
            {&xdg_toplevel_icon_manager_v1_interface, false, WP_ICON_MANAGER_CREATE_ICON, "create_icon"},
            {&xdg_toplevel_icon_manager_v1_interface, false, WP_ICON_MANAGER_SET_ICON, "set_icon"},
            {&xdg_toplevel_icon_manager_v1_interface, true, WP_ICON_MANAGER_EV_ICON_SIZE, "icon_size"},
            {&xdg_toplevel_icon_manager_v1_interface, true, WP_ICON_MANAGER_EV_DONE, "done"},
            {&xdg_toplevel_icon_v1_interface, false, WP_ICON_DESTROY, "destroy"},
            {&xdg_toplevel_icon_v1_interface, false, WP_ICON_SET_NAME, "set_name"},
            {&xdg_toplevel_icon_v1_interface, false, WP_ICON_ADD_BUFFER, "add_buffer"},

            {&kde_output_device_registry_v2_interface, false, WP_KDE_REGISTRY_STOP, "stop"},
            {&kde_output_device_registry_v2_interface, true, WP_KDE_REGISTRY_EV_OUTPUT, "output"},
            {&kde_output_device_v2_interface, false, WP_KDE_DEVICE_RELEASE, "release"},
            {&kde_output_device_v2_interface, true, WP_KDE_DEVICE_EV_GEOMETRY, "geometry"},
            {&kde_output_device_v2_interface, true, WP_KDE_DEVICE_EV_CURRENT_MODE, "current_mode"},
            {&kde_output_device_v2_interface, true, WP_KDE_DEVICE_EV_MODE, "mode"},
            {&kde_output_device_v2_interface, true, WP_KDE_DEVICE_EV_DONE, "done"},
            {&kde_output_device_v2_interface, true, WP_KDE_DEVICE_EV_ENABLED, "enabled"},
            {&kde_output_device_v2_interface, true, WP_KDE_DEVICE_EV_REMOVED, "removed"},
            {&kde_output_device_mode_v2_interface, true, WP_KDE_MODE_EV_SIZE, "size"},
            {&kde_output_device_mode_v2_interface, true, WP_KDE_MODE_EV_REFRESH, "refresh"},
            {&kde_output_device_mode_v2_interface, true, WP_KDE_MODE_EV_REMOVED, "removed"},
            {&kde_output_management_v2_interface, false, WP_KDE_MANAGEMENT_CREATE_CONFIGURATION, "create_configuration"},
            {&kde_output_configuration_v2_interface, false, WP_KDE_CONFIGURATION_MODE, "mode"},
            {&kde_output_configuration_v2_interface, false, WP_KDE_CONFIGURATION_APPLY, "apply"},
            {&kde_output_configuration_v2_interface, false, WP_KDE_CONFIGURATION_DESTROY, "destroy"},
            {&kde_output_configuration_v2_interface, true, WP_KDE_CONFIGURATION_EV_APPLIED, "applied"},
            {&kde_output_configuration_v2_interface, true, WP_KDE_CONFIGURATION_EV_FAILED, "failed"},

            {&zwlr_output_manager_v1_interface, true, WP_WLR_MANAGER_EV_HEAD, "head"},
            {&zwlr_output_manager_v1_interface, true, WP_WLR_MANAGER_EV_DONE, "done"},
            {&zwlr_output_manager_v1_interface, false, WP_WLR_MANAGER_CREATE_CONFIGURATION, "create_configuration"},
            {&zwlr_output_manager_v1_interface, false, WP_WLR_MANAGER_STOP, "stop"},
            {&zwlr_output_manager_v1_interface, true, WP_WLR_MANAGER_EV_FINISHED, "finished"},
            {&zwlr_output_head_v1_interface, true, WP_WLR_HEAD_EV_NAME, "name"},
            {&zwlr_output_head_v1_interface, true, WP_WLR_HEAD_EV_PHYSICAL_SIZE, "physical_size"},
            {&zwlr_output_head_v1_interface, true, WP_WLR_HEAD_EV_MODE, "mode"},
            {&zwlr_output_head_v1_interface, true, WP_WLR_HEAD_EV_ENABLED, "enabled"},
            {&zwlr_output_head_v1_interface, true, WP_WLR_HEAD_EV_CURRENT_MODE, "current_mode"},
            {&zwlr_output_head_v1_interface, true, WP_WLR_HEAD_EV_POSITION, "position"},
            {&zwlr_output_head_v1_interface, true, WP_WLR_HEAD_EV_TRANSFORM, "transform"},
            {&zwlr_output_head_v1_interface, true, WP_WLR_HEAD_EV_SCALE, "scale"},
            {&zwlr_output_head_v1_interface, true, WP_WLR_HEAD_EV_FINISHED, "finished"},
            {&zwlr_output_mode_v1_interface, true, WP_WLR_MODE_EV_SIZE, "size"},
            {&zwlr_output_mode_v1_interface, true, WP_WLR_MODE_EV_REFRESH, "refresh"},
            {&zwlr_output_mode_v1_interface, true, WP_WLR_MODE_EV_PREFERRED, "preferred"},
            {&zwlr_output_mode_v1_interface, true, WP_WLR_MODE_EV_FINISHED, "finished"},
            {&zwlr_output_configuration_v1_interface, false, WP_WLR_CONFIGURATION_ENABLE_HEAD, "enable_head"},
            {&zwlr_output_configuration_v1_interface, false, WP_WLR_CONFIGURATION_DISABLE_HEAD, "disable_head"},
            {&zwlr_output_configuration_v1_interface, false, WP_WLR_CONFIGURATION_APPLY, "apply"},
            {&zwlr_output_configuration_v1_interface, false, WP_WLR_CONFIGURATION_TEST, "test"},
            {&zwlr_output_configuration_v1_interface, true, WP_WLR_CONFIGURATION_EV_SUCCEEDED, "succeeded"},
            {&zwlr_output_configuration_v1_interface, true, WP_WLR_CONFIGURATION_EV_FAILED, "failed"},
            {&zwlr_output_configuration_v1_interface, true, WP_WLR_CONFIGURATION_EV_CANCELLED, "cancelled"},
            {&zwlr_output_configuration_v1_interface, false, WP_WLR_CONFIGURATION_DESTROY, "destroy"},
            {&zwlr_output_configuration_head_v1_interface, false, WP_WLR_CONFIGURATION_HEAD_SET_MODE, "set_mode"},
            {&zwlr_output_configuration_head_v1_interface, false, WP_WLR_CONFIGURATION_HEAD_SET_POSITION, "set_position"},
            {&zwlr_output_configuration_head_v1_interface, false, WP_WLR_CONFIGURATION_HEAD_SET_TRANSFORM, "set_transform"},
            {&zwlr_output_configuration_head_v1_interface, false, WP_WLR_CONFIGURATION_HEAD_SET_SCALE, "set_scale"},
            {&zwlr_layer_shell_v1_interface, false, WP_LAYER_SHELL_GET_LAYER_SURFACE, "get_layer_surface"},
            {&zwlr_layer_surface_v1_interface, false, WP_LAYER_SURFACE_SET_SIZE, "set_size"},
            {&zwlr_layer_surface_v1_interface, false, WP_LAYER_SURFACE_SET_ANCHOR, "set_anchor"},
            {&zwlr_layer_surface_v1_interface, false, WP_LAYER_SURFACE_SET_EXCLUSIVE_ZONE, "set_exclusive_zone"},
            {&zwlr_layer_surface_v1_interface, false, WP_LAYER_SURFACE_SET_MARGIN, "set_margin"},
            {&zwlr_layer_surface_v1_interface, false, WP_LAYER_SURFACE_SET_KEYBOARD_INTERACTIVITY, "set_keyboard_interactivity"},
            {&zwlr_layer_surface_v1_interface, false, WP_LAYER_SURFACE_GET_POPUP, "get_popup"},
            {&zwlr_layer_surface_v1_interface, false, WP_LAYER_SURFACE_ACK_CONFIGURE, "ack_configure"},
            {&zwlr_layer_surface_v1_interface, false, WP_LAYER_SURFACE_DESTROY, "destroy"},
            {&zwlr_layer_surface_v1_interface, true, WP_LAYER_SURFACE_EV_CONFIGURE, "configure"},
            {&zwlr_layer_surface_v1_interface, true, WP_LAYER_SURFACE_EV_CLOSED, "closed"},
            {&zwlr_foreign_toplevel_manager_v1_interface, false, WP_FOREIGN_TOPLEVEL_MANAGER_STOP, "stop"},
            {&zwlr_foreign_toplevel_manager_v1_interface, true, WP_FOREIGN_TOPLEVEL_MANAGER_EV_TOPLEVEL, "toplevel"},
            {&zwlr_foreign_toplevel_manager_v1_interface, true, WP_FOREIGN_TOPLEVEL_MANAGER_EV_FINISHED, "finished"},
            {&zwlr_foreign_toplevel_handle_v1_interface, false, WP_FOREIGN_TOPLEVEL_HANDLE_DESTROY, "destroy"},
            {&zwlr_foreign_toplevel_handle_v1_interface, true, WP_FOREIGN_TOPLEVEL_HANDLE_EV_STATE, "state"},
            {&zwlr_foreign_toplevel_handle_v1_interface, true, WP_FOREIGN_TOPLEVEL_HANDLE_EV_DONE, "done"},
            {&zwlr_foreign_toplevel_handle_v1_interface, true, WP_FOREIGN_TOPLEVEL_HANDLE_EV_CLOSED, "closed"},
            {&wl_data_device_manager_interface, false, WP_DATA_MANAGER_CREATE_SOURCE, "create_data_source"},
            {&wl_data_device_manager_interface, false, WP_DATA_MANAGER_GET_DEVICE, "get_data_device"},
            {&wl_data_device_interface, false, WP_DATA_DEVICE_SET_SELECTION, "set_selection"},
            {&wl_data_device_interface, false, WP_DATA_DEVICE_RELEASE, "release"},
            {&wl_data_device_interface, true, WP_DATA_DEVICE_EV_OFFER, "data_offer"},
            {&wl_data_device_interface, true, WP_DATA_DEVICE_EV_ENTER, "enter"},
            {&wl_data_device_interface, true, WP_DATA_DEVICE_EV_LEAVE, "leave"},
            {&wl_data_device_interface, true, WP_DATA_DEVICE_EV_SELECTION, "selection"},
            {&wl_data_source_interface, false, WP_DATA_SOURCE_OFFER, "offer"},
            {&wl_data_source_interface, false, WP_DATA_SOURCE_DESTROY, "destroy"},
            {&wl_data_source_interface, true, WP_DATA_SOURCE_EV_SEND, "send"},
            {&wl_data_source_interface, true, WP_DATA_SOURCE_EV_CANCELLED, "cancelled"},
            {&wl_data_offer_interface, false, WP_DATA_OFFER_ACCEPT, "accept"},
            {&wl_data_offer_interface, false, WP_DATA_OFFER_RECEIVE, "receive"},
            {&wl_data_offer_interface, false, WP_DATA_OFFER_DESTROY, "destroy"},
            {&wl_data_offer_interface, true, WP_DATA_OFFER_EV_OFFER, "offer"},
            {&wl_data_device_interface, true, WP_DATA_DEVICE_EV_MOTION, "motion"},
            {&wl_data_device_interface, true, WP_DATA_DEVICE_EV_DROP, "drop"},
            {&wl_data_offer_interface, false, WP_DATA_OFFER_FINISH, "finish"},
            {&wl_data_offer_interface, false, WP_DATA_OFFER_SET_ACTIONS, "set_actions"},
            {&wl_data_offer_interface, true, WP_DATA_OFFER_EV_SOURCE_ACTIONS, "source_actions"},
            {&wl_data_offer_interface, true, WP_DATA_OFFER_EV_ACTION, "action"},
            {&wl_display_interface, false, WP_DISPLAY_GET_REGISTRY, "get_registry"},
            {&wl_registry_interface, false, WP_REGISTRY_BIND, "bind"},
            {&wl_registry_interface, true, WP_REGISTRY_EV_GLOBAL, "global"},
            {&wl_registry_interface, true, WP_REGISTRY_EV_GLOBAL_REMOVE, "global_remove"},
            {&wl_callback_interface, true, WP_CALLBACK_EV_DONE, "done"},
            {&wl_compositor_interface, false, WP_COMPOSITOR_CREATE_SURFACE, "create_surface"},
            {&wl_shm_interface, false, WP_SHM_CREATE_POOL, "create_pool"},
            {&wl_shm_pool_interface, false, WP_SHM_POOL_CREATE_BUFFER, "create_buffer"},
            {&wl_shm_pool_interface, false, WP_SHM_POOL_DESTROY, "destroy"},
            {&wl_buffer_interface, false, WP_BUFFER_DESTROY, "destroy"},
            {&wl_buffer_interface, true, WP_BUFFER_EV_RELEASE, "release"},
            {&wl_surface_interface, false, WP_SURFACE_DESTROY, "destroy"},
            {&wl_surface_interface, false, WP_SURFACE_ATTACH, "attach"},
            {&wl_surface_interface, false, WP_SURFACE_DAMAGE, "damage"},
            {&wl_surface_interface, false, WP_SURFACE_FRAME, "frame"},
            {&wl_surface_interface, false, WP_SURFACE_COMMIT, "commit"},
            {&wl_surface_interface, false, WP_SURFACE_SET_BUFFER_SCALE, "set_buffer_scale"},
            {&wl_surface_interface, true, WP_SURFACE_EV_ENTER, "enter"},
            {&wl_surface_interface, true, WP_SURFACE_EV_LEAVE, "leave"},
            {&wl_surface_interface, false, WP_SURFACE_DAMAGE_BUFFER, "damage_buffer"},
            {&wl_seat_interface, false, WP_SEAT_GET_POINTER, "get_pointer"},
            {&wl_seat_interface, false, WP_SEAT_GET_KEYBOARD, "get_keyboard"},
            {&wl_seat_interface, false, WP_SEAT_GET_TOUCH, "get_touch"},
            {&wl_seat_interface, true, WP_SEAT_EV_CAPABILITIES, "capabilities"},
            {&wl_pointer_interface, false, WP_POINTER_SET_CURSOR, "set_cursor"},
            {&wl_pointer_interface, false, WP_POINTER_RELEASE, "release"},
            {&wl_pointer_interface, true, WP_POINTER_EV_ENTER, "enter"},
            {&wl_pointer_interface, true, WP_POINTER_EV_LEAVE, "leave"},
            {&wl_pointer_interface, true, WP_POINTER_EV_MOTION, "motion"},
            {&wl_pointer_interface, true, WP_POINTER_EV_BUTTON, "button"},
            {&wl_pointer_interface, true, WP_POINTER_EV_AXIS, "axis"},
            {&wl_pointer_interface, true, WP_POINTER_EV_AXIS_SOURCE, "axis_source"},
            {&wl_pointer_interface, true, WP_POINTER_EV_AXIS_STOP, "axis_stop"},
            {&wl_pointer_interface, true, WP_POINTER_EV_AXIS_DISCRETE, "axis_discrete"},
            {&wl_pointer_interface, true, WP_POINTER_EV_FRAME, "frame"},
            {&wl_touch_interface, false, WP_TOUCH_RELEASE, "release"},
            {&wl_touch_interface, true, WP_TOUCH_EV_DOWN, "down"},
            {&wl_touch_interface, true, WP_TOUCH_EV_UP, "up"},
            {&wl_touch_interface, true, WP_TOUCH_EV_MOTION, "motion"},
            {&wl_touch_interface, true, WP_TOUCH_EV_FRAME, "frame"},
            {&wl_touch_interface, true, WP_TOUCH_EV_CANCEL, "cancel"},
            {&wl_keyboard_interface, false, WP_KEYBOARD_RELEASE, "release"},
            {&wl_keyboard_interface, true, WP_KEYBOARD_EV_KEYMAP, "keymap"},
            {&wl_keyboard_interface, true, WP_KEYBOARD_EV_ENTER, "enter"},
            {&wl_keyboard_interface, true, WP_KEYBOARD_EV_LEAVE, "leave"},
            {&wl_keyboard_interface, true, WP_KEYBOARD_EV_KEY, "key"},
            {&wl_keyboard_interface, true, WP_KEYBOARD_EV_MODIFIERS, "modifiers"},
            {&wl_keyboard_interface, true, WP_KEYBOARD_EV_REPEAT_INFO, "repeat_info"},
            {&zxdg_output_manager_v1_interface, false, WP_LOGICAL_MANAGER_DESTROY, "destroy"},
            {&zxdg_output_manager_v1_interface, false, WP_LOGICAL_MANAGER_GET_OUTPUT, "get_xdg_output"},
            {&zxdg_output_v1_interface, false, WP_LOGICAL_OUTPUT_DESTROY, "destroy"},
            {&zxdg_output_v1_interface, true, WP_LOGICAL_OUTPUT_EV_POSITION, "logical_position"},
            {&zxdg_output_v1_interface, true, WP_LOGICAL_OUTPUT_EV_SIZE, "logical_size"},
            {&zxdg_output_v1_interface, true, WP_LOGICAL_OUTPUT_EV_DONE, "done"},
            {&wl_output_interface, false, WP_OUTPUT_RELEASE, "release"},
            {&wl_output_interface, true, WP_OUTPUT_EV_GEOMETRY, "geometry"},
            {&wl_output_interface, true, WP_OUTPUT_EV_MODE, "mode"},
            {&wl_output_interface, true, WP_OUTPUT_EV_DONE, "done"},
            {&wl_output_interface, true, WP_OUTPUT_EV_SCALE, "scale"},
            {&xdg_wm_base_interface, false, WP_WM_BASE_CREATE_POSITIONER, "create_positioner"},
            {&xdg_surface_interface, false, WP_XDG_SURFACE_GET_POPUP, "get_popup"},
            {&xdg_positioner_interface, false, WP_POSITIONER_DESTROY, "destroy"},
            {&xdg_positioner_interface, false, WP_POSITIONER_SET_SIZE, "set_size"},
            {&xdg_positioner_interface, false, WP_POSITIONER_SET_OFFSET, "set_offset"},
            {&xdg_positioner_interface, false, WP_POSITIONER_SET_ANCHOR_RECT, "set_anchor_rect"},
            {&xdg_positioner_interface, false, WP_POSITIONER_SET_ANCHOR, "set_anchor"},
            {&xdg_positioner_interface, false, WP_POSITIONER_SET_GRAVITY, "set_gravity"},
            {&xdg_positioner_interface, false, WP_POSITIONER_SET_CONSTRAINT_ADJUSTMENT, "set_constraint_adjustment"},
            {&xdg_popup_interface, false, WP_POPUP_DESTROY, "destroy"},
            {&xdg_popup_interface, false, WP_POPUP_GRAB, "grab"},
            {&xdg_popup_interface, false, WP_POPUP_REPOSITION, "reposition"},
            {&xdg_popup_interface, true, WP_POPUP_EV_CONFIGURE, "configure"},
            {&xdg_popup_interface, true, WP_POPUP_EV_DONE, "popup_done"},
            {&xdg_wm_base_interface, false, WP_WM_BASE_GET_XDG_SURFACE, "get_xdg_surface"},
            {&xdg_wm_base_interface, false, WP_WM_BASE_PONG, "pong"},
            {&xdg_wm_base_interface, true, WP_WM_BASE_EV_PING, "ping"},
            {&xdg_surface_interface, false, WP_XDG_SURFACE_DESTROY, "destroy"},
            {&xdg_surface_interface, false, WP_XDG_SURFACE_GET_TOPLEVEL, "get_toplevel"},
            {&xdg_surface_interface, false, WP_XDG_SURFACE_ACK_CONFIGURE, "ack_configure"},
            {&xdg_surface_interface, true, WP_XDG_SURFACE_EV_CONFIGURE, "configure"},
            {&xdg_toplevel_interface, false, WP_TOPLEVEL_DESTROY, "destroy"},
            {&xdg_toplevel_interface, false, WP_TOPLEVEL_MOVE, "move"},
            {&xdg_toplevel_interface, false, WP_TOPLEVEL_RESIZE, "resize"},
            {&xdg_toplevel_interface, false, WP_TOPLEVEL_SET_MAXIMIZED, "set_maximized"},
            {&xdg_toplevel_interface, false, WP_TOPLEVEL_UNSET_MAXIMIZED, "unset_maximized"},
            {&xdg_toplevel_interface, false, WP_TOPLEVEL_SET_FULLSCREEN, "set_fullscreen"},
            {&xdg_toplevel_interface, false, WP_TOPLEVEL_UNSET_FULLSCREEN, "unset_fullscreen"},
            {&zxdg_toplevel_decoration_v1_interface, true, WP_TOPLEVEL_DECORATION_EV_CONFIGURE, "configure"},
            {&xdg_toplevel_interface, false, WP_TOPLEVEL_SET_TITLE, "set_title"},
            {&xdg_toplevel_interface, false, WP_TOPLEVEL_SET_APP_ID, "set_app_id"},
            {&xdg_toplevel_interface, false, WP_TOPLEVEL_SET_MAX_SIZE, "set_max_size"},
            {&xdg_toplevel_interface, false, WP_TOPLEVEL_SET_MIN_SIZE, "set_min_size"},
            {&xdg_toplevel_interface, false, WP_TOPLEVEL_SET_MINIMIZED, "set_minimized"},
            {&xdg_toplevel_interface, true, WP_TOPLEVEL_EV_CONFIGURE, "configure"},
            {&xdg_toplevel_interface, true, WP_TOPLEVEL_EV_CLOSE, "close"},
            {&xdg_toplevel_interface, true, WP_TOPLEVEL_EV_WM_CAPABILITIES, "wm_capabilities"},
            {&zxdg_decoration_manager_v1_interface, false,
             WP_DECORATION_MANAGER_GET_TOPLEVEL_DECORATION, "get_toplevel_decoration"},
            {&zxdg_toplevel_decoration_v1_interface, false,
             WP_TOPLEVEL_DECORATION_DESTROY, "destroy"},
            {&zxdg_toplevel_decoration_v1_interface, false,
             WP_TOPLEVEL_DECORATION_SET_MODE, "set_mode"},
            {&zxdg_toplevel_decoration_v1_interface, false,
             WP_TOPLEVEL_DECORATION_UNSET_MODE, "unset_mode"},

            {&wp_color_manager_v1_interface, false, WP_COLOR_MANAGER_DESTROY, "destroy"},
            {&wp_color_manager_v1_interface, false, WP_COLOR_MANAGER_GET_OUTPUT, "get_output"},
            {&wp_color_manager_v1_interface, false, WP_COLOR_MANAGER_GET_SURFACE, "get_surface"},
            {&wp_color_manager_v1_interface, false, WP_COLOR_MANAGER_GET_SURFACE_FEEDBACK, "get_surface_feedback"},
            {&wp_color_manager_v1_interface, false, WP_COLOR_MANAGER_CREATE_ICC_CREATOR, "create_icc_creator"},
            {&wp_color_manager_v1_interface, false, WP_COLOR_MANAGER_CREATE_PARAMETRIC_CREATOR, "create_parametric_creator"},
            {&wp_color_manager_v1_interface, false, WP_COLOR_MANAGER_CREATE_WINDOWS_SCRGB, "create_windows_scrgb"},
            {&wp_color_manager_v1_interface, false, WP_COLOR_MANAGER_GET_IMAGE_DESCRIPTION, "get_image_description"},
            {&wp_color_manager_v1_interface, false, WP_COLOR_MANAGER_CREATE_WINDOWS_BT2100, "create_windows_bt2100"},
            {&wp_color_manager_v1_interface, true, WP_COLOR_MANAGER_EV_SUPPORTED_INTENT, "supported_intent"},
            {&wp_color_manager_v1_interface, true, WP_COLOR_MANAGER_EV_SUPPORTED_FEATURE, "supported_feature"},
            {&wp_color_manager_v1_interface, true, WP_COLOR_MANAGER_EV_SUPPORTED_TF_NAMED, "supported_tf_named"},
            {&wp_color_manager_v1_interface, true, WP_COLOR_MANAGER_EV_SUPPORTED_PRIMARIES_NAMED, "supported_primaries_named"},
            {&wp_color_manager_v1_interface, true, WP_COLOR_MANAGER_EV_DONE, "done"},

            {&wp_color_management_output_v1_interface, false, WP_COLOR_OUTPUT_DESTROY, "destroy"},
            {&wp_color_management_output_v1_interface, false, WP_COLOR_OUTPUT_GET_IMAGE_DESCRIPTION, "get_image_description"},
            {&wp_color_management_output_v1_interface, true, WP_COLOR_OUTPUT_EV_IMAGE_DESCRIPTION_CHANGED, "image_description_changed"},

            {&wp_color_management_surface_v1_interface, false, WP_COLOR_SURFACE_DESTROY, "destroy"},
            {&wp_color_management_surface_v1_interface, false, WP_COLOR_SURFACE_SET_IMAGE_DESCRIPTION, "set_image_description"},
            {&wp_color_management_surface_v1_interface, false, WP_COLOR_SURFACE_UNSET_IMAGE_DESCRIPTION, "unset_image_description"},

            {&wp_color_management_surface_feedback_v1_interface, false, WP_COLOR_FEEDBACK_DESTROY, "destroy"},
            {&wp_color_management_surface_feedback_v1_interface, false, WP_COLOR_FEEDBACK_GET_PREFERRED, "get_preferred"},
            {&wp_color_management_surface_feedback_v1_interface, false, WP_COLOR_FEEDBACK_GET_PREFERRED_PARAMETRIC, "get_preferred_parametric"},
            {&wp_color_management_surface_feedback_v1_interface, true, WP_COLOR_FEEDBACK_EV_PREFERRED_CHANGED, "preferred_changed"},
            {&wp_color_management_surface_feedback_v1_interface, true, WP_COLOR_FEEDBACK_EV_PREFERRED_CHANGED2, "preferred_changed2"},

            {&wp_image_description_creator_icc_v1_interface, false, WP_COLOR_ICC_CREATOR_CREATE, "create"},
            {&wp_image_description_creator_icc_v1_interface, false, WP_COLOR_ICC_CREATOR_SET_ICC_FILE, "set_icc_file"},

            {&wp_image_description_creator_params_v1_interface, false, WP_COLOR_PARAMS_CREATE, "create"},
            {&wp_image_description_creator_params_v1_interface, false, WP_COLOR_PARAMS_SET_TF_NAMED, "set_tf_named"},
            {&wp_image_description_creator_params_v1_interface, false, WP_COLOR_PARAMS_SET_TF_POWER, "set_tf_power"},
            {&wp_image_description_creator_params_v1_interface, false, WP_COLOR_PARAMS_SET_PRIMARIES_NAMED, "set_primaries_named"},
            {&wp_image_description_creator_params_v1_interface, false, WP_COLOR_PARAMS_SET_PRIMARIES, "set_primaries"},
            {&wp_image_description_creator_params_v1_interface, false, WP_COLOR_PARAMS_SET_LUMINANCES, "set_luminances"},
            {&wp_image_description_creator_params_v1_interface, false, WP_COLOR_PARAMS_SET_MASTERING_DISPLAY_PRIMARIES, "set_mastering_display_primaries"},
            {&wp_image_description_creator_params_v1_interface, false, WP_COLOR_PARAMS_SET_MASTERING_LUMINANCE, "set_mastering_luminance"},
            {&wp_image_description_creator_params_v1_interface, false, WP_COLOR_PARAMS_SET_MAX_CLL, "set_max_cll"},
            {&wp_image_description_creator_params_v1_interface, false, WP_COLOR_PARAMS_SET_MAX_FALL, "set_max_fall"},

            {&wp_image_description_v1_interface, false, WP_IMAGE_DESCRIPTION_DESTROY, "destroy"},
            {&wp_image_description_v1_interface, false, WP_IMAGE_DESCRIPTION_GET_INFORMATION, "get_information"},
            {&wp_image_description_v1_interface, true, WP_IMAGE_DESCRIPTION_EV_FAILED, "failed"},
            {&wp_image_description_v1_interface, true, WP_IMAGE_DESCRIPTION_EV_READY, "ready"},
            {&wp_image_description_v1_interface, true, WP_IMAGE_DESCRIPTION_EV_READY2, "ready2"},

            {&wp_image_description_info_v1_interface, true, WP_IMAGE_DESCRIPTION_INFO_EV_DONE, "done"},
            {&wp_image_description_info_v1_interface, true, WP_IMAGE_DESCRIPTION_INFO_EV_ICC_FILE, "icc_file"},
            {&wp_image_description_info_v1_interface, true, WP_IMAGE_DESCRIPTION_INFO_EV_PRIMARIES, "primaries"},
            {&wp_image_description_info_v1_interface, true, WP_IMAGE_DESCRIPTION_INFO_EV_PRIMARIES_NAMED, "primaries_named"},
            {&wp_image_description_info_v1_interface, true, WP_IMAGE_DESCRIPTION_INFO_EV_TF_POWER, "tf_power"},
            {&wp_image_description_info_v1_interface, true, WP_IMAGE_DESCRIPTION_INFO_EV_TF_NAMED, "tf_named"},
            {&wp_image_description_info_v1_interface, true, WP_IMAGE_DESCRIPTION_INFO_EV_LUMINANCES, "luminances"},
            {&wp_image_description_info_v1_interface, true, WP_IMAGE_DESCRIPTION_INFO_EV_TARGET_PRIMARIES, "target_primaries"},
            {&wp_image_description_info_v1_interface, true, WP_IMAGE_DESCRIPTION_INFO_EV_TARGET_LUMINANCE, "target_luminance"},
            {&wp_image_description_info_v1_interface, true, WP_IMAGE_DESCRIPTION_INFO_EV_TARGET_MAX_CLL, "target_max_cll"},
            {&wp_image_description_info_v1_interface, true, WP_IMAGE_DESCRIPTION_INFO_EV_TARGET_MAX_FALL, "target_max_fall"},

            {&wp_image_description_reference_v1_interface, false, WP_IMAGE_DESCRIPTION_REFERENCE_DESTROY, "destroy"},

            {&wp_color_representation_manager_v1_interface, false, WP_COLOR_REP_MANAGER_DESTROY, "destroy"},
            {&wp_color_representation_manager_v1_interface, false, WP_COLOR_REP_MANAGER_GET_SURFACE, "get_surface"},
            {&wp_color_representation_manager_v1_interface, true, WP_COLOR_REP_MANAGER_EV_SUPPORTED_ALPHA_MODE, "supported_alpha_mode"},
            {&wp_color_representation_manager_v1_interface, true, WP_COLOR_REP_MANAGER_EV_SUPPORTED_COEFFICIENTS_AND_RANGES, "supported_coefficients_and_ranges"},
            {&wp_color_representation_manager_v1_interface, true, WP_COLOR_REP_MANAGER_EV_DONE, "done"},

            {&wp_color_representation_surface_v1_interface, false, WP_COLOR_REP_SURFACE_DESTROY, "destroy"},
            {&wp_color_representation_surface_v1_interface, false, WP_COLOR_REP_SURFACE_SET_ALPHA_MODE, "set_alpha_mode"},
            {&wp_color_representation_surface_v1_interface, false, WP_COLOR_REP_SURFACE_SET_COEFFICIENTS_AND_RANGE, "set_coefficients_and_range"},
            {&wp_color_representation_surface_v1_interface, false, WP_COLOR_REP_SURFACE_SET_CHROMA_LOCATION, "set_chroma_location"},

            {&xdg_session_manager_v1_interface, false, WP_SESSION_MANAGER_DESTROY, "destroy"},
            {&xdg_session_manager_v1_interface, false, WP_SESSION_MANAGER_GET_SESSION, "get_session"},

            {&xdg_session_v1_interface, false, WP_SESSION_DESTROY, "destroy"},
            {&xdg_session_v1_interface, false, WP_SESSION_REMOVE, "remove"},
            {&xdg_session_v1_interface, false, WP_SESSION_ADD_TOPLEVEL, "add_toplevel"},
            {&xdg_session_v1_interface, false, WP_SESSION_RESTORE_TOPLEVEL, "restore_toplevel"},
            {&xdg_session_v1_interface, false, WP_SESSION_REMOVE_TOPLEVEL, "remove_toplevel"},
            {&xdg_session_v1_interface, true, WP_SESSION_EV_CREATED, "created"},
            {&xdg_session_v1_interface, true, WP_SESSION_EV_RESTORED, "restored"},
            {&xdg_session_v1_interface, true, WP_SESSION_EV_REPLACED, "replaced"},

            {&xdg_toplevel_session_v1_interface, false, WP_TOPLEVEL_SESSION_DESTROY, "destroy"},
            {&xdg_toplevel_session_v1_interface, false, WP_TOPLEVEL_SESSION_RENAME, "rename"},
            {&xdg_toplevel_session_v1_interface, true, WP_TOPLEVEL_SESSION_EV_RESTORED, "restored"},

            {&zwp_linux_dmabuf_v1_interface, false, WP_DMABUF_DESTROY, "destroy"},
            {&zwp_linux_dmabuf_v1_interface, false, WP_DMABUF_CREATE_PARAMS, "create_params"},
            {&zwp_linux_dmabuf_v1_interface, false, WP_DMABUF_GET_DEFAULT_FEEDBACK, "get_default_feedback"},
            {&zwp_linux_dmabuf_v1_interface, false, WP_DMABUF_GET_SURFACE_FEEDBACK, "get_surface_feedback"},
            {&zwp_linux_dmabuf_v1_interface, true, WP_DMABUF_EV_FORMAT, "format"},
            {&zwp_linux_dmabuf_v1_interface, true, WP_DMABUF_EV_MODIFIER, "modifier"},
            {&zwp_linux_buffer_params_v1_interface, false, WP_DMABUF_PARAMS_DESTROY, "destroy"},
            {&zwp_linux_buffer_params_v1_interface, false, WP_DMABUF_PARAMS_ADD, "add"},
            {&zwp_linux_buffer_params_v1_interface, false, WP_DMABUF_PARAMS_CREATE, "create"},
            {&zwp_linux_buffer_params_v1_interface, false, WP_DMABUF_PARAMS_CREATE_IMMED, "create_immed"},
            {&zwp_linux_buffer_params_v1_interface, false,
             WP_DMABUF_PARAMS_SET_SAMPLING_DEVICE, "set_sampling_device"},
            {&zwp_linux_buffer_params_v1_interface, true, WP_DMABUF_PARAMS_EV_CREATED, "created"},
            {&zwp_linux_buffer_params_v1_interface, true, WP_DMABUF_PARAMS_EV_FAILED, "failed"},
            {&zwp_linux_dmabuf_feedback_v1_interface, false, WP_DMABUF_FEEDBACK_DESTROY, "destroy"},
            {&zwp_linux_dmabuf_feedback_v1_interface, true, WP_DMABUF_FEEDBACK_EV_DONE, "done"},
            {&zwp_linux_dmabuf_feedback_v1_interface, true,
             WP_DMABUF_FEEDBACK_EV_FORMAT_TABLE, "format_table"},
            {&zwp_linux_dmabuf_feedback_v1_interface, true,
             WP_DMABUF_FEEDBACK_EV_MAIN_DEVICE, "main_device"},
            {&zwp_linux_dmabuf_feedback_v1_interface, true,
             WP_DMABUF_FEEDBACK_EV_TRANCHE_DONE, "tranche_done"},
            {&zwp_linux_dmabuf_feedback_v1_interface, true,
             WP_DMABUF_FEEDBACK_EV_TRANCHE_TARGET_DEVICE, "tranche_target_device"},
            {&zwp_linux_dmabuf_feedback_v1_interface, true,
             WP_DMABUF_FEEDBACK_EV_TRANCHE_FORMATS, "tranche_formats"},
            {&zwp_linux_dmabuf_feedback_v1_interface, true,
             WP_DMABUF_FEEDBACK_EV_TRANCHE_FLAGS, "tranche_flags"},

            {&wp_linux_drm_syncobj_manager_v1_interface, false,
             WP_SYNCOBJ_MANAGER_DESTROY, "destroy"},
            {&wp_linux_drm_syncobj_manager_v1_interface, false,
             WP_SYNCOBJ_MANAGER_GET_SURFACE, "get_surface"},
            {&wp_linux_drm_syncobj_manager_v1_interface, false,
             WP_SYNCOBJ_MANAGER_IMPORT_TIMELINE, "import_timeline"},
            {&wp_linux_drm_syncobj_timeline_v1_interface, false,
             WP_SYNCOBJ_TIMELINE_DESTROY, "destroy"},
            {&wp_linux_drm_syncobj_surface_v1_interface, false,
             WP_SYNCOBJ_SURFACE_DESTROY, "destroy"},
            {&wp_linux_drm_syncobj_surface_v1_interface, false,
             WP_SYNCOBJ_SURFACE_SET_ACQUIRE_POINT, "set_acquire_point"},
            {&wp_linux_drm_syncobj_surface_v1_interface, false,
             WP_SYNCOBJ_SURFACE_SET_RELEASE_POINT, "set_release_point"},

            {&wp_fifo_manager_v1_interface, false, WP_FIFO_MANAGER_DESTROY, "destroy"},
            {&wp_fifo_manager_v1_interface, false, WP_FIFO_MANAGER_GET_FIFO, "get_fifo"},
            {&wp_fifo_v1_interface, false, WP_FIFO_SET_BARRIER, "set_barrier"},
            {&wp_fifo_v1_interface, false, WP_FIFO_WAIT_BARRIER, "wait_barrier"},
            {&wp_fifo_v1_interface, false, WP_FIFO_DESTROY, "destroy"},
    };

    for (size_t i = 0; i < sizeof(checks) / sizeof(checks[0]); i++) {
        const struct OpcodeCheck *check = &checks[i];
        int count = check->event ? check->interface->event_count
                                 : check->interface->method_count;
        const struct wl_message *messages = check->event
                                                    ? check->interface->events
                                                    : check->interface->methods;

        if (check->opcode >= count ||
            strcmp(messages[check->opcode].name, check->name) != 0) {
            NSLog(@"Wayland backend: opcode %d of %s.%s doesn't match the "
                  @"protocol tables",
                  check->opcode, check->interface->name, check->name);
            return false;
        }
    }
    return true;
}

struct wl_proxy *WaylandMarshal(struct wl_proxy *proxy, uint32_t opcode,
                                const struct wl_interface *interface,
                                uint32_t flags, union wl_argument *args)
{
    return WL.wl_proxy_marshal_array_flags(proxy, opcode, interface,
                                           WL.wl_proxy_get_version(proxy),
                                           flags, args);
}

int WaylandCreateAnonymousFile(size_t size) {
    int fd = -1;

    if (WL.memfd_create != NULL)
        fd = WL.memfd_create("darling-wayland-shm", 1 /* MFD_CLOEXEC */);

    if (fd < 0 && _elfcalls->shm_open != NULL) {
        static unsigned counter;
        char name[64];

        for (int attempt = 0; fd < 0 && attempt < 16; attempt++) {
            snprintf(name, sizeof(name), "/darling-wayland-%d-%u", getpid(),
                     counter++);
            // shm_open runs natively, so these are the Linux values of
            // O_RDWR | O_CREAT | O_EXCL | O_CLOEXEC.
            fd = ELFCALL(_elfcalls, shm_open)(name, 02 | 0100 | 0200 | 02000000, 0600);
        }
        if (fd >= 0)
            ELFCALL(_elfcalls, shm_unlink)(name);
    }

    if (fd < 0) {
        NSLog(@"Wayland backend: neither memfd_create nor shm_open gave shared "
              @"memory");
        return -1;
    }

    if (ftruncate(fd, (off_t) size) != 0) {
        NSLog(@"Wayland backend: cannot size shared memory to %zu bytes: %s", size,
              strerror(errno));
        close(fd);
        return -1;
    }
    return fd;
}

struct wl_proxy *WaylandCreateARGBBuffer(struct wl_proxy *shm, const void *pixels, size_t length,
                                         int32_t width, int32_t height) {
    if (shm == NULL || pixels == NULL || width < 1 || height < 1 || width > INT32_MAX / 4 ||
        height > INT32_MAX / (width * 4) || length != (size_t) width * (size_t) height * 4)
        return NULL;
    int fd = WaylandCreateAnonymousFile(length);
    if (fd < 0)
        return NULL;
    void *data = mmap(NULL, length, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    if (data == MAP_FAILED) {
        close(fd);
        return NULL;
    }
    memcpy(data, pixels, length);
    // Immutable storage: the queued request owns a duplicate of fd and the compositor keeps its mapping. The
    // pixels of a buffer in use are never rewritten.
    munmap(data, length);
    union wl_argument poolArgs[3] = {{.o = NULL}, {.h = fd}, {.i = (int32_t) length}};
    struct wl_proxy *pool = WaylandMarshal(shm, WP_SHM_CREATE_POOL, &wl_shm_pool_interface, 0, poolArgs);
    close(fd);
    if (pool == NULL)
        return NULL;
    union wl_argument bufferArgs[6] = {{.o = NULL}, {.i = 0}, {.i = width}, {.i = height},
                                       {.i = width * 4}, {.u = WP_SHM_FORMAT_ARGB8888}};
    struct wl_proxy *buffer = WaylandMarshal(pool, WP_SHM_POOL_CREATE_BUFFER, &wl_buffer_interface, 0, bufferArgs);
    union wl_argument none[1] = {{.o = NULL}};
    WaylandMarshal(pool, WP_SHM_POOL_DESTROY, NULL, WL_MARSHAL_FLAG_DESTROY, none);
    return buffer;
}

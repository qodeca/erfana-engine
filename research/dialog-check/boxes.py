"""Prints the title of each VISIBLE X11 window whose title starts with BOX-. Needs only libX11 and DISPLAY."""
import ctypes as c

x = c.CDLL('libX11.so.6')
Window, Display = c.c_ulong, c.c_void_p
IS_VIEWABLE = 2


class Attributes(c.Structure):  # XWindowAttributes
    _fields_ = [('x', c.c_int), ('y', c.c_int), ('width', c.c_int), ('height', c.c_int), ('border_width', c.c_int),
                ('depth', c.c_int), ('visual', c.c_void_p), ('root', Window), ('c_class', c.c_int),
                ('bit_gravity', c.c_int), ('win_gravity', c.c_int), ('backing_store', c.c_int),
                ('backing_planes', c.c_ulong), ('backing_pixel', c.c_ulong), ('save_under', c.c_int),
                ('colormap', c.c_ulong), ('map_installed', c.c_int), ('map_state', c.c_int),
                ('all_event_masks', c.c_long), ('your_event_mask', c.c_long), ('do_not_propagate_mask', c.c_long),
                ('override_redirect', c.c_int), ('screen', c.c_void_p)]


x.XOpenDisplay.restype = Display
x.XDefaultRootWindow.argtypes, x.XDefaultRootWindow.restype = [Display], Window
x.XQueryTree.argtypes = [Display, Window, c.POINTER(Window), c.POINTER(Window), c.POINTER(c.POINTER(Window)), c.POINTER(c.c_uint)]
x.XFetchName.argtypes = [Display, Window, c.POINTER(c.c_char_p)]
x.XGetWindowAttributes.argtypes = [Display, Window, c.POINTER(Attributes)]
# A window can close while we read the tree; Xlib's own handler would end this program then.
handler = c.CFUNCTYPE(c.c_int, Display, c.c_void_p)(lambda display, event: 0)
x.XSetErrorHandler(handler)

display = x.XOpenDisplay(None)
if not display:
    raise SystemExit('boxes.py: cannot open the X display')


def walk(window):
    name = c.c_char_p()
    if x.XFetchName(display, window, c.byref(name)) and name.value and name.value.startswith(b'BOX-'):
        attributes = Attributes()
        if x.XGetWindowAttributes(display, window, c.byref(attributes)) and attributes.map_state == IS_VIEWABLE:
            print(name.value.decode())
    root, parent, children, count = Window(), Window(), c.POINTER(Window)(), c.c_uint()
    if x.XQueryTree(display, window, c.byref(root), c.byref(parent), c.byref(children), c.byref(count)):
        for i in range(count.value):
            walk(children[i])


walk(x.XDefaultRootWindow(display))

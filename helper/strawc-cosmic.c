// strawc-cosmic: bridge between the COSMIC compositor and the dock.
//
// Streams the window / workspace / output state as one JSON object per line
// on stdout (a fresh snapshot after every change), and reads commands from
// stdin, one per line:
//
//   activate <window-id>         focus (and un-minimize) a window
//   close <window-id>            ask a window to close
//   minimize <window-id> | unminimize <window-id>
//   workspace <workspace-id>     switch to a workspace
//   newworkspace [output]        jump to an empty workspace on that output
//                                (empty = the output of the focused window)
//
// Protocols: ext_foreign_toplevel_list_v1 + zcosmic_toplevel_info_v1 (state,
// geometry, output, workspace), zcosmic_toplevel_manager_v1 (actions),
// ext_workspace_manager_v1 (workspaces), zxdg_output_manager_v1 (layout).

#define _GNU_SOURCE
#include <errno.h>
#include <poll.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <wayland-client.h>

#include "cosmic-toplevel-info-unstable-v1-client-protocol.h"
#include "cosmic-toplevel-management-unstable-v1-client-protocol.h"
#include "ext-foreign-toplevel-list-v1-client-protocol.h"
#include "ext-workspace-v1-client-protocol.h"
#include "xdg-output-unstable-v1-client-protocol.h"

#define LIST_FOREACH(type, it, head) for (type *it = (head); it; it = it->next)

struct output {
  struct output *next;
  struct wl_output *wl;
  struct zxdg_output_v1 *xdg;
  uint32_t global;
  char *name;
  char *description;
  int32_t x, y, w, h;
};

struct group;

struct workspace {
  struct workspace *next;
  struct ext_workspace_handle_v1 *handle;
  struct group *group;
  uint32_t serial;
  char *id;
  char *name;
  uint32_t state;
  int32_t coord;
};

struct group {
  struct group *next;
  struct ext_workspace_group_handle_v1 *handle;
  struct output *output;
};

struct toplevel {
  struct toplevel *next;
  struct ext_foreign_toplevel_handle_v1 *ext;
  struct zcosmic_toplevel_handle_v1 *cosmic;
  uint32_t serial;
  char *app_id;
  char *title;
  struct output *output;
  struct workspace *workspace;
  int32_t x, y, w, h;
  bool activated, minimized, maximized, fullscreen, sticky;
  uint64_t focus_tick;  // last time it became active, for focus history
};

static struct wl_display *display;
static struct wl_registry *registry;
static struct wl_seat *seat;
static struct ext_foreign_toplevel_list_v1 *toplevel_list;
static struct zcosmic_toplevel_info_v1 *cosmic_info;
static struct zcosmic_toplevel_manager_v1 *cosmic_manager;
static struct ext_workspace_manager_v1 *workspace_manager;
static struct zxdg_output_manager_v1 *xdg_output_manager;

static struct output *outputs;
static struct group *groups;
static struct workspace *workspaces;
static struct toplevel *toplevels;
static uint32_t next_serial = 1;
static uint64_t focus_clock = 1;
static bool dirty = true;

static void set_str(char **dst, const char *src) {
  free(*dst);
  *dst = strdup(src ? src : "");
  dirty = true;
}

static struct output *output_for(struct wl_output *wl) {
  LIST_FOREACH(struct output, o, outputs) if (o->wl == wl) return o;
  return NULL;
}

static struct workspace *workspace_for(struct ext_workspace_handle_v1 *h) {
  LIST_FOREACH(struct workspace, w, workspaces) if (w->handle == h) return w;
  return NULL;
}

// --------------------------------------------------------------- JSON out

static void json_str(FILE *f, const char *s) {
  fputc('"', f);
  for (const unsigned char *p = (const unsigned char *)(s ? s : ""); *p; p++) {
    switch (*p) {
    case '"': fputs("\\\"", f); break;
    case '\\': fputs("\\\\", f); break;
    case '\n': fputs("\\n", f); break;
    case '\r': fputs("\\r", f); break;
    case '\t': fputs("\\t", f); break;
    default:
      if (*p < 0x20) fprintf(f, "\\u%04x", *p);
      else fputc(*p, f);
    }
  }
  fputc('"', f);
}

static const char *output_name(struct output *o) { return o && o->name ? o->name : ""; }

static struct workspace *active_workspace_on(struct output *o) {
  LIST_FOREACH(struct workspace, w, workspaces)
    if (w->group && w->group->output == o && (w->state & EXT_WORKSPACE_HANDLE_V1_STATE_ACTIVE)) return w;
  return NULL;
}

static void emit(void) {
  if (!dirty) return;
  dirty = false;

  // Focus history rank: 0 = most recently focused.
  int count = 0;
  LIST_FOREACH(struct toplevel, t, toplevels) count++;

  FILE *f = stdout;
  fputs("{\"outputs\":[", f);
  bool first = true;
  LIST_FOREACH(struct output, o, outputs) {
    if (!o->name) continue;
    struct workspace *aw = active_workspace_on(o);
    fprintf(f, "%s{\"name\":", first ? "" : ",");
    json_str(f, o->name);
    fputs(",\"description\":", f);
    json_str(f, o->description);
    fprintf(f, ",\"x\":%d,\"y\":%d,\"width\":%d,\"height\":%d,\"activeWorkspace\":%u}",
            o->x, o->y, o->w, o->h, aw ? aw->serial : 0);
    first = false;
  }

  fputs("],\"workspaces\":[", f);
  first = true;
  LIST_FOREACH(struct workspace, w, workspaces) {
    int windows = 0;
    LIST_FOREACH(struct toplevel, t, toplevels) if (t->workspace == w) windows++;
    fprintf(f, "%s{\"id\":%u,\"name\":", first ? "" : ",", w->serial);
    json_str(f, w->name && *w->name ? w->name : w->id);
    fputs(",\"output\":", f);
    json_str(f, output_name(w->group ? w->group->output : NULL));
    fprintf(f, ",\"coord\":%d,\"active\":%s,\"urgent\":%s,\"hidden\":%s,\"windows\":%d}", w->coord,
            (w->state & EXT_WORKSPACE_HANDLE_V1_STATE_ACTIVE) ? "true" : "false",
            (w->state & EXT_WORKSPACE_HANDLE_V1_STATE_URGENT) ? "true" : "false",
            (w->state & EXT_WORKSPACE_HANDLE_V1_STATE_HIDDEN) ? "true" : "false", windows);
    first = false;
  }

  fputs("],\"windows\":[", f);
  first = true;
  LIST_FOREACH(struct toplevel, t, toplevels) {
    if (!t->cosmic) continue;
    int rank = 0;
    LIST_FOREACH(struct toplevel, u, toplevels) if (u != t && u->focus_tick > t->focus_tick) rank++;
    int32_t gx = t->x + (t->output ? t->output->x : 0);
    int32_t gy = t->y + (t->output ? t->output->y : 0);
    fprintf(f, "%s{\"address\":\"%x\",\"class\":", first ? "" : ",", t->serial);
    json_str(f, t->app_id);
    fputs(",\"title\":", f);
    json_str(f, t->title);
    fputs(",\"monitor\":", f);
    json_str(f, output_name(t->output));
    fprintf(f, ",\"workspace\":{\"id\":%u,\"name\":", t->workspace ? t->workspace->serial : 0);
    json_str(f, t->workspace ? (t->workspace->name && *t->workspace->name ? t->workspace->name : t->workspace->id) : "");
    fprintf(f, "},\"at\":[%d,%d],\"size\":[%d,%d],\"focusHistoryID\":%d,"
               "\"activated\":%s,\"minimized\":%s,\"maximized\":%s,\"fullscreen\":%s,\"sticky\":%s}",
            gx, gy, t->w, t->h, t->focus_tick ? rank : count + rank,
            t->activated ? "true" : "false", t->minimized ? "true" : "false",
            t->maximized ? "true" : "false", t->fullscreen ? "true" : "false",
            t->sticky ? "true" : "false");
    first = false;
  }
  fputs("]}\n", f);
  fflush(f);
}

// ---------------------------------------------------------------- outputs

static void xdg_output_logical_position(void *data, struct zxdg_output_v1 *x, int32_t px, int32_t py) {
  struct output *o = data;
  o->x = px; o->y = py; dirty = true;
}
static void xdg_output_logical_size(void *data, struct zxdg_output_v1 *x, int32_t w, int32_t h) {
  struct output *o = data;
  o->w = w; o->h = h; dirty = true;
}
static void xdg_output_done(void *data, struct zxdg_output_v1 *x) {}
static void xdg_output_name(void *data, struct zxdg_output_v1 *x, const char *name) {
  struct output *o = data;
  if (!o->name) set_str(&o->name, name);
}
static void xdg_output_description(void *data, struct zxdg_output_v1 *x, const char *d) {
  struct output *o = data;
  if (!o->description) set_str(&o->description, d);
}
static const struct zxdg_output_v1_listener xdg_output_listener = {
  xdg_output_logical_position, xdg_output_logical_size, xdg_output_done, xdg_output_name,
  xdg_output_description,
};

static void wl_output_geometry(void *d, struct wl_output *o, int32_t x, int32_t y, int32_t pw, int32_t ph,
                               int32_t sub, const char *make, const char *model, int32_t tr) {}
static void wl_output_mode(void *d, struct wl_output *o, uint32_t fl, int32_t w, int32_t h, int32_t r) {}
static void wl_output_done(void *d, struct wl_output *o) {}
static void wl_output_scale(void *d, struct wl_output *o, int32_t s) {}
static void wl_output_name(void *data, struct wl_output *wl, const char *name) {
  struct output *o = data;
  set_str(&o->name, name);
}
static void wl_output_description(void *data, struct wl_output *wl, const char *d) {
  struct output *o = data;
  set_str(&o->description, d);
}
static const struct wl_output_listener wl_output_listener = {
  wl_output_geometry, wl_output_mode, wl_output_done, wl_output_scale, wl_output_name,
  wl_output_description,
};

static void setup_xdg_output(struct output *o) {
  if (!xdg_output_manager || o->xdg) return;
  o->xdg = zxdg_output_manager_v1_get_xdg_output(xdg_output_manager, o->wl);
  zxdg_output_v1_add_listener(o->xdg, &xdg_output_listener, o);
}

// ------------------------------------------------------------- workspaces

static void ws_id(void *data, struct ext_workspace_handle_v1 *h, const char *id) {
  set_str(&((struct workspace *)data)->id, id);
}
static void ws_name(void *data, struct ext_workspace_handle_v1 *h, const char *name) {
  set_str(&((struct workspace *)data)->name, name);
}
static void ws_coordinates(void *data, struct ext_workspace_handle_v1 *h, struct wl_array *coords) {
  struct workspace *w = data;
  uint32_t *c = coords->data;
  w->coord = coords->size >= sizeof(uint32_t) ? (int32_t)c[0] : 0;
  dirty = true;
}
static void ws_state(void *data, struct ext_workspace_handle_v1 *h, uint32_t state) {
  ((struct workspace *)data)->state = state;
  dirty = true;
}
static void ws_capabilities(void *data, struct ext_workspace_handle_v1 *h, uint32_t caps) {}
static void ws_removed(void *data, struct ext_workspace_handle_v1 *h) {
  struct workspace *w = data;
  for (struct workspace **p = &workspaces; *p; p = &(*p)->next)
    if (*p == w) { *p = w->next; break; }
  LIST_FOREACH(struct toplevel, t, toplevels) if (t->workspace == w) t->workspace = NULL;
  ext_workspace_handle_v1_destroy(h);
  free(w->id); free(w->name); free(w);
  dirty = true;
}
static const struct ext_workspace_handle_v1_listener ws_listener = {
  ws_id, ws_name, ws_coordinates, ws_state, ws_capabilities, ws_removed,
};

static void group_capabilities(void *data, struct ext_workspace_group_handle_v1 *g, uint32_t caps) {}
static void group_output_enter(void *data, struct ext_workspace_group_handle_v1 *g, struct wl_output *wl) {
  ((struct group *)data)->output = output_for(wl);
  dirty = true;
}
static void group_output_leave(void *data, struct ext_workspace_group_handle_v1 *g, struct wl_output *wl) {
  struct group *gr = data;
  if (gr->output && gr->output->wl == wl) gr->output = NULL;
  dirty = true;
}
static void group_workspace_enter(void *data, struct ext_workspace_group_handle_v1 *g,
                                  struct ext_workspace_handle_v1 *h) {
  struct workspace *w = workspace_for(h);
  if (w) w->group = data;
  dirty = true;
}
static void group_workspace_leave(void *data, struct ext_workspace_group_handle_v1 *g,
                                  struct ext_workspace_handle_v1 *h) {
  struct workspace *w = workspace_for(h);
  if (w && w->group == data) w->group = NULL;
  dirty = true;
}
static void group_removed(void *data, struct ext_workspace_group_handle_v1 *g) {
  struct group *gr = data;
  for (struct group **p = &groups; *p; p = &(*p)->next)
    if (*p == gr) { *p = gr->next; break; }
  LIST_FOREACH(struct workspace, w, workspaces) if (w->group == gr) w->group = NULL;
  ext_workspace_group_handle_v1_destroy(g);
  free(gr);
  dirty = true;
}
static const struct ext_workspace_group_handle_v1_listener group_listener = {
  group_capabilities, group_output_enter, group_output_leave, group_workspace_enter,
  group_workspace_leave, group_removed,
};

static void wm_workspace_group(void *data, struct ext_workspace_manager_v1 *m,
                               struct ext_workspace_group_handle_v1 *g) {
  struct group *gr = calloc(1, sizeof *gr);
  gr->handle = g;
  gr->next = groups;
  groups = gr;
  ext_workspace_group_handle_v1_add_listener(g, &group_listener, gr);
}
static void wm_workspace(void *data, struct ext_workspace_manager_v1 *m, struct ext_workspace_handle_v1 *h) {
  struct workspace *w = calloc(1, sizeof *w);
  w->handle = h;
  w->serial = next_serial++;
  // Append, so the list keeps the compositor's order.
  struct workspace **p = &workspaces;
  while (*p) p = &(*p)->next;
  *p = w;
  ext_workspace_handle_v1_add_listener(h, &ws_listener, w);
}
static void wm_done(void *data, struct ext_workspace_manager_v1 *m) { dirty = true; }
static void wm_finished(void *data, struct ext_workspace_manager_v1 *m) {}
static const struct ext_workspace_manager_v1_listener wm_listener = {
  wm_workspace_group, wm_workspace, wm_done, wm_finished,
};

// -------------------------------------------------------------- toplevels

static void cosmic_closed(void *d, struct zcosmic_toplevel_handle_v1 *h) {}
static void cosmic_done(void *d, struct zcosmic_toplevel_handle_v1 *h) {}
static void cosmic_title(void *d, struct zcosmic_toplevel_handle_v1 *h, const char *t) {}
static void cosmic_app_id(void *d, struct zcosmic_toplevel_handle_v1 *h, const char *a) {}
static void cosmic_output_enter(void *data, struct zcosmic_toplevel_handle_v1 *h, struct wl_output *wl) {
  ((struct toplevel *)data)->output = output_for(wl);
  dirty = true;
}
static void cosmic_output_leave(void *data, struct zcosmic_toplevel_handle_v1 *h, struct wl_output *wl) {
  struct toplevel *t = data;
  if (t->output && t->output->wl == wl) t->output = NULL;
  dirty = true;
}
static void cosmic_workspace_enter(void *d, struct zcosmic_toplevel_handle_v1 *h,
                                   struct zcosmic_workspace_handle_v1 *w) {}
static void cosmic_workspace_leave(void *d, struct zcosmic_toplevel_handle_v1 *h,
                                   struct zcosmic_workspace_handle_v1 *w) {}
static void cosmic_state(void *data, struct zcosmic_toplevel_handle_v1 *h, struct wl_array *state) {
  struct toplevel *t = data;
  bool was_active = t->activated;
  t->activated = t->minimized = t->maximized = t->fullscreen = t->sticky = false;
  uint32_t *s;
  wl_array_for_each(s, state) {
    switch (*s) {
    case ZCOSMIC_TOPLEVEL_HANDLE_V1_STATE_ACTIVATED: t->activated = true; break;
    case ZCOSMIC_TOPLEVEL_HANDLE_V1_STATE_MINIMIZED: t->minimized = true; break;
    case ZCOSMIC_TOPLEVEL_HANDLE_V1_STATE_MAXIMIZED: t->maximized = true; break;
    case ZCOSMIC_TOPLEVEL_HANDLE_V1_STATE_FULLSCREEN: t->fullscreen = true; break;
    case ZCOSMIC_TOPLEVEL_HANDLE_V1_STATE_STICKY: t->sticky = true; break;
    }
  }
  if (t->activated && !was_active) t->focus_tick = focus_clock++;
  dirty = true;
}
static void cosmic_geometry(void *data, struct zcosmic_toplevel_handle_v1 *h, struct wl_output *wl,
                            int32_t x, int32_t y, int32_t w, int32_t hh) {
  struct toplevel *t = data;
  struct output *o = output_for(wl);
  if (o) t->output = o;
  t->x = x; t->y = y; t->w = w; t->h = hh;
  dirty = true;
}
static void cosmic_ext_workspace_enter(void *data, struct zcosmic_toplevel_handle_v1 *h,
                                       struct ext_workspace_handle_v1 *w) {
  ((struct toplevel *)data)->workspace = workspace_for(w);
  dirty = true;
}
static void cosmic_ext_workspace_leave(void *data, struct zcosmic_toplevel_handle_v1 *h,
                                       struct ext_workspace_handle_v1 *w) {
  struct toplevel *t = data;
  if (t->workspace && t->workspace->handle == w) t->workspace = NULL;
  dirty = true;
}
static const struct zcosmic_toplevel_handle_v1_listener cosmic_listener = {
  cosmic_closed, cosmic_done, cosmic_title, cosmic_app_id, cosmic_output_enter, cosmic_output_leave,
  cosmic_workspace_enter, cosmic_workspace_leave, cosmic_state, cosmic_geometry,
  cosmic_ext_workspace_enter, cosmic_ext_workspace_leave,
};

static void ext_closed(void *data, struct ext_foreign_toplevel_handle_v1 *h) {
  struct toplevel *t = data;
  for (struct toplevel **p = &toplevels; *p; p = &(*p)->next)
    if (*p == t) { *p = t->next; break; }
  if (t->cosmic) zcosmic_toplevel_handle_v1_destroy(t->cosmic);
  ext_foreign_toplevel_handle_v1_destroy(h);
  free(t->app_id); free(t->title); free(t);
  dirty = true;
}
static void ext_done(void *data, struct ext_foreign_toplevel_handle_v1 *h) { dirty = true; }
static void ext_title(void *data, struct ext_foreign_toplevel_handle_v1 *h, const char *title) {
  set_str(&((struct toplevel *)data)->title, title);
}
static void ext_app_id(void *data, struct ext_foreign_toplevel_handle_v1 *h, const char *app_id) {
  set_str(&((struct toplevel *)data)->app_id, app_id);
}
static void ext_identifier(void *data, struct ext_foreign_toplevel_handle_v1 *h, const char *id) {}
static const struct ext_foreign_toplevel_handle_v1_listener ext_listener = {
  ext_closed, ext_done, ext_title, ext_app_id, ext_identifier,
};

static void list_toplevel(void *data, struct ext_foreign_toplevel_list_v1 *l,
                          struct ext_foreign_toplevel_handle_v1 *h) {
  struct toplevel *t = calloc(1, sizeof *t);
  t->ext = h;
  t->serial = next_serial++;
  struct toplevel **p = &toplevels;
  while (*p) p = &(*p)->next;
  *p = t;
  ext_foreign_toplevel_handle_v1_add_listener(h, &ext_listener, t);
  if (cosmic_info) {
    t->cosmic = zcosmic_toplevel_info_v1_get_cosmic_toplevel(cosmic_info, h);
    zcosmic_toplevel_handle_v1_add_listener(t->cosmic, &cosmic_listener, t);
  }
}
static void list_finished(void *data, struct ext_foreign_toplevel_list_v1 *l) {}
static const struct ext_foreign_toplevel_list_v1_listener list_listener = { list_toplevel, list_finished };

static void info_toplevel(void *d, struct zcosmic_toplevel_info_v1 *i, struct zcosmic_toplevel_handle_v1 *h) {}
static void info_finished(void *d, struct zcosmic_toplevel_info_v1 *i) {}
static void info_done(void *d, struct zcosmic_toplevel_info_v1 *i) { dirty = true; }
static const struct zcosmic_toplevel_info_v1_listener info_listener = { info_toplevel, info_finished, info_done };

static void manager_capabilities(void *d, struct zcosmic_toplevel_manager_v1 *m, struct wl_array *c) {}
static const struct zcosmic_toplevel_manager_v1_listener manager_listener = { manager_capabilities };

// --------------------------------------------------------------- registry

static void reg_global(void *data, struct wl_registry *r, uint32_t name, const char *iface, uint32_t version) {
#define MIN(a, b) ((a) < (b) ? (a) : (b))
  if (!strcmp(iface, wl_output_interface.name)) {
    struct output *o = calloc(1, sizeof *o);
    o->global = name;
    o->wl = wl_registry_bind(r, name, &wl_output_interface, MIN(version, 4));
    wl_output_add_listener(o->wl, &wl_output_listener, o);
    struct output **p = &outputs;
    while (*p) p = &(*p)->next;
    *p = o;
    setup_xdg_output(o);
  } else if (!strcmp(iface, wl_seat_interface.name) && !seat) {
    seat = wl_registry_bind(r, name, &wl_seat_interface, 1);
  } else if (!strcmp(iface, ext_foreign_toplevel_list_v1_interface.name)) {
    toplevel_list = wl_registry_bind(r, name, &ext_foreign_toplevel_list_v1_interface, 1);
  } else if (!strcmp(iface, zcosmic_toplevel_info_v1_interface.name) && version >= 3) {
    cosmic_info = wl_registry_bind(r, name, &zcosmic_toplevel_info_v1_interface, 3);
  } else if (!strcmp(iface, zcosmic_toplevel_manager_v1_interface.name)) {
    cosmic_manager = wl_registry_bind(r, name, &zcosmic_toplevel_manager_v1_interface, MIN(version, 4));
    zcosmic_toplevel_manager_v1_add_listener(cosmic_manager, &manager_listener, NULL);
  } else if (!strcmp(iface, ext_workspace_manager_v1_interface.name)) {
    workspace_manager = wl_registry_bind(r, name, &ext_workspace_manager_v1_interface, 1);
    ext_workspace_manager_v1_add_listener(workspace_manager, &wm_listener, NULL);
  } else if (!strcmp(iface, zxdg_output_manager_v1_interface.name)) {
    xdg_output_manager = wl_registry_bind(r, name, &zxdg_output_manager_v1_interface, MIN(version, 3));
    LIST_FOREACH(struct output, o, outputs) setup_xdg_output(o);
  }
}

static void reg_global_remove(void *data, struct wl_registry *r, uint32_t name) {
  for (struct output **p = &outputs; *p; p = &(*p)->next) {
    struct output *o = *p;
    if (o->global != name) continue;
    *p = o->next;
    LIST_FOREACH(struct toplevel, t, toplevels) if (t->output == o) t->output = NULL;
    LIST_FOREACH(struct group, g, groups) if (g->output == o) g->output = NULL;
    if (o->xdg) zxdg_output_v1_destroy(o->xdg);
    wl_output_release(o->wl);
    free(o->name); free(o->description); free(o);
    dirty = true;
    return;
  }
}

static const struct wl_registry_listener registry_listener = { reg_global, reg_global_remove };

// --------------------------------------------------------------- commands

static struct toplevel *toplevel_by_id(const char *arg) {
  unsigned long id = strtoul(arg, NULL, 16);
  LIST_FOREACH(struct toplevel, t, toplevels) if (t->serial == id) return t;
  return NULL;
}

static struct output *focused_output(void) {
  struct toplevel *best = NULL;
  LIST_FOREACH(struct toplevel, t, toplevels)
    if (t->output && (!best || t->focus_tick > best->focus_tick)) best = t;
  return best ? best->output : outputs;
}

static void new_workspace(const char *name) {
  struct output *o = NULL;
  if (name && *name) LIST_FOREACH(struct output, it, outputs) if (it->name && !strcmp(it->name, name)) o = it;
  if (!o) o = focused_output();
  if (!o) return;

  // First workspace on that output without windows (COSMIC keeps an empty
  // one at the end when workspaces are dynamic). Otherwise ask for a new one.
  struct workspace *target = NULL;
  LIST_FOREACH(struct workspace, w, workspaces) {
    if (!w->group || w->group->output != o) continue;
    bool empty = true;
    LIST_FOREACH(struct toplevel, t, toplevels) if (t->workspace == w && !t->sticky) { empty = false; break; }
    if (empty && (!target || w->coord < target->coord)) target = w;
  }
  if (target) {
    ext_workspace_handle_v1_activate(target->handle);
  } else {
    LIST_FOREACH(struct group, g, groups)
      if (g->output == o) { ext_workspace_group_handle_v1_create_workspace(g->handle, ""); break; }
  }
  ext_workspace_manager_v1_commit(workspace_manager);
}

static void run_command(char *line) {
  char *cmd = strtok(line, " \t\r\n");
  char *arg = strtok(NULL, "\r\n");
  if (!cmd) return;
  if (arg) while (*arg == ' ' || *arg == '\t') arg++;

  if (!strcmp(cmd, "newworkspace")) { if (workspace_manager) new_workspace(arg); return; }
  if (!strcmp(cmd, "workspace")) {
    if (!workspace_manager || !arg) return;
    unsigned long id = strtoul(arg, NULL, 10);
    LIST_FOREACH(struct workspace, w, workspaces)
      if (w->serial == id) { ext_workspace_handle_v1_activate(w->handle); ext_workspace_manager_v1_commit(workspace_manager); }
    return;
  }
  if (!strcmp(cmd, "dump")) { dirty = true; return; }

  if (!arg || !cosmic_manager) return;
  struct toplevel *t = toplevel_by_id(arg);
  if (!t || !t->cosmic) return;
  if (!strcmp(cmd, "activate")) {
    if (t->minimized) zcosmic_toplevel_manager_v1_unset_minimized(cosmic_manager, t->cosmic);
    if (seat) zcosmic_toplevel_manager_v1_activate(cosmic_manager, t->cosmic, seat);
  } else if (!strcmp(cmd, "close")) {
    zcosmic_toplevel_manager_v1_close(cosmic_manager, t->cosmic);
  } else if (!strcmp(cmd, "minimize")) {
    zcosmic_toplevel_manager_v1_set_minimized(cosmic_manager, t->cosmic);
  } else if (!strcmp(cmd, "unminimize")) {
    zcosmic_toplevel_manager_v1_unset_minimized(cosmic_manager, t->cosmic);
  }
}

int main(void) {
  display = wl_display_connect(NULL);
  if (!display) {
    fprintf(stderr, "strawc-cosmic: cannot connect to the Wayland display\n");
    return 1;
  }
  registry = wl_display_get_registry(display);
  wl_registry_add_listener(registry, &registry_listener, NULL);
  wl_display_roundtrip(display);

  if (!toplevel_list || !cosmic_info) {
    fprintf(stderr, "strawc-cosmic: compositor lacks ext_foreign_toplevel_list_v1 / zcosmic_toplevel_info_v1 v3\n");
    return 1;
  }
  zcosmic_toplevel_info_v1_add_listener(cosmic_info, &info_listener, NULL);
  ext_foreign_toplevel_list_v1_add_listener(toplevel_list, &list_listener, NULL);
  wl_display_roundtrip(display);
  wl_display_roundtrip(display);
  // The first snapshot goes out once the initial burst of events settles.

  char buf[4096];
  size_t used = 0;
  struct pollfd fds[2] = {
    { .fd = wl_display_get_fd(display), .events = POLLIN },
    { .fd = STDIN_FILENO, .events = POLLIN },
  };
  bool stdin_open = true;

  for (;;) {
    while (wl_display_prepare_read(display) != 0) wl_display_dispatch_pending(display);
    if (wl_display_flush(display) < 0 && errno != EAGAIN) break;

    // Coalesce bursts of events: emit once things go quiet for a moment.
    int timeout = dirty ? 30 : -1;
    int n = poll(fds, stdin_open ? 2 : 1, timeout);
    if (n < 0) {
      wl_display_cancel_read(display);
      if (errno == EINTR) continue;
      break;
    }
    if (fds[0].revents & POLLIN) {
      if (wl_display_read_events(display) < 0) break;
    } else {
      wl_display_cancel_read(display);
    }
    if (fds[0].revents & (POLLERR | POLLHUP)) break;
    if (wl_display_dispatch_pending(display) < 0) break;

    if (stdin_open && (fds[1].revents & (POLLIN | POLLHUP))) {
      if (used >= sizeof buf - 1) used = 0;  // overlong line, drop it
      ssize_t r = read(STDIN_FILENO, buf + used, sizeof buf - 1 - used);
      if (r <= 0) {
        stdin_open = false;  // the dock went away
        break;
      }
      used += (size_t)r;
      buf[used] = 0;
      char *start = buf, *nl;
      while ((nl = strchr(start, '\n'))) {
        *nl = 0;
        run_command(start);
        start = nl + 1;
      }
      used = strlen(start);
      memmove(buf, start, used);
      wl_display_flush(display);
    }
    if (n == 0) emit();
  }
  return 0;
}

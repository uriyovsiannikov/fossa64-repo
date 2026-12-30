// GIO local file monitor backend for Fossa64. The private subclass API
// comes from the same GLib release as the target libgio. Deliver changes
// on the context chosen by GIO, without creating an extra worker thread.
#include <gio/gio.h>
#include "glocalfilemonitor.h"
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <string.h>

typedef struct {
	GLocalFileMonitor parent;
	GSource *timer;
} FossaMonitor;

typedef GLocalFileMonitorClass FossaMonitorClass;

typedef struct {
	GFileMonitorSource *events;
	char *path;
	char *basename;
	gboolean directory;
	GHashTable *entries;
} Watch;

G_DEFINE_DYNAMIC_TYPE(FossaMonitor, fossa_monitor, G_TYPE_LOCAL_FILE_MONITOR)

static void
record(GHashTable *entries, const char *name, const struct stat *info)
{
	g_hash_table_insert(entries, g_strdup(name), g_memdup2(info, sizeof(*info)));
}

static GHashTable *
snapshot(Watch *watch)
{
	struct stat info;
	GHashTable *entries = g_hash_table_new_full(g_str_hash, g_str_equal, g_free, g_free);
	if (!watch->directory) {
		if (!stat(watch->path, &info))
			record(entries, watch->basename ? watch->basename : "", &info);
		else if (errno != ENOENT && errno != ENOTDIR)
			goto failed;
		return entries;
	}

	DIR *dir = opendir(watch->path);
	if (!dir) {
		if (errno == ENOENT || errno == ENOTDIR)
			return entries;
		goto failed;
	}
	for (;;) {
		errno = 0;
		struct dirent *entry = readdir(dir);
		if (!entry) {
			int error = errno;
			closedir(dir);
			if (error)
				goto failed;
			return entries;
		}
		if (!strcmp(entry->d_name, ".") || !strcmp(entry->d_name, ".."))
			continue;
		if (!fstatat(dirfd(dir), entry->d_name, &info, AT_SYMLINK_NOFOLLOW))
			record(entries, entry->d_name, &info);
		else if (errno != ENOENT) {
			closedir(dir);
			goto failed;
		}
	}
failed:
	// A temporary resource error is not a mass deletion.
	g_hash_table_unref(entries);
	return NULL;
}

static void
notify(Watch *watch, const char *name, GFileMonitorEvent event)
{
	g_file_monitor_source_handle_event(watch->events, event, *name ? name : NULL,
	    NULL, NULL, g_get_monotonic_time());
}

static gboolean
scan(gpointer data)
{
	Watch *watch = data;
	GHashTable *next = snapshot(watch);
	if (!next)
		return G_SOURCE_CONTINUE;
	if (watch->entries) {
		GHashTableIter iter;
		gpointer name, value;
		g_hash_table_iter_init(&iter, watch->entries);
		while (g_hash_table_iter_next(&iter, &name, &value)) {
			struct stat *old = value;
			struct stat *now = g_hash_table_lookup(next, name);
			if (!now)
				notify(watch, name, G_FILE_MONITOR_EVENT_DELETED);
			else if (old->st_ino != now->st_ino || old->st_size != now->st_size ||
			    old->st_mtim.tv_sec != now->st_mtim.tv_sec ||
			    old->st_mtim.tv_nsec != now->st_mtim.tv_nsec)
				notify(watch, name, G_FILE_MONITOR_EVENT_CHANGED);
			else if (old->st_mode != now->st_mode || old->st_uid != now->st_uid ||
			    old->st_gid != now->st_gid)
				notify(watch, name, G_FILE_MONITOR_EVENT_ATTRIBUTE_CHANGED);
		}
		g_hash_table_iter_init(&iter, next);
		while (g_hash_table_iter_next(&iter, &name, NULL))
			if (!g_hash_table_contains(watch->entries, name))
				notify(watch, name, G_FILE_MONITOR_EVENT_CREATED);
		g_hash_table_unref(watch->entries);
	}
	watch->entries = next;
	return G_SOURCE_CONTINUE;
}

static void
watch_free(gpointer data)
{
	Watch *watch = data;
	g_source_unref((GSource *)watch->events);
	g_clear_pointer(&watch->entries, g_hash_table_unref);
	g_free(watch->path);
	g_free(watch->basename);
	g_free(watch);
}

static void
start(GLocalFileMonitor *monitor, const char *dir, const char *base,
    const char *file, GFileMonitorSource *events)
{
	FossaMonitor *self = (FossaMonitor *)monitor;
	Watch *watch = g_new0(Watch, 1);
	watch->events = events;
	g_source_ref((GSource *)events);
	watch->directory = !base && !file;
	watch->basename = g_strdup(base);
	watch->path = base ? g_build_filename(dir, base, NULL) : g_strdup(file ? file : dir);
	watch->entries = snapshot(watch);
	self->timer = g_timeout_source_new_seconds(2);
	g_source_set_callback(self->timer, scan, watch, watch_free);
	g_source_attach(self->timer, g_source_get_context((GSource *)events));
}

static gboolean
cancel(GFileMonitor *monitor)
{
	FossaMonitor *self = (FossaMonitor *)monitor;
	if (self->timer) {
		g_source_destroy(self->timer);
		g_clear_pointer(&self->timer, g_source_unref);
	}
	return TRUE;
}

static gboolean
supported(void)
{
	return TRUE;
}

static void
fossa_monitor_class_init(FossaMonitorClass *klass)
{
	G_FILE_MONITOR_CLASS(klass)->cancel = cancel;
	klass->is_supported = supported;
	klass->start = start;
}

static void fossa_monitor_class_finalize(FossaMonitorClass *klass) { (void)klass; }
static void fossa_monitor_init(FossaMonitor *monitor) { (void)monitor; }

G_MODULE_EXPORT void
g_io_module_load(GIOModule *module)
{
	fossa_monitor_register_type(G_TYPE_MODULE(module));
	g_io_extension_point_implement(G_LOCAL_FILE_MONITOR_EXTENSION_POINT_NAME,
	    fossa_monitor_get_type(), "fossa64", 10);
}

G_MODULE_EXPORT void
g_io_module_unload(GIOModule *module)
{
	(void)module;
}

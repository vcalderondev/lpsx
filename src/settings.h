/* Settings store: <home>/settings.ini, "key=value" lines, no sections (docs/settings-design.md 4). */
#ifndef LUMEN_SETTINGS_H
#define LUMEN_SETTINGS_H

#define SETTINGS_MAX 64

int         settings_load(const char *home);             /* 0 ok, -1 missing (defaults) */
const char *settings_get(const char *key, const char *def);
int         settings_get_int(const char *key, int def, int lo, int hi);
void        settings_set(const char *key, const char *value);   /* marks dirty if changed */
void        settings_set_int(const char *key, int value);
int         settings_dirty(void);
int         settings_save(void);                          /* 0 ok, -1 error; clears dirty */
int         settings_fsync_dir(const char *dir);          /* fsync a folder (durable rename/mkdir) */
/* 1 when a system's games start in Lumen's own emulator (lumen-play), 0 in RetroArch.
 * runner, core, has_engine: its declaration's [launch]; a system that declares both a core
 * and an engine offers the choice, emulator.<id> = lumen | retroarch (default: its runner) */
int         settings_runs_native(const char *id, const char *runner, const char *core, int has_engine);

#endif

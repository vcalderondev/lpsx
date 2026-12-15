/* Ini files under a second name: <name>.ini.lpsx.
 *
 * Chrome on Windows refuses to create files named *.ini through the File System Access API,
 * so the web Library Manager writes every ini file of the stick (the release's systems/,
 * themes/, Game.ini, app.ini, <rom>.ini ...) as <name>.ini.lpsx. LPSX reads <name>.ini.lpsx
 * first and <name>.ini when there is none, so sticks written either way work.
 *
 * LPSX itself keeps writing <name>.ini: after a save it removes the <name>.ini.lpsx next to
 * it, which would otherwise shadow what was just written. */
#ifndef LPSX_INIFILE_H
#define LPSX_INIFILE_H
#include <stddef.h>
#include <stdio.h>

#define INI_ALT_SUFFIX ".lpsx"

/* The file to read for the ini file `path` (a name ending in .ini): `path`.lpsx when it
 * exists, else `path`. Written to out (n bytes); returns out. */
const char *ini_read_path(char *out, size_t n, const char *path);

/* fopen(ini_read_path(path), mode): the file to read for `path`. */
FILE *ini_fopen(const char *path, const char *mode);

/* After `path` was written: removes `path`.lpsx so it does not shadow the new file. */
void ini_drop_alt(const char *path);

/* Directory scans: whether the entry `name` of the folder `dir` is an ini file to read,
 * A <stem>.ini.lpsx is; a <stem>.ini is unless <stem>.ini.lpsx is next to it (that one is
 * read in its place). Case ignored.
 * On 1, stem (n bytes, may be NULL) gets the name without .ini / .ini.lpsx. */
int ini_dir_entry(const char *dir, const char *name, char *stem, size_t n);

#endif

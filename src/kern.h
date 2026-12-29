/* The console's kernel (lpsx-design: kernel-restore.html, kernel-restore-done.html):
 * Settings, About shows which one runs; a card offers Sony's kernel, a saved backup or the
 * selected kernel patches with scripts/kernel.sh, the only part of LPSX that writes to the
 * internal memory. When BOOTIMG2 holds a test kernel, the card can restore it from the
 * verified firmware copy on the USB drive before any boot-kernel write. */
#ifndef LPSX_KERN_H
#define LPSX_KERN_H
#include "lpsx.h"

void        kern_init(void);           /* asks kernel.sh status on a thread */
const char *kern_name_key(void);       /* tr key of the running kernel ("" until known) */
const char *kern_patch_version(void);  /* installed version, or the available version for a first install */
const char *kern_patch_update(void);   /* verified update for the selected rear boot patch */
void        kern_open(void);
int         kern_patches_available(void); /* at least one kernel patch image is known */
int         kern_recovery_needed(void);  /* BOOTIMG2 is not Sony's stock kernel */
int         kern_recovery_ready(void);   /* the firmware backup has Sony's BOOTIMG2 */
void        kern_open_repair(void);      /* restore BOOTIMG2 from the firmware backup */
void        kern_patches_begin(void);  /* start a patch selection from the installed set */
int         kern_patches_selected(void);  /* rear boot selected on the kernel-patches page */
int         kern_patches_dirty(void);
int         kern_target_ready(void);
void        kern_patches_toggle(void);
void        kern_patches_open(void);   /* confirm and install the selected profile */
int         kern_active(void);
int         kern_open_now(void);
float       kern_amount(void);
int         kern_hint_set(void);
void        kern_update(const ui_nav_t *nav, double t, float dt);
void        kern_draw(double t);

#endif

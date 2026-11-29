#ifndef LJB_PROCESS_H
#define LJB_PROCESS_H

#include <stdint.h>
#include <stdbool.h>
#include <sys/types.h>

#ifdef __cplusplus
extern "C" {
#endif

// Lookup a running app's pid, task (kernel address), and image base by bundle identifier.
// Returns true on success. Any out parameter can be NULL if not needed.
bool ljb_process_info_for_bundle_id(const char *bundle_id,
                                    pid_t *pid_out,
                                    uint64_t *task_out,
                                    uint64_t *image_base_out);

// Convert a task's virtual address to physical address using its pmap/ttbr.
bool ljb_va_to_pa_for_task(uint64_t task, uint64_t va, uint64_t *pa_out);

// Read/Write helpers on a task's VA via physical R/W
int ljb_read_task_va64(uint64_t task, uint64_t va, uint64_t *out);
int ljb_write_task_va64(uint64_t task, uint64_t va, uint64_t value);
int ljb_read_task_vabuf(uint64_t task, uint64_t va, void *buf, size_t size);
int ljb_write_task_vabuf(uint64_t task, uint64_t va, const void *buf, size_t size);

// Convenience helpers
pid_t ljb_pid_for_bundle_id(const char *bundle_id);
uint64_t ljb_task_for_bundle_id(const char *bundle_id);
uint64_t ljb_image_base_for_bundle_id(const char *bundle_id);
// Lookup a running process by executable name: returns pid, task (kernel address), and image base.
bool ljb_process_info_for_process_name(const char *process_name,
                                       pid_t *pid_out,
                                       uint64_t *task_out,
                                       uint64_t *image_base_out);

// Convenience helpers for process name lookup
pid_t ljb_pid_for_process_name(const char *process_name);
uint64_t ljb_task_for_process_name(const char *process_name);
uint64_t ljb_image_base_for_process_name(const char *process_name);

// ==============================================
// KRW wrapper module (stores target internally)
// 1) Set target by process name and store pid/task/imageBase
// 2) Read from target process VA
// 3) Write to target process VA
// ==============================================
bool krw_set_target_process_by_name(const char *process_name);
int  krw_read_target_va(uint64_t va, void *buf, size_t size);
int  krw_write_target_va(uint64_t va, const void *buf, size_t size);

// Optimized variants with VA->PA cache and page-coalescing
int  krw_read_target_va_fast(uint64_t va, void *buf, size_t size);
int  krw_write_target_va_fast(uint64_t va, const void *buf, size_t size);
int  krw_read_target_u64(uint64_t va, uint64_t *out);
int  krw_write_target_u64(uint64_t va, uint64_t value);
size_t krw_prefetch_va_region(uint64_t va, size_t size);
void krw_clear_target_cache(void);
void krw_begin_read_epoch(void);
bool krw_target_is_alive(void);
void krw_reset_target(void);

// Optional getters (not required but useful)
pid_t    krw_get_target_pid(void);
uint64_t krw_get_target_task(void);
uint64_t krw_get_target_image_base(void);

#ifdef __cplusplus
}
#endif

#endif

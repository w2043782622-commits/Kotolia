#pragma once
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

// One caller-owned, thread-confined queue per VOD task. Boundaries are copied once.
// No database, network resources or subtitle text are retained.
typedef struct kt_schedule kt_schedule;
typedef struct {
    int32_t index;       // Original window index, or -1 when no work remains.
    int32_t defer_past;
    int64_t next_end;    // Only a directly adjacent pending window can be prefetched.
} kt_window_choice;

// Pairs are non-overlapping [start, end) intervals in milliseconds.
kt_schedule *kt_schedule_create(const int64_t *pairs, int32_t count);
void kt_schedule_destroy(kt_schedule *schedule);

// Selecting does not consume work. An interrupted attempt can be selected again.
kt_window_choice kt_schedule_pick(kt_schedule *schedule, int64_t position, int interrupted);
// Returns the number still pending, including deferred windows. No extra poll after the last commit.
int32_t kt_schedule_commit(kt_schedule *schedule, int32_t index, int deferred,
                        const int64_t *completed_anchors, int32_t completed_count);

#ifdef __cplusplus
}
#endif

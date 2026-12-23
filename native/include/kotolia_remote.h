#pragma once
#ifdef __cplusplus
extern "C" {
#endif
// Synchronous UTF-8 JSON adapter. Optional caller-owned output holds at most one MiB.
// The returned status must be released with kt_free. No buffers are retained.
char *kt_remote_call(const char *request, void *output, int length);
#ifdef __cplusplus
}
#endif

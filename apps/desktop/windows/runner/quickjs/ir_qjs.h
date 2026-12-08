#ifndef IRISONIC_IR_QJS_H_
#define IRISONIC_IR_QJS_H_

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#if defined(_WIN32)
#if defined(IR_QJS_EXPORTS)
#define IR_QJS_API __declspec(dllexport)
#else
#define IR_QJS_API __declspec(dllimport)
#endif
#else
#define IR_QJS_API __attribute__((visibility("default")))
#endif

typedef struct IrQjs IrQjs;

typedef struct IrSlice {
  const char* ptr;
  size_t len;
} IrSlice;

typedef struct IrBuffer {
  char* ptr;
  size_t len;
} IrBuffer;

typedef struct IrQjsConfig {
  size_t memory_limit_bytes;
  size_t stack_limit_bytes;
  uint32_t timeout_ms;
} IrQjsConfig;

/* Return status codes for ir_qjs_* functions. */
enum IrQjsStatus {
  IR_QJS_OK = 0,
  IR_QJS_MORE_JOBS = 1,
  IR_QJS_ERR_EXCEPTION = -1,
  IR_QJS_ERR_TIMEOUT = -2,
  IR_QJS_ERR_INVALID = -3,
  IR_QJS_ERR_OOM = -4
};

/*
 * Host bridge callback invoked from JS via __ir_host_call(op, payload).
 * To return a string or error message to JS, allocate out_result->ptr using
 * ir_qjs_alloc() and set out_result->len. Ownership transfers to the VM.
 * Return 0 for success, non-zero to throw a JS Error with out_result text.
 */
typedef int (*IrHostCallback)(
    void* host_data,
    IrSlice op,
    IrSlice payload,
    IrBuffer* out_result);

IR_QJS_API const char* ir_qjs_version(void);
IR_QJS_API char* ir_qjs_alloc(size_t size);
IR_QJS_API void ir_qjs_free(IrBuffer buffer);

IR_QJS_API IrQjs* ir_qjs_create(
    const IrQjsConfig* config,
    IrHostCallback host,
    void* host_data);

IR_QJS_API int ir_qjs_eval(
    IrQjs* vm,
    IrSlice source,
    IrSlice name,
    IrBuffer* result);

IR_QJS_API int ir_qjs_call(
    IrQjs* vm,
    IrSlice global_name,
    IrSlice args_json,
    IrBuffer* result);

IR_QJS_API int ir_qjs_pump(
    IrQjs* vm,
    uint32_t max_jobs,
    IrBuffer* error);

IR_QJS_API void ir_qjs_destroy(IrQjs* vm);

#ifdef __cplusplus
}
#endif

#endif  /* IRISONIC_IR_QJS_H_ */

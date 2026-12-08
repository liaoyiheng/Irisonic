#ifndef IR_QJS_EXPORTS
#define IR_QJS_EXPORTS 1
#endif
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include "ir_qjs.h"

#include <stdlib.h>
#include <string.h>
#include <windows.h>

#include "quickjs.h"

#define IR_DEFAULT_MEMORY_LIMIT (64ULL * 1024ULL * 1024ULL)
#define IR_DEFAULT_STACK_LIMIT (1ULL * 1024ULL * 1024ULL)
#define IR_DEFAULT_TIMEOUT_MS 500U

struct IrQjs {
  JSRuntime* rt;
  JSContext* ctx;
  IrHostCallback host;
  void* host_data;
  uint32_t timeout_ms;
  ULONGLONG deadline_ms;
  int timed_out;
};

static char* dup_slice_z(IrSlice slice) {
  char* out = (char*)malloc(slice.len + 1);
  if (!out) return NULL;
  if (slice.len > 0 && slice.ptr != NULL) {
    memcpy(out, slice.ptr, slice.len);
  }
  out[slice.len] = '\0';
  return out;
}

static void set_buffer_copy(IrBuffer* dst, const char* data, size_t len) {
  if (!dst) return;
  dst->ptr = NULL;
  dst->len = 0;
  if (!data || len == 0) return;
  char* buf = (char*)malloc(len + 1);
  if (!buf) return;
  memcpy(buf, data, len);
  buf[len] = '\0';
  dst->ptr = buf;
  dst->len = len;
}

static void set_buffer_cstr(IrBuffer* dst, const char* text) {
  set_buffer_copy(dst, text, text ? strlen(text) : 0);
}

static void begin_watchdog(IrQjs* vm) {
  vm->timed_out = 0;
  vm->deadline_ms = vm->timeout_ms > 0
      ? GetTickCount64() + (ULONGLONG)vm->timeout_ms
      : 0;
}

static void end_watchdog(IrQjs* vm) { vm->deadline_ms = 0; }

static int qjs_interrupt_handler(JSRuntime* rt, void* opaque) {
  (void)rt;
  IrQjs* vm = (IrQjs*)opaque;
  if (!vm || vm->deadline_ms == 0) return 0;
  if (GetTickCount64() >= vm->deadline_ms) {
    vm->timed_out = 1;
    return 1;
  }
  return 0;
}

static int capture_exception(IrQjs* vm, IrBuffer* out) {
  JSValue exc = JS_GetException(vm->ctx);
  if (vm->timed_out) {
    JS_FreeValue(vm->ctx, exc);
    set_buffer_cstr(out, "QuickJS execution timed out");
    return IR_QJS_ERR_TIMEOUT;
  }

  const char* msg = JS_ToCString(vm->ctx, exc);
  JSValue stack_val = JS_GetPropertyStr(vm->ctx, exc, "stack");
  const char* stack =
      JS_IsUndefined(stack_val) ? NULL : JS_ToCString(vm->ctx, stack_val);

  if (msg && stack && stack[0] != '\0') {
    size_t msg_len = strlen(msg);
    size_t stack_len = strlen(stack);
    size_t total = msg_len + 1 + stack_len;
    char* combined = (char*)malloc(total + 1);
    if (combined) {
      memcpy(combined, msg, msg_len);
      combined[msg_len] = '\n';
      memcpy(combined + msg_len + 1, stack, stack_len);
      combined[total] = '\0';
      if (out) {
        out->ptr = combined;
        out->len = total;
      } else {
        free(combined);
      }
    } else {
      set_buffer_cstr(out, msg);
    }
  } else {
    set_buffer_cstr(out, msg ? msg : "QuickJS exception");
  }

  if (stack) JS_FreeCString(vm->ctx, stack);
  JS_FreeValue(vm->ctx, stack_val);
  if (msg) JS_FreeCString(vm->ctx, msg);
  JS_FreeValue(vm->ctx, exc);
  return IR_QJS_ERR_EXCEPTION;
}

static void capture_value(JSContext* ctx, JSValueConst val, IrBuffer* out) {
  if (!out) return;
  out->ptr = NULL;
  out->len = 0;
  if (JS_IsUndefined(val) || JS_IsNull(val)) return;

  if (JS_IsString(val)) {
    size_t len = 0;
    const char* str = JS_ToCStringLen(ctx, &len, val);
    if (str) {
      set_buffer_copy(out, str, len);
      JS_FreeCString(ctx, str);
    }
    return;
  }

  JSValue json = JS_JSONStringify(ctx, val, JS_UNDEFINED, JS_UNDEFINED);
  if (!JS_IsException(json) && JS_IsString(json)) {
    size_t len = 0;
    const char* str = JS_ToCStringLen(ctx, &len, json);
    if (str) {
      set_buffer_copy(out, str, len);
      JS_FreeCString(ctx, str);
    }
    JS_FreeValue(ctx, json);
    return;
  }
  if (JS_IsException(json)) {
    JSValue ignored = JS_GetException(ctx);
    JS_FreeValue(ctx, ignored);
  } else {
    JS_FreeValue(ctx, json);
  }

  size_t len = 0;
  const char* fallback = JS_ToCStringLen(ctx, &len, val);
  if (fallback) {
    set_buffer_copy(out, fallback, len);
    JS_FreeCString(ctx, fallback);
  }
}

static JSValue js_host_call(
    JSContext* ctx, JSValueConst this_val, int argc, JSValueConst* argv) {
  (void)this_val;
  IrQjs* vm = (IrQjs*)JS_GetContextOpaque(ctx);
  if (!vm || !vm->host) {
    return JS_ThrowInternalError(ctx, "Host bridge is not attached");
  }
  if (argc < 1) {
    return JS_ThrowTypeError(ctx, "__ir_host_call requires (op, payload)");
  }

  size_t op_len = 0;
  const char* op_str = JS_ToCStringLen(ctx, &op_len, argv[0]);
  if (!op_str) return JS_EXCEPTION;

  size_t payload_len = 0;
  const char* payload_str = NULL;
  if (argc >= 2 && !JS_IsUndefined(argv[1]) && !JS_IsNull(argv[1])) {
    payload_str = JS_ToCStringLen(ctx, &payload_len, argv[1]);
    if (!payload_str) {
      JS_FreeCString(ctx, op_str);
      return JS_EXCEPTION;
    }
  }

  IrSlice op_slice = {op_str, op_len};
  IrSlice payload_slice = {payload_str ? payload_str : "", payload_len};
  IrBuffer out_buf = {NULL, 0};
  int rc = vm->host(vm->host_data, op_slice, payload_slice, &out_buf);

  JS_FreeCString(ctx, op_str);
  if (payload_str) JS_FreeCString(ctx, payload_str);

  if (rc != 0) {
    JSValue err = JS_NewError(ctx);
    const char* err_msg =
        (out_buf.ptr && out_buf.len > 0) ? out_buf.ptr : "Host call failed";
    JS_DefinePropertyValueStr(
        ctx, err, "message",
        JS_NewStringLen(
            ctx, err_msg, out_buf.ptr ? out_buf.len : strlen(err_msg)),
        JS_PROP_WRITABLE | JS_PROP_CONFIGURABLE);
    ir_qjs_free(out_buf);
    return JS_Throw(ctx, err);
  }

  JSValue ret = (out_buf.ptr && out_buf.len > 0)
      ? JS_NewStringLen(ctx, out_buf.ptr, out_buf.len)
      : JS_NewStringLen(ctx, "", 0);
  ir_qjs_free(out_buf);
  return ret;
}

const char* ir_qjs_version(void) { return JS_GetVersion(); }

char* ir_qjs_alloc(size_t size) { return (char*)malloc(size > 0 ? size : 1); }

void ir_qjs_free(IrBuffer buffer) {
  if (buffer.ptr) free(buffer.ptr);
}

IrQjs* ir_qjs_create(
    const IrQjsConfig* config, IrHostCallback host, void* host_data) {
  IrQjs* vm = (IrQjs*)calloc(1, sizeof(IrQjs));
  if (!vm) return NULL;

  size_t mem_limit = (config && config->memory_limit_bytes > 0)
      ? config->memory_limit_bytes
      : IR_DEFAULT_MEMORY_LIMIT;
  size_t stack_limit = (config && config->stack_limit_bytes > 0)
      ? config->stack_limit_bytes
      : IR_DEFAULT_STACK_LIMIT;
  vm->timeout_ms = (config && config->timeout_ms > 0)
      ? config->timeout_ms
      : IR_DEFAULT_TIMEOUT_MS;
  vm->host = host;
  vm->host_data = host_data;

  vm->rt = JS_NewRuntime();
  if (!vm->rt) {
    free(vm);
    return NULL;
  }

  JS_SetMemoryLimit(vm->rt, mem_limit);
  JS_SetMaxStackSize(vm->rt, stack_limit);
  JS_SetInterruptHandler(vm->rt, qjs_interrupt_handler, vm);

  vm->ctx = JS_NewContext(vm->rt);
  if (!vm->ctx) {
    JS_FreeRuntime(vm->rt);
    free(vm);
    return NULL;
  }

  JS_SetContextOpaque(vm->ctx, vm);
  JSValue global = JS_GetGlobalObject(vm->ctx);
  JSValue host_fn = JS_NewCFunction(vm->ctx, js_host_call, "__ir_host_call", 2);
  JS_SetPropertyStr(vm->ctx, global, "__ir_host_call", host_fn);
  JS_FreeValue(vm->ctx, global);
  return vm;
}

int ir_qjs_eval(IrQjs* vm, IrSlice source, IrSlice name, IrBuffer* result) {
  if (result) {
    result->ptr = NULL;
    result->len = 0;
  }
  if (!vm || !vm->ctx || (!source.ptr && source.len > 0)) {
    return IR_QJS_ERR_INVALID;
  }

  char* src_z = dup_slice_z(source);
  char* name_z = (name.ptr && name.len > 0) ? dup_slice_z(name) : NULL;
  if (!src_z) {
    free(name_z);
    return IR_QJS_ERR_OOM;
  }

  JS_UpdateStackTop(vm->rt);
  begin_watchdog(vm);
  JSValue val = JS_Eval(
      vm->ctx, src_z, source.len, name_z ? name_z : "<eval>",
      JS_EVAL_TYPE_GLOBAL);
  end_watchdog(vm);

  free(src_z);
  free(name_z);

  if (JS_IsException(val)) return capture_exception(vm, result);
  capture_value(vm->ctx, val, result);
  JS_FreeValue(vm->ctx, val);
  return IR_QJS_OK;
}

static int unpack_call_args(
    JSContext* ctx, IrSlice args_json, JSValue** out_argv, int* out_argc,
    JSValue* out_parsed) {
  *out_argv = NULL;
  *out_argc = 0;
  *out_parsed = JS_UNDEFINED;
  if (!args_json.ptr || args_json.len == 0) return IR_QJS_OK;

  char* json_z = dup_slice_z(args_json);
  if (!json_z) return IR_QJS_ERR_OOM;
  JSValue parsed = JS_ParseJSON(ctx, json_z, args_json.len, "<args>");
  free(json_z);
  if (JS_IsException(parsed)) return IR_QJS_ERR_EXCEPTION;

  *out_parsed = parsed;
  if (JS_IsArray(parsed)) {
    JSValue len_val = JS_GetPropertyStr(ctx, parsed, "length");
    uint32_t count = 0;
    JS_ToUint32(ctx, &count, len_val);
    JS_FreeValue(ctx, len_val);
    if (count == 0) return IR_QJS_OK;
    JSValue* arr = (JSValue*)malloc(sizeof(JSValue) * count);
    if (!arr) return IR_QJS_ERR_OOM;
    for (uint32_t i = 0; i < count; ++i) {
      arr[i] = JS_GetPropertyUint32(ctx, parsed, i);
    }
    *out_argv = arr;
    *out_argc = (int)count;
    return IR_QJS_OK;
  }

  JSValue* single = (JSValue*)malloc(sizeof(JSValue));
  if (!single) return IR_QJS_ERR_OOM;
  single[0] = JS_DupValue(ctx, parsed);
  *out_argv = single;
  *out_argc = 1;
  return IR_QJS_OK;
}

int ir_qjs_call(
    IrQjs* vm, IrSlice global_name, IrSlice args_json, IrBuffer* result) {
  if (result) {
    result->ptr = NULL;
    result->len = 0;
  }
  if (!vm || !vm->ctx || !global_name.ptr || global_name.len == 0) {
    return IR_QJS_ERR_INVALID;
  }

  char* fn_name = dup_slice_z(global_name);
  if (!fn_name) return IR_QJS_ERR_OOM;

  JS_UpdateStackTop(vm->rt);
  JSValue global = JS_GetGlobalObject(vm->ctx);
  JSValue fn = JS_GetPropertyStr(vm->ctx, global, fn_name);
  free(fn_name);

  if (!JS_IsFunction(vm->ctx, fn)) {
    JS_FreeValue(vm->ctx, fn);
    JS_FreeValue(vm->ctx, global);
    set_buffer_cstr(result, "Global symbol is not a function");
    return IR_QJS_ERR_INVALID;
  }

  JSValue* argv = NULL;
  int argc = 0;
  JSValue parsed = JS_UNDEFINED;
  int unpack_rc = unpack_call_args(vm->ctx, args_json, &argv, &argc, &parsed);
  if (unpack_rc != IR_QJS_OK) {
    JS_FreeValue(vm->ctx, parsed);
    JS_FreeValue(vm->ctx, fn);
    JS_FreeValue(vm->ctx, global);
    return unpack_rc == IR_QJS_ERR_EXCEPTION
        ? capture_exception(vm, result)
        : unpack_rc;
  }

  begin_watchdog(vm);
  JSValue ret = JS_Call(vm->ctx, fn, global, argc, argv);
  end_watchdog(vm);

  for (int i = 0; i < argc; ++i) JS_FreeValue(vm->ctx, argv[i]);
  free(argv);
  JS_FreeValue(vm->ctx, parsed);
  JS_FreeValue(vm->ctx, fn);
  JS_FreeValue(vm->ctx, global);

  if (JS_IsException(ret)) return capture_exception(vm, result);
  capture_value(vm->ctx, ret, result);
  JS_FreeValue(vm->ctx, ret);
  return IR_QJS_OK;
}

int ir_qjs_pump(IrQjs* vm, uint32_t max_jobs, IrBuffer* error) {
  if (error) {
    error->ptr = NULL;
    error->len = 0;
  }
  if (!vm || !vm->rt || !vm->ctx) return IR_QJS_ERR_INVALID;

  uint32_t limit = max_jobs > 0 ? max_jobs : 64U;
  JS_UpdateStackTop(vm->rt);
  begin_watchdog(vm);

  for (uint32_t i = 0; i < limit; ++i) {
    JSContext* job_ctx = NULL;
    int rc = JS_ExecutePendingJob(vm->rt, &job_ctx);
    if (rc == 0) {
      end_watchdog(vm);
      return IR_QJS_OK;
    }
    if (rc < 0) {
      end_watchdog(vm);
      return capture_exception(vm, error);
    }
  }

  end_watchdog(vm);
  return JS_IsJobPending(vm->rt) ? IR_QJS_MORE_JOBS : IR_QJS_OK;
}

void ir_qjs_destroy(IrQjs* vm) {
  if (!vm) return;
  if (vm->ctx) {
    JS_FreeContext(vm->ctx);
    vm->ctx = NULL;
  }
  if (vm->rt) {
    JS_FreeRuntime(vm->rt);
    vm->rt = NULL;
  }
  free(vm);
}

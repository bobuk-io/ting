#include "ting_quickjs.h"

#include "upstream/quickjs.h"

static JSRuntime *runtime;
static JSContext *context;
static JSValue bridge;
static ting_js_callbacks calls;
static size_t memory;

// Enough for the text of an error, after a script has used all its memory.
#define ERROR_RESERVE (1024 * 1024)

enum { SEND, LOG, FINISH, RESERVE };

static JSValue native(JSContext *ctx, JSValueConst this_value, int argc, JSValueConst *argv, int which) {
    (void)this_value;
    (void)argc; // QuickJS fills missing arguments up to the declared length with `undefined`.
    size_t length = 0, json_length = 0;
    switch (which) {
    case SEND: {
        int32_t id;
        if (JS_ToInt32(ctx, &id, argv[0]) < 0) return JS_EXCEPTION;
        const char *method = JS_ToCStringLen(ctx, &length, argv[1]);
        if (method == NULL) return JS_EXCEPTION;
        const char *json = JS_ToCStringLen(ctx, &json_length, argv[2]);
        if (json == NULL) {
            JS_FreeCString(ctx, method);
            return JS_EXCEPTION;
        }
        calls.send(id, method, length, json, json_length);
        JS_FreeCString(ctx, json);
        JS_FreeCString(ctx, method);
        break;
    }
    case LOG: {
        const char *text = JS_ToCStringLen(ctx, &length, argv[0]);
        if (text == NULL) return JS_EXCEPTION;
        calls.log(text, length);
        JS_FreeCString(ctx, text);
        break;
    }
    case FINISH: {
        int ok = JS_ToBool(ctx, argv[0]);
        if (ok < 0) return JS_EXCEPTION;
        const char *json = JS_ToCStringLen(ctx, &json_length, argv[1]);
        if (json == NULL) return JS_EXCEPTION;
        calls.finish(ok != 0, json, json_length);
        JS_FreeCString(ctx, json);
        break;
    }
    case RESERVE:
        JS_SetMemoryLimit(runtime, memory + ERROR_RESERVE);
        break;
    }
    return JS_UNDEFINED;
}

// Reports the current exception. The prelude makes its description; when even that fails, `finish`
// gets no text and the host says so in its own words.
static void fail(void) {
    JS_SetMemoryLimit(runtime, memory + ERROR_RESERVE);
    JSValue error = JS_GetException(context);
    JSValue describe = JS_GetPropertyStr(context, bridge, "describe");
    JSValue json = JS_Call(context, describe, JS_UNDEFINED, 1, &error);
    size_t length = 0;
    const char *text = JS_IsException(json) ? NULL : JS_ToCStringLen(context, &length, json);
    calls.finish(false, text == NULL ? "" : text, length);
    if (text != NULL) JS_FreeCString(context, text);
    JS_FreeValue(context, json);
    JS_FreeValue(context, describe);
    JS_FreeValue(context, error);
}

// `JS_NewContext` without `performance`, `atob` and `btoa`, which a script never had in Ting.
// `Eval` is what JS_Eval itself needs. Without a module loader every `import()` is refused.
static JSContext *make_context(void) {
    JSContext *ctx = JS_NewContextRaw(runtime);
    if (ctx == NULL) return NULL;
    if (JS_AddIntrinsicBaseObjects(ctx) || JS_AddIntrinsicDate(ctx) || JS_AddIntrinsicEval(ctx)
        || JS_AddIntrinsicRegExp(ctx) || JS_AddIntrinsicJSON(ctx) || JS_AddIntrinsicProxy(ctx)
        || JS_AddIntrinsicMapSet(ctx) || JS_AddIntrinsicTypedArrays(ctx) || JS_AddIntrinsicPromise(ctx)
        || JS_AddIntrinsicWeakRef(ctx)) {
        JS_FreeContext(ctx);
        return NULL;
    }
    return ctx;
}

bool ting_js_start(size_t memory_limit, size_t stack_limit, ting_js_callbacks callbacks,
                   const char *prelude, size_t prelude_length) {
    calls = callbacks;
    memory = memory_limit;
    runtime = JS_NewRuntime();
    if (runtime == NULL) return false;
    JS_SetMemoryLimit(runtime, memory_limit);
    JS_SetMaxStackSize(runtime, stack_limit);
    context = make_context();
    if (context == NULL) return false;

    JSValue make = JS_Eval(context, prelude, prelude_length, "ting-prelude.js", JS_EVAL_TYPE_GLOBAL);
    if (JS_IsException(make)) return false;
    JSValue arguments[] = {
        JS_NewCFunctionMagic(context, native, "send", 3, JS_CFUNC_generic_magic, SEND),
        JS_NewCFunctionMagic(context, native, "log", 1, JS_CFUNC_generic_magic, LOG),
        JS_NewCFunctionMagic(context, native, "finish", 2, JS_CFUNC_generic_magic, FINISH),
        JS_NewCFunctionMagic(context, native, "reserve", 0, JS_CFUNC_generic_magic, RESERVE),
    };
    bridge = JS_Call(context, make, JS_UNDEFINED, 4, arguments);
    for (int i = 0; i < 4; i++) JS_FreeValue(context, arguments[i]);
    JS_FreeValue(context, make);
    return JS_IsObject(bridge);
}

bool ting_js_evaluate(const char *source, size_t length, const char *file, bool parse_only) {
    int flags = JS_EVAL_TYPE_GLOBAL | (parse_only ? JS_EVAL_FLAG_COMPILE_ONLY : 0);
    JSValue value = JS_Eval(context, source, length, file, flags);
    if (JS_IsException(value)) {
        fail();
        return false;
    }
    JS_FreeValue(context, value);
    return true;
}

void ting_js_call(const char *function, const char *text, size_t length) {
    JSValue argument = JS_NewStringLen(context, text, length);
    if (JS_IsException(argument)) {
        fail();
        return;
    }
    JSValue target = JS_GetPropertyStr(context, bridge, function);
    JSValue result = JS_Call(context, target, JS_UNDEFINED, 1, &argument);
    if (JS_IsException(result)) fail();
    JS_FreeValue(context, result);
    JS_FreeValue(context, target);
    JS_FreeValue(context, argument);
}

void ting_js_run_jobs(void) {
    JSContext *ran;
    int result;
    while ((result = JS_ExecutePendingJob(runtime, &ran)) != 0) {
        // An ordinary error rejects the promise of its job and does not come here. What does is an error
        // that nothing can handle any more: above all "out of memory", which QuickJS lets no `catch`
        // and no promise see. Without this the script would seem to wait for ever.
        if (result < 0) {
            fail();
            return;
        }
    }
}

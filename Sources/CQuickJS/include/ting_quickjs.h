// The few things that `ting-micro js-host` needs from QuickJS-NG. No engine type crosses this header.
//
// One engine per process, used on one thread. There is no function to free it: the process ends with
// the script. Every text is UTF-8 with its length in bytes, without the zero that may follow it.
#ifndef TING_QUICKJS_H
#define TING_QUICKJS_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

// Called while JavaScript runs. The texts are valid only during the call.
typedef struct {
    // A call of the script: its number, the method and the argument as JSON.
    void (*send)(int32_t id, const char *method, size_t method_length, const char *json, size_t json_length);
    void (*log)(const char *text, size_t length);
    // The end of the script. `json` describes the failure and is empty after a success.
    void (*finish)(bool ok, const char *json, size_t length);
} ting_js_callbacks;

// Makes the engine and evaluates `prelude`, a function that gets (send, log, finish, reserve) and gives
// the object whose functions `ting_js_call` calls. False when the engine could not start.
// `reserve` raises the memory limit a little, so that running out of memory can still be reported.
bool ting_js_start(size_t memory_limit, size_t stack_limit, ting_js_callbacks callbacks,
                   const char *prelude, size_t prelude_length);

// Evaluates a classic script, or only parses it. `source[length]` must be zero.
// False after an error, which `finish` has reported.
bool ting_js_evaluate(const char *source, size_t length, const char *file, bool parse_only);

// Calls a function of the prelude's object with one text. An error it throws goes to `finish`.
void ting_js_call(const char *function, const char *text, size_t length);

// Runs promise jobs until none is left. An error that no promise takes goes to `finish`.
void ting_js_run_jobs(void);

#endif

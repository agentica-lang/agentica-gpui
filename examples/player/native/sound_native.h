/* The C side of `extern module "sound"` in sound.agc, made by native-gen.
   Do not edit it: change the .agc and make it again. */
#ifndef SOUND_NATIVE_H
#define SOUND_NATIVE_H

#include "agentica_native.h"

#if AN_API_MAJOR != 1
#error "sound_native.h needs version 1 of the native API (agentica_native.h)"
#endif
#if AN_API_MINOR < 2
#error "sound_native.h needs version 1.2 or later of the native API (agentica_native.h)"
#endif

#ifdef __cplusplus
extern "C" {
#endif

/* A String or Bytes argument, borrowed for the call: copy it to keep it. String data is UTF-8 with no NUL at its
   end. Every header of this version of native-gen has these two, so one file can include several. */
#ifndef NATIVE_GEN_SLICES_1
#define NATIVE_GEN_SLICES_1
typedef struct {
  const char *data;
  size_t len;
} ng_str;
typedef struct {
  const uint8_t *data;
  size_t len;
} ng_buf;
#endif

/* The rows of the type table: the TYPE of an_struct, an_enum and their getters. */
enum { SOUND_TYPE_Status = 0 };

/* The fields of Status, in declared order. */
enum { SOUND_Status_length = 0, SOUND_Status_position = 1, SOUND_Status_ended = 2 };

/* The rows of the resource table: the TYPE of an_resource_new and an_get_resource. */
enum { SOUND_RESOURCE_Player = 0 };

/* Define it, and SOUND_Player_FREE (a void (*)(void *state), or NULL), before SOUND_NATIVE_MODULE.
   A parameter of this type is its state. _new makes one, with zeroed state. _get gives the state of a term
   that is an argument of this call, and NULL for any other, one made by _new in the same call included. The
   state is valid until the call returns: do not keep the pointer. */
struct sound_Player_state;
static inline struct sound_Player_state *sound_Player_new(an_env *env, an_term *out) {
  return (struct sound_Player_state *)an_resource_new(env, SOUND_RESOURCE_Player, out);
}
static inline struct sound_Player_state *sound_Player_get(an_env *env, an_term t) {
  void *state;
  return an_get_resource(env, t, SOUND_RESOURCE_Player, &state) ? (struct sound_Player_state *)state : NULL;
}

/* The structs and enums as C values. A String or Bytes in them is borrowed, a term lasts for the call: keep them
   in C locals. _get reads a term into OUT; false when it is not one, and then the call has failed with the path of
   the first bad part. A function whose signature does not reach the type reads none ("Point: expected Point").
   _make and the constructors (one per variant) make a term. */

typedef struct {
  double length;
  double position;
  bool ended;
} sound_Status;
an_term sound_Status_make(an_env *env, const sound_Status *value);

/* The Lists, Maps, Optionals and Results. A List or Map that is read is a cursor: _next gives 1 for an item, 0 at
   the end, and -1 when the item does not decode: the call has then failed with the path of the item in its own
   List or Map (an item of a List or Map read from another has the path from the inner one, `List[Float].1`),
   after `argument N: ` when the cursor came from an argument (`argument` is then N; it is 0 after _open), and
   every later _next gives -1 too, as after a failed _open. A builder makes one: _begin, then _push (_put for a
   Map), then _end. Cursors and builders hold terms: keep them in C locals, for this call only. An Optional or
   Result that is read is a struct, whose value is zero when there is none and whose error is borrowed as a String
   argument is; _get reads one held as a term. One that is made has _some or _ok (an_none and an_error make the
   others). */

an_term sound_result_Player_ok(an_env *env, an_term value);

an_term sound_result_Void_ok(an_env *env, an_term value);

/* `silent` plays to no device. */
an_term sound_open(an_env *env, bool silent);

an_term sound_start(an_env *env, struct sound_Player_state *player, ng_str path);

an_term sound_play(an_env *env, struct sound_Player_state *player, bool on);

an_term sound_seek(an_env *env, struct sound_Player_state *player, double second);

an_term sound_volume(an_env *env, struct sound_Player_state *player, double share);

an_term sound_status(an_env *env, struct sound_Player_state *player);

#ifdef __cplusplus
}
#endif

#endif

/* Outside the include guard, so a file that included the header before it defined the switch still gets this
   part; its own guard keeps it to one copy. */
#if defined(SOUND_NATIVE_IMPLEMENTATION) && !defined(SOUND_NATIVE_IMPLEMENTATION_DONE)
#define SOUND_NATIVE_IMPLEMENTATION_DONE
/* Declared with C linkage, so a module built as C++ exports it under its C name. */
#ifdef __cplusplus
extern "C" {
#endif
AN_EXPORT const an_module *agentica_native_init(const an_api *api);
#ifdef __cplusplus
}
#endif

an_term sound_Status_make(an_env *env, const sound_Status *value) {
  an_term fields[3];
  fields[0] = an_float(env, value->length);
  fields[1] = an_float(env, value->position);
  fields[2] = an_bool(env, value->ended);
  return an_struct(env, SOUND_TYPE_Status, fields);
}

an_term sound_result_Player_ok(an_env *env, an_term value) {
  return an_ok(env, value);
}

an_term sound_result_Void_ok(an_env *env, an_term value) {
  return an_ok(env, value);
}

static an_term sound_native_open(an_env *env, int argc, const an_term *argv) {
  (void)argc;
  bool a0;
  if (!an_get_bool(env, argv[0], &a0)) return an_badarg(env, 0);
  return sound_open(env, a0);
}

static an_term sound_native_start(an_env *env, int argc, const an_term *argv) {
  (void)argc;
  struct sound_Player_state *a0 = sound_Player_get(env, argv[0]);
  if (!a0) return an_badarg(env, 0);
  ng_str a1;
  if (!an_get_string(env, argv[1], &a1.data, &a1.len)) return an_badarg(env, 1);
  return sound_start(env, a0, a1);
}

static an_term sound_native_play(an_env *env, int argc, const an_term *argv) {
  (void)argc;
  struct sound_Player_state *a0 = sound_Player_get(env, argv[0]);
  if (!a0) return an_badarg(env, 0);
  bool a1;
  if (!an_get_bool(env, argv[1], &a1)) return an_badarg(env, 1);
  return sound_play(env, a0, a1);
}

static an_term sound_native_seek(an_env *env, int argc, const an_term *argv) {
  (void)argc;
  struct sound_Player_state *a0 = sound_Player_get(env, argv[0]);
  if (!a0) return an_badarg(env, 0);
  double a1;
  if (!an_get_float(env, argv[1], &a1)) return an_badarg(env, 1);
  return sound_seek(env, a0, a1);
}

static an_term sound_native_volume(an_env *env, int argc, const an_term *argv) {
  (void)argc;
  struct sound_Player_state *a0 = sound_Player_get(env, argv[0]);
  if (!a0) return an_badarg(env, 0);
  double a1;
  if (!an_get_float(env, argv[1], &a1)) return an_badarg(env, 1);
  return sound_volume(env, a0, a1);
}

static an_term sound_native_status(an_env *env, int argc, const an_term *argv) {
  (void)argc;
  struct sound_Player_state *a0 = sound_Player_get(env, argv[0]);
  if (!a0) return an_badarg(env, 0);
  return sound_status(env, a0);
}

static const an_function sound_native_functions[] = {
  {"open", "(Bool) -> Result[Player]", sound_native_open, AN_DIRTY},
  {"start", "(Player, String) -> Result[Void]", sound_native_start, AN_DIRTY},
  {"play", "(Player, Bool) -> Void", sound_native_play, AN_DIRTY},
  {"seek", "(Player, Float) -> Void", sound_native_seek, AN_DIRTY},
  {"volume", "(Player, Float) -> Void", sound_native_volume, AN_DIRTY},
  {"status", "(Player) -> Status", sound_native_status, AN_DIRTY},
};

static const an_type sound_native_types[] = {
  {"Status", AN_STRUCT, "length: Float, position: Float, ended: Bool"},
};

/* Ends the module's one .c file: the tables and agentica_native_init. LOAD is NULL or a const char *(*)(void)
   that runs once at the first call, and refuses the module with the message it returns. */
#define SOUND_NATIVE_MODULE(LOAD) \
  static const an_resource_type sound_native_resources[] = { \
    {"Player", sizeof(struct sound_Player_state), SOUND_Player_FREE}, \
  }; \
  AN_MODULE_TABLES("sound", sound_native_functions, 6, sound_native_types, 1, sound_native_resources, 1, LOAD)
#endif

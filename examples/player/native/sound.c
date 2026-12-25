/* The functions of sound.agc on miniaudio. The program does one call at a time, so the state needs no lock. */

#define MINIAUDIO_IMPLEMENTATION
#define MA_NO_ENCODING
#define MA_NO_GENERATION
#include "miniaudio.h"

#define SOUND_NATIVE_IMPLEMENTATION
#define SOUND_Player_FREE free_player
#include "sound_native.h"

struct sound_Player_state {
  ma_context context;
  ma_engine engine;
  ma_sound track;
  bool has_context, has_engine, has_track, playing;
};

static void drop_track(struct sound_Player_state *player) {
  if (player->has_track) ma_sound_uninit(&player->track);
  player->has_track = false;
}

static void free_player(void *state) {
  struct sound_Player_state *player = state;
  drop_track(player);
  if (player->has_engine) ma_engine_uninit(&player->engine);
  if (player->has_context) ma_context_uninit(&player->context);
}

static an_term failed(an_env *env, ma_result result) {
  const char *reason = ma_result_description(result);
  return an_error(env, reason, strlen(reason));
}

an_term sound_open(an_env *env, bool silent) {
  an_term made;
  struct sound_Player_state *player = sound_Player_new(env, &made);
  if (player == NULL) return made;

  ma_backend none = ma_backend_null;
  ma_result result = ma_context_init(silent ? &none : NULL, silent ? 1 : 0, NULL, &player->context);
  if (result != MA_SUCCESS) return failed(env, result);
  player->has_context = true;

  ma_engine_config config = ma_engine_config_init();
  config.pContext = &player->context;
  result = ma_engine_init(&config, &player->engine);
  if (result != MA_SUCCESS) return failed(env, result);
  player->has_engine = true;
  return sound_result_Player_ok(env, made);
}

an_term sound_start(an_env *env, struct sound_Player_state *player, ng_str path) {
  drop_track(player);
  char *file = malloc(path.len + 1);
  if (file == NULL) return failed(env, MA_OUT_OF_MEMORY);
  memcpy(file, path.data, path.len);
  file[path.len] = '\0';
  ma_uint32 flags = MA_SOUND_FLAG_STREAM | MA_SOUND_FLAG_NO_PITCH | MA_SOUND_FLAG_NO_SPATIALIZATION;
  ma_result result = ma_sound_init_from_file(&player->engine, file, flags, NULL, NULL, &player->track);
  free(file);
  if (result != MA_SUCCESS) return failed(env, result);
  player->has_track = true;
  player->playing = true;
  result = ma_sound_start(&player->track);
  return result == MA_SUCCESS ? sound_result_Void_ok(env, an_void(env)) : failed(env, result);
}

an_term sound_play(an_env *env, struct sound_Player_state *player, bool on) {
  player->playing = on;
  if (player->has_track && on) ma_sound_start(&player->track);
  if (player->has_track && !on) ma_sound_stop(&player->track);
  return an_void(env);
}

an_term sound_seek(an_env *env, struct sound_Player_state *player, double second) {
  if (!player->has_track) return an_void(env);
  /* The mixer does the seek at its next read, after the rewind that a start at the end does by itself. */
  ma_sound_seek_to_second(&player->track, (float)second);
  if (player->playing && ma_sound_at_end(&player->track)) {
    /* The track may still count as started, and then a start does nothing. */
    ma_sound_stop(&player->track);
    ma_sound_start(&player->track);
  }
  return an_void(env);
}

an_term sound_volume(an_env *env, struct sound_Player_state *player, double share) {
  ma_engine_set_volume(&player->engine, (float)share);
  return an_void(env);
}

an_term sound_status(an_env *env, struct sound_Player_state *player) {
  float length = 0, position = 0;
  bool ended = false;
  if (player->has_track) {
    ma_sound_get_length_in_seconds(&player->track, &length);
    ma_sound_get_cursor_in_seconds(&player->track, &position);
    ended = ma_sound_at_end(&player->track);
  }
  sound_Status status = {.length = length, .position = position, .ended = ended};
  return sound_Status_make(env, &status);
}

SOUND_NATIVE_MODULE(NULL)

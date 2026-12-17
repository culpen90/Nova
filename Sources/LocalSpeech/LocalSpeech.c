#include "LocalSpeech.h"
#include <whisper.h>
#include <stdlib.h>
#include <string.h>

struct nova_speech {
    struct whisper_context *model;
    struct whisper_vad_context *detector;
};

static void errors_only(enum ggml_log_level level, const char *text, void *user_data) {
    if (level == GGML_LOG_LEVEL_ERROR) fputs(text, stderr);
}

nova_speech *nova_create(const char *model, const char *vad) {
    whisper_log_set(errors_only, NULL);
    nova_speech *s = calloc(1, sizeof(nova_speech));
    if (!s) return NULL;
    struct whisper_vad_context_params v = whisper_vad_default_context_params();
    v.n_threads = 1;
    v.use_gpu = false;
    s->detector = whisper_vad_init_from_file_with_params(vad, v);
    struct whisper_context_params p = whisper_context_default_params();
    s->model = whisper_init_from_file_with_params(model, p);
    if (!s->model || !s->detector) {
        nova_destroy(s);
        return NULL;
    }
    return s;
}

void nova_destroy(nova_speech *s) {
    if (!s) return;
    if (s->model) whisper_free(s->model);
    if (s->detector) whisper_vad_free(s->detector);
    free(s);
}

float nova_detect(nova_speech *s, const float *frame) {
    if (!whisper_vad_detect_speech_no_reset(s->detector, frame, 512)) return -1;
    if (whisper_vad_n_probs(s->detector) < 1) return -1;
    return whisper_vad_probs(s->detector)[0];
}

void nova_reset(nova_speech *s) {
    whisper_vad_reset_state(s->detector);
}

char *nova_transcribe(nova_speech *s, const float *samples, int32_t length) {
    struct whisper_full_params p = whisper_full_default_params(WHISPER_SAMPLING_GREEDY);
    p.n_threads = 4;
    p.greedy.best_of = 1;
    p.language = "en";
    p.no_context = true;
    p.no_timestamps = true;
    p.suppress_nst = true;
    p.temperature_inc = 0;
    p.print_progress = p.print_realtime = p.print_timestamps = false;
    p.max_tokens = 160;
    if (whisper_full(s->model, p, samples, length)) return NULL;
    int n = whisper_full_n_segments(s->model);
    size_t size = 1;
    for (int i = 0; i < n; ++i) size += strlen(whisper_full_get_segment_text(s->model, i));
    char *text = calloc(size, 1);
    if (!text) return NULL;
    for (int i = 0; i < n; ++i) {
        if (whisper_full_get_segment_no_speech_prob(s->model, i) < 0.82f)
            strcat(text, whisper_full_get_segment_text(s->model, i));
    }
    return text;
}

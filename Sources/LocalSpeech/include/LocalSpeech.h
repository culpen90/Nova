#pragma once
#include <stdint.h>
typedef struct nova_speech nova_speech;
nova_speech *nova_create(const char *model, const char *vad);
void nova_destroy(nova_speech *speech);
float nova_detect(nova_speech *speech, const float *frame);
void nova_reset(nova_speech *speech);
char *nova_transcribe(nova_speech *speech, const float *samples, int32_t length);

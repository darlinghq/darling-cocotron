// Copyright (C) 2026 Darling contributors
//
// Licensed under the MIT license, the same as the rest of this project.
//
// A PipeWire video source of one colour, which stands for a shared monitor: source WIDTH HEIGHT RRGGBB [COUNT
// [X Y WIDTH HEIGHT RRGGBB]...]. Prints its node. Without COUNT its upper left quarter is black, so that a picture of a part is noticed. With COUNT it sends so
// many pictures of one colour each, each with the next colour and the last two 10 ms apart from the one before, and
// then is still. It starts again for every stream. X Y WIDTH HEIGHT RRGGBB after a COUNT of 0 is a monitor in the picture of a
// whole desktop, and there may be more of them.
#include <pipewire/pipewire.h>
#include <spa/param/video/format-utils.h>
#include <stdio.h>
#include <stdlib.h>

static struct pw_stream *stream;
static uint32_t width, height, colour, count, pictures;
static char **monitors;
static struct pw_loop *timers;
static struct spa_source *timer;

static void process(void *data) {
    struct pw_buffer *buffer = pw_stream_dequeue_buffer(stream);
    if (buffer == NULL)
        return;
    struct spa_data *plane = &buffer->buffer->datas[0];
    for (uint32_t i = 0; plane->data != NULL && i < width * height; i++)
        ((uint32_t *) plane->data)[i] = pictures == 0 && i % width < width / 2 && i / width < height / 2 ? 0 : colour;
    for (char **monitor = monitors; plane->data != NULL && *monitor != NULL; monitor += 5) {
        uint32_t left = atoi(monitor[0]), top = atoi(monitor[1]), wide = atoi(monitor[2]), high = atoi(monitor[3]);
        for (uint32_t i = 0; i < wide * high; i++)
            ((uint32_t *) plane->data)[(top + i / wide) * width + left + i % wide] =
                i % wide < wide / 2 && i / wide < high / 2 ? 0 : strtoul(monitor[4], NULL, 16);
    }
    plane->chunk->offset = 0;
    plane->chunk->stride = width * 4;
    plane->chunk->size = width * height * 4;
    pw_stream_queue_buffer(stream, buffer);
}

static void paramChanged(void *data, uint32_t id, const struct spa_pod *param) {
    uint8_t room[512];
    struct spa_pod_builder builder = SPA_POD_BUILDER_INIT(room, sizeof(room));
    if (param == NULL || id != SPA_PARAM_Format)
        return;
    const struct spa_pod *buffers = spa_pod_builder_add_object(&builder, SPA_TYPE_OBJECT_ParamBuffers, SPA_PARAM_Buffers,
        SPA_PARAM_BUFFERS_buffers, SPA_POD_CHOICE_RANGE_Int(4, 2, 8), SPA_PARAM_BUFFERS_blocks, SPA_POD_Int(1),
        SPA_PARAM_BUFFERS_size, SPA_POD_Int(width * height * 4), SPA_PARAM_BUFFERS_stride, SPA_POD_Int(width * 4));
    pw_stream_update_params(stream, &buffers, 1);
}

static void stateChanged(void *data, enum pw_stream_state old, enum pw_stream_state state, const char *error) {
    if (state == PW_STREAM_STATE_PAUSED && old == PW_STREAM_STATE_CONNECTING) {
        printf("%u\n", pw_stream_get_node_id(stream));
        fflush(stdout);
    }
    if (state == PW_STREAM_STATE_STREAMING && pictures > 0) {
        struct timespec next = { 0, 33000000 };
        count = pictures;
        colour = 0;
        pw_loop_update_timer(timers, timer, &next, &next, false);
    }
}

static void tick(void *data, uint64_t expirations) {
    if (pw_stream_get_state(stream, NULL) != PW_STREAM_STATE_STREAMING)
        return;
    if (count > 0) {
        struct timespec next = { 0, --count == 0 ? 0 : count < 3 ? 10000000 : 33000000 }; // 0 stops the timer
        colour++;
        pw_loop_update_timer(timers, timer, &next, count > 0 ? &next : NULL, false);
    }
    pw_stream_trigger_process(stream);
}

static const struct pw_stream_events events = {
    PW_VERSION_STREAM_EVENTS, .process = process, .param_changed = paramChanged, .state_changed = stateChanged,
};

int main(int argc, char **argv) {
    uint8_t room[512];
    struct spa_pod_builder builder = SPA_POD_BUILDER_INIT(room, sizeof(room));
    struct timespec interval = { 0, 33000000 };

    width = atoi(argv[1]);
    height = atoi(argv[2]);
    colour = strtoul(argv[3], NULL, 16);
    count = pictures = argc > 4 ? atoi(argv[4]) : 0;
    monitors = argv + (argc > 5 ? 5 : argc);
    pw_init(NULL, NULL);
    struct pw_main_loop *loop = pw_main_loop_new(NULL);
    stream = pw_stream_new_simple(pw_main_loop_get_loop(loop), "monitor",
        pw_properties_new(PW_KEY_MEDIA_TYPE, "Video", PW_KEY_MEDIA_CLASS, "Video/Source", NULL), &events, NULL);
    const struct spa_pod *format = spa_pod_builder_add_object(&builder, SPA_TYPE_OBJECT_Format, SPA_PARAM_EnumFormat,
        SPA_FORMAT_mediaType, SPA_POD_Id(SPA_MEDIA_TYPE_video), SPA_FORMAT_mediaSubtype, SPA_POD_Id(SPA_MEDIA_SUBTYPE_raw),
        SPA_FORMAT_VIDEO_format, SPA_POD_Id(SPA_VIDEO_FORMAT_BGRx),
        SPA_FORMAT_VIDEO_size, SPA_POD_Rectangle(&SPA_RECTANGLE(width, height)),
        SPA_FORMAT_VIDEO_framerate, SPA_POD_Fraction(&SPA_FRACTION(30, 1)));
    pw_stream_connect(stream, PW_DIRECTION_OUTPUT, PW_ID_ANY, PW_STREAM_FLAG_MAP_BUFFERS | PW_STREAM_FLAG_DRIVER, &format, 1);
    timers = pw_main_loop_get_loop(loop);
    timer = pw_loop_add_timer(timers, tick, NULL);
    pw_loop_update_timer(timers, timer, &interval, &interval, false);
    pw_main_loop_run(loop);
}

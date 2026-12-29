// The border between Potoo's libffmpeg.so and the FFmpeg of the Flatpak runtime (see README.md).
// Only plain types: the two sides are compiled against different versions of FFmpeg.
#ifndef POTOO_CODECS_H
#define POTOO_CODECS_H

#include <stdint.h>

#define POTOO_CODECS_ABI 1
#define POTOO_CODECS_FILE "libpotoo-codecs.so"

enum { POTOO_H264, POTOO_AAC };

typedef struct PotooConfig {
    int codec;
    const uint8_t *extradata;
    int extradata_size;
    int strict;                      // Stop at broken data, Chromium wants that for safety
    int threads, low_delay;          // Video
    int width, height;
    int sample_rate, channels;       // Audio
} PotooConfig;

// Points into memory of the decoder, valid until the next call.
typedef struct PotooFrame {
    int64_t pts, dts;
    uint8_t *const *data;
    const int *linesize;
    int key;
    // Video
    int width, height;
    const char *pix_fmt;             // By name, the numbers may differ
    int sar_num, sar_den;
    int range, primaries, trc, space, chroma_location;   // Numbers from the H.264 standard
    int pict_type, interlaced, top_field_first;
    int reorder, profile, level;
    // Audio, always one plane of floats per channel
    int samples, sample_rate, channels;
    uint64_t channel_mask;           // 0: unknown order
} PotooFrame;

// Return values are those of FFmpeg (0, AVERROR(EAGAIN), AVERROR_EOF, ...), which never change.
typedef struct PotooCodecs {
    int abi;
    void *(*open)(const PotooConfig *config);
    int (*send)(void *decoder, const uint8_t *data, int size, int64_t pts, int64_t dts, int key);   // data NULL: end
    int (*receive)(void *decoder, PotooFrame *frame);
    void (*flush)(void *decoder);
    void (*close)(void *decoder);
} PotooCodecs;

// Exported by the bridge. NULL if the runtime has no such decoders.
typedef const PotooCodecs *(*PotooCodecsGet)(void);

#endif

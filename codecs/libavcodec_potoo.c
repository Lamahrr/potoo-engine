/*
 * H.264 and AAC for a libffmpeg.so that has no decoder for them: hands the data to the FFmpeg of the
 * Flatpak runtime, through libpotoo-codecs.so (bridge.c) next to this library. Without that one, or
 * without the decoders in the runtime, both codecs are simply not there.
 *
 * tools/cef-bauen.sh copies this file into third_party/ffmpeg/libavcodec/.
 */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <fcntl.h>
#include <pthread.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

#include "libavutil/avassert.h"
#include "libavutil/channel_layout.h"
#include "libavutil/imgutils.h"
#include "libavutil/pixdesc.h"
#include "avcodec.h"
#include "codec_internal.h"
#include "decode.h"
#include "internal.h"
#include "potoo_codecs.h"

static const PotooCodecs *codecs;
static pthread_once_t once = PTHREAD_ONCE_INIT;

static void load(void)
{
    Dl_info self;
    char path[4096];
    const char *slash;
    void *lib;
    PotooCodecsGet get;

    if (!dladdr(&once, &self) || !self.dli_fname || !(slash = strrchr(self.dli_fname, '/')))
        return;
    if (snprintf(path, sizeof(path), "%.*s/%s", (int)(slash - self.dli_fname), self.dli_fname,
                 POTOO_CODECS_FILE) >= sizeof(path))
        return;
    /* DEEPBIND: this library exports the same av_... names, of another version. The FFmpeg of the
     * runtime must find its own. */
    lib = dlopen(path, RTLD_LAZY | RTLD_LOCAL | RTLD_DEEPBIND);
    if (!lib)
        return;
    get = (PotooCodecsGet)dlsym(lib, "potoo_codecs_get");
    codecs = get ? get() : NULL;
    if (codecs && codecs->abi != POTOO_CODECS_ABI)
        codecs = NULL;
}

int ff_potoo_codecs_available(void)
{
    pthread_once(&once, load);
    return !!codecs;
}

/* Page processes may not open files once their sandbox is up, so the decoders are loaded before that,
 * when the process starts. Usually the zygote does it for all of them. In a Flatpak, zypak starts every
 * page process on its own. */
__attribute__((constructor)) static void load_early(void)
{
    char line[8192];
    int file = open("/proc/self/cmdline", O_RDONLY | O_CLOEXEC);
    ssize_t size, at;

    if (file < 0)
        return;
    size = read(file, line, sizeof(line) - 1);
    close(file);
    if (size <= 0)
        return;
    line[size] = 0;
    for (at = 0; at < size; at += strlen(line + at) + 1)
        if (!strcmp(line + at, "--type=zygote") || !strcmp(line + at, "--type=renderer")) {
            ff_potoo_codecs_available();
            return;
        }
}

typedef struct PotooContext {
    void *decoder;
} PotooContext;

static av_cold int potoo_init(AVCodecContext *avctx)
{
    PotooContext *s = avctx->priv_data;
    PotooConfig config = {
        .codec = avctx->codec_id == AV_CODEC_ID_H264 ? POTOO_H264 : POTOO_AAC,
        .extradata = avctx->extradata,
        .extradata_size = avctx->extradata_size,
        .strict = !!(avctx->err_recognition & AV_EF_EXPLODE),
        .threads = avctx->thread_count,
        .low_delay = !(avctx->thread_type & FF_THREAD_FRAME),
        .width = avctx->width,
        .height = avctx->height,
        .sample_rate = avctx->sample_rate,
        .channels = avctx->ch_layout.nb_channels,
    };

    if (!ff_potoo_codecs_available())
        return AVERROR_DECODER_NOT_FOUND;
    if (avctx->codec_type == AVMEDIA_TYPE_AUDIO)
        avctx->sample_fmt = AV_SAMPLE_FMT_FLTP;
    s->decoder = codecs->open(&config);
    return s->decoder ? 0 : AVERROR_EXTERNAL;
}

static av_cold int potoo_close(AVCodecContext *avctx)
{
    PotooContext *s = avctx->priv_data;
    if (s->decoder)
        codecs->close(s->decoder);
    s->decoder = NULL;
    return 0;
}

static av_cold void potoo_flush(AVCodecContext *avctx)
{
    PotooContext *s = avctx->priv_data;
    if (s->decoder)
        codecs->flush(s->decoder);
}

static int video_frame(AVCodecContext *avctx, AVFrame *frame, const PotooFrame *in)
{
    enum AVPixelFormat format = in->pix_fmt ? av_get_pix_fmt(in->pix_fmt) : AV_PIX_FMT_NONE;
    int ret;

    if (format == AV_PIX_FMT_NONE)
        return AVERROR_PATCHWELCOME;
    if (avctx->width != in->width || avctx->height != in->height)
        if ((ret = ff_set_dimensions(avctx, in->width, in->height)) < 0)
            return ret;
    ff_set_sar(avctx, (AVRational){ in->sar_num, in->sar_den });
    avctx->pix_fmt                = format;
    avctx->color_range            = in->range;
    avctx->color_primaries        = in->primaries;
    avctx->color_trc              = in->trc;
    avctx->colorspace             = in->space;
    avctx->chroma_sample_location = in->chroma_location;
    avctx->has_b_frames           = in->reorder;

    frame->width  = in->width;
    frame->height = in->height;
    if ((ret = ff_get_buffer(avctx, frame, 0)) < 0)
        return ret;
    av_image_copy2(frame->data, frame->linesize, in->data, in->linesize, format, in->width, in->height);
    frame->pict_type = in->pict_type;
    if (in->interlaced)
        frame->flags |= AV_FRAME_FLAG_INTERLACED;
    if (in->top_field_first)
        frame->flags |= AV_FRAME_FLAG_TOP_FIELD_FIRST;
    return 0;
}

static int audio_frame(AVCodecContext *avctx, AVFrame *frame, const PotooFrame *in)
{
    int ret;

    if (in->samples <= 0 || in->channels <= 0)
        return AVERROR_INVALIDDATA;
    avctx->sample_rate = in->sample_rate;
    avctx->frame_size  = in->samples;
    av_channel_layout_uninit(&avctx->ch_layout);
    if (in->channel_mask) {
        if ((ret = av_channel_layout_from_mask(&avctx->ch_layout, in->channel_mask)) < 0)
            return ret;
    } else {
        avctx->ch_layout.order = AV_CHANNEL_ORDER_UNSPEC;
        avctx->ch_layout.nb_channels = in->channels;
    }
    if (avctx->ch_layout.nb_channels != in->channels)
        return AVERROR_INVALIDDATA;

    frame->nb_samples = in->samples;
    if ((ret = ff_get_buffer(avctx, frame, 0)) < 0)
        return ret;
    for (int i = 0; i < in->channels; i++)
        memcpy(frame->extended_data[i], in->data[i], in->samples * sizeof(float));
    return 0;
}

static int potoo_receive_frame(AVCodecContext *avctx, AVFrame *frame)
{
    PotooContext *s = avctx->priv_data;
    PotooFrame in;
    int ret;

    while ((ret = codecs->receive(s->decoder, &in)) == AVERROR(EAGAIN)) {
        AVPacket *pkt = av_packet_alloc();
        if (!pkt)
            return AVERROR(ENOMEM);
        ret = ff_decode_get_packet(avctx, pkt);
        if (ret == AVERROR_EOF)
            ret = codecs->send(s->decoder, NULL, 0, 0, 0, 0);
        else if (ret >= 0 && pkt->size > 0)
            ret = codecs->send(s->decoder, pkt->data, pkt->size, pkt->pts, pkt->dts,
                               !!(pkt->flags & AV_PKT_FLAG_KEY));
        av_packet_free(&pkt);
        if (ret < 0)
            return ret;
    }
    if (ret < 0)
        return ret;

    avctx->profile = in.profile;
    avctx->level   = in.level;
    ret = avctx->codec_type == AVMEDIA_TYPE_VIDEO ? video_frame(avctx, frame, &in)
                                                  : audio_frame(avctx, frame, &in);
    if (ret < 0)
        return ret;
    frame->pts     = in.pts;
    frame->pkt_dts = in.dts;
    if (in.key)
        frame->flags |= AV_FRAME_FLAG_KEY;
    else
        frame->flags &= ~AV_FRAME_FLAG_KEY;
    return 0;
}

const FFCodec ff_potoo_h264_decoder = {
    .p.name         = "h264",   /* Chromium allows decoders by name */
    CODEC_LONG_NAME("H.264 (Flatpak runtime)"),
    .p.type         = AVMEDIA_TYPE_VIDEO,
    .p.id           = AV_CODEC_ID_H264,
    .priv_data_size = sizeof(PotooContext),
    .init           = potoo_init,
    .close          = potoo_close,
    FF_CODEC_RECEIVE_FRAME_CB(potoo_receive_frame),
    .flush          = potoo_flush,
    .p.capabilities = AV_CODEC_CAP_DR1 | AV_CODEC_CAP_DELAY | AV_CODEC_CAP_OTHER_THREADS,
    .caps_internal  = FF_CODEC_CAP_SETS_FRAME_PROPS | FF_CODEC_CAP_INIT_CLEANUP |
                      FF_CODEC_CAP_NOT_INIT_THREADSAFE |
                      FF_CODEC_CAP_AUTO_THREADS,   /* Otherwise FFmpeg sets thread_count to 1 */
    .p.wrapper_name = "runtime",
};

const FFCodec ff_potoo_aac_decoder = {
    .p.name         = "aac",
    CODEC_LONG_NAME("AAC (Flatpak runtime)"),
    .p.type         = AVMEDIA_TYPE_AUDIO,
    .p.id           = AV_CODEC_ID_AAC,
    .priv_data_size = sizeof(PotooContext),
    .init           = potoo_init,
    .close          = potoo_close,
    FF_CODEC_RECEIVE_FRAME_CB(potoo_receive_frame),
    .flush          = potoo_flush,
    .p.capabilities = AV_CODEC_CAP_DR1 | AV_CODEC_CAP_DELAY | AV_CODEC_CAP_CHANNEL_CONF,
    .caps_internal  = FF_CODEC_CAP_SETS_FRAME_PROPS | FF_CODEC_CAP_INIT_CLEANUP |
                      FF_CODEC_CAP_NOT_INIT_THREADSAFE,
    .p.wrapper_name = "runtime",
};

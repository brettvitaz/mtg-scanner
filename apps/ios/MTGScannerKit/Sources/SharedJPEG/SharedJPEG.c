/* Research wrapper; upstream decoder source is unmodified. */
#include "SharedJPEG.h"
#include <stdlib.h>
#include <turbojpeg.h>
int shared_jpeg_decode(const uint8_t *source, size_t size, uint8_t **pixels, int *width, int *height) {
  if (!pixels || !width || !height) return -1;
  *pixels=NULL; *width=0; *height=0;
  if (!source || size<2 || size>32u*1024u*1024u) return -1;
  tjhandle decoder=tj3Init(TJINIT_DECOMPRESS);
  if (!decoder) return -2;
  int status=-3;
  if (tj3Set(decoder,TJPARAM_STOPONWARNING,1) ||
      tj3Set(decoder,TJPARAM_SCANLIMIT,100) ||
      tj3Set(decoder,TJPARAM_MAXMEMORY,64) ||
      tj3Set(decoder,TJPARAM_MAXPIXELS,16000000) ||
      tj3Set(decoder,TJPARAM_FASTDCT,0) ||
      tj3Set(decoder,TJPARAM_FASTUPSAMPLE,0)) goto done;
  if (tj3DecompressHeader(decoder,source,size)) {status=-4;goto done;}
  int w=tj3Get(decoder,TJPARAM_JPEGWIDTH),h=tj3Get(decoder,TJPARAM_JPEGHEIGHT);
  if (w<=0 || h<=0 || (uint64_t)w*(uint64_t)h>16000000u || (uint64_t)w*(uint64_t)h>SIZE_MAX/4) {status=-5;goto done;}
  int cs=tj3Get(decoder,TJPARAM_COLORSPACE);
  if (tj3Get(decoder,TJPARAM_PRECISION)!=8 || (cs!=TJCS_RGB && cs!=TJCS_YCbCr && cs!=TJCS_GRAY)) {status=-6;goto done;}
  uint8_t *out=malloc((size_t)w*(size_t)h*4);
  if (!out) {status=-7;goto done;}
  if (tj3Decompress8(decoder,source,size,out,0,TJPF_RGBA)) {free(out);status=-8;goto done;}
  *pixels=out;*width=w;*height=h;status=0;
done:
  tj3Destroy(decoder);return status;
}
void shared_jpeg_free(void *pixels) {free(pixels);}

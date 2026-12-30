#include <stddef.h>
#include <stdint.h>
int shared_jpeg_decode(const uint8_t *source, size_t size, uint8_t **pixels, int *width, int *height);
void shared_jpeg_free(void *pixels);

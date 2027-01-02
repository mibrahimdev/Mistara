#define STB_IMAGE_IMPLEMENTATION
#define STBI_ONLY_PNG
#define STBI_MAX_DIMENSIONS 32768
#include "stb_image_shim.h"
#include "stb_image.h"

#include <stddef.h>

int mistara_stb_info(const char *path, int *width, int *height) {
    int channels = 0;
    return stbi_info(path, width, height, &channels);
}

unsigned char *mistara_stb_load(const char *path, int *width, int *height) {
    int channels = 0;
    unsigned char *data = stbi_load(path, width, height, &channels, 4);
    if (!data) return NULL;
    /* Premultiply RGB by alpha, as CGImageAlphaInfo.premultipliedLast does on macOS.
       Opaque pixels (alpha 255) come through unchanged. */
    const size_t pixels = (size_t)(*width) * (size_t)(*height);
    for (size_t i = 0; i < pixels; i++) {
        unsigned int a = data[i * 4 + 3];
        if (a < 255) {
            data[i * 4 + 0] = (unsigned char)((data[i * 4 + 0] * a + 127) / 255);
            data[i * 4 + 1] = (unsigned char)((data[i * 4 + 1] * a + 127) / 255);
            data[i * 4 + 2] = (unsigned char)((data[i * 4 + 2] * a + 127) / 255);
        }
    }
    return data;
}

void mistara_stb_free(unsigned char *data) { stbi_image_free(data); }

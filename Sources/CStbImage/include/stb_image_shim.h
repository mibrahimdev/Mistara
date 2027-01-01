#ifndef MISTARA_STB_IMAGE_SHIM_H
#define MISTARA_STB_IMAGE_SHIM_H

/// Loads an image file as 8-bit RGBA, premultiplied by alpha (the form CoreGraphics gives on macOS,
/// so contrast and picture-diffing read the same bytes on Linux). The result is malloc'd; release it
/// with mistara_stb_free. Returns NULL when the file cannot be read as an image.
unsigned char *mistara_stb_load(const char *path, int *width, int *height);
void mistara_stb_free(unsigned char *data);

#endif

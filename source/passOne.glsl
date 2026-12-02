#include "common.glsl"

#define RED vec3(1, 0, 0)
#define BLUE vec3(0, 0, 1)
#define PINK vec3(1, 0, 1)

void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    // fragColor = vec4(1.0); return;
    buildBVH();

    fragColor = vec4(int(fragCoord.x) < PIXEL_DATA_ARRAY_SIZE
                         ? scenePixelDataArray[int(fragCoord.x)].xyz
                         : vec3(0.12, 0.3, 0.25),
                     1.0);
}

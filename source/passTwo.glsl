#include "common.glsl"

HitInfo marchRay(Ray ray, sampler2D acc) {
    HitInfo hit;
    return hit;
}
vec3 estimateNormal(const in Ray ray, const in HitInfo originalHit,
                    const in sampler2D accelerationData) {
    return vec3(0.0);
}

void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    discard;
    // Set the current seed number
    setSeed(fragCoord, uint(iFrame), iChannel3);

// Anti-aliasing
#if (ANTI_ALIASING == 0)
    vec2 jitter = vec2(0.0);
#else
    vec2 jitter = halton(iFrame % 16) - 0.5;
#endif

    // Calculate screen uv while taking account of aspect ratio
    vec2 uv = ((fragCoord + jitter) / iResolution.xy * 2.0 - 1.0) *
              vec2(iResolution.x / iResolution.y, 1.0);

    // Calculate the camera distance from FOV
    float cameraDist = 1.0f / tan(FOV * 0.5f * PI / 180.0f);

    // Get the current camera state & vectors
    vec3 cameraPos, cameraFwd, cameraUp, cameraRight;
    getCameraState(cameraPos, cameraFwd, cameraUp, cameraRight);

    // Calculate ray direction from the camera vectors
    vec3 rayDirection = normalize(vec3(uv, cameraDist));
    rayDirection =
        normalize(mat3(cameraRight, cameraUp, cameraFwd) * rayDirection);

    // Construct the final ray
    Ray ray = Ray(cameraPos, rayDirection);

    // Get the scene information for the g-buffer
    HitInfo sceneInfo = marchRay(ray, iChannel2);

    // Construct the g-buffer color
    // R & G - Packed normal
    // B - Distance
    // A - Encoded id information
    fragColor =
        sceneInfo.hit
            ? vec4(packNormal(estimateNormal(ray, sceneInfo, iChannel2)),
                   sceneInfo.dist, sceneInfo.materialID)
            : vec4(vec2(0.0), FAR, -1.0);
}

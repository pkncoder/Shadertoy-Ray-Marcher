#if GL_ES
precision highp float;
#endif

// ----------------- Settings -----------------

// Ray Marching
#define MAX_STEPS_RAY_MARCHING 80

// Render
#define SKYBOX_COLOR_MULT vec3(0.5)

#define MAX_BOUNCES 10
#define SAMPLES 1

#define MIN_BOUNCE_BEFORE_RUSSIAN_ROULETTE 3

#define ANTI_ALIASING 0

#define ACCUM 1

// Camera Settings
#define CAMERA_CENTER vec3(0.0, 0.0, 5.0)
#define CAMERA_Z_OFFSET 5.0

#define FOV 90.0

#define INITIAL_CAMERA_YAW 0.0
#define INITIAL_CAMERA_PITCH 0.0
#define INITIAL_CAMERA_ROLL 0.0

// Post Processing

// Switches
#define EXPOSURE 0
#define TONE_MAPPING 0
#define SRGB 0
#define FOG 0
#define VIGNETTE 0

// Settings
#define EXPOSURE_FACTOR 1.0

#define FOG_COLOR vec3(0.6, 0.1, 0.2)
#define FOG_DENSITY 0.6
#define FOG_ALPHA 0.7

#define VIGNETTE_COLOR vec3(0.0)
#define VIGNETTE_RADIUS 1.8
#define VIGNETTE_SOFTNESS 2.0

// ----------------- Definitions -----------------

#define MAX_SDFS 16

#define MAX_OPPERATIONS (MAX_SDFS / 2 - 1)

#define NODE_STRIDE 4

// ----------------- Numbers -----------------

// PI
#define PI 3.1415927
#define TWO_PI 6.2831853
#define INVERSE_PI 0.31830989
#define INVERSE_TWO_PI 0.15915494

// Eulers
#define EULERS 2.7182818

// Epsilons
#define EPSILON 0.001
#define NORMAL_NUDGE_EPSILON 0.01

// Camera
#define MIN_CAMERA_ANGLE 0.1
#define MAX_CAMERA_ANGLE (PI - MIN_CAMERA_ANGLE)

// Distance limiters
#define FAR 50.0

// ID definitions
#define SPHERE_ID 0
#define BOX_ID 1

#define UNION_ID 0

// ----------------- Structs -----------------

struct Ray {
    vec3 origin;
    vec3 direction;
};

struct Material {
    vec3 color;
    vec3 emmisive;

    float roughness;
    float metallic;
};

struct HitInfo {
    bool hit;

    float dist;
    vec3 hitPosition;

    vec3 normal;

    int materialID;
};

struct SDFInfo {
    float dist;
    int materialID;
};

struct DebugInfo {
    int stepsTaken;
    int boxTests;
    int textureFetches;
    int sdfEvaluations;

    bool tempBoolean;
    float tempFloat;
} debug;

// ----------------- Global Values -----------------

// Global random seed
uint seed;

// ----------------- Helper Functions -----------------

// Taken from Demofox Path Tracing 3 "https://www.shadertoy.com/view/ttfyzN"
// Orbit camera math - slightly modified by me on camera center and displacement
void getCameraState(out vec3 cameraPos, out vec3 cameraFwd, out vec3 cameraUp,
                    out vec3 cameraRight) {
    // Get the camera vectors based on the mousepos
    vec2 mouse = iMouse.xy;

    // If the mouse hasn't moved yet, start with the initial settings
    if (dot(mouse, vec2(1.0, 1.0)) == 0.0) {
        cameraPos = CAMERA_CENTER + vec3(0.0, 0.0, -CAMERA_Z_OFFSET);
        cameraFwd = vec3(0.0, 0.0, 1.0);
        cameraUp = vec3(0.0, 1.0, 0.0);
        cameraRight = vec3(1.0, 0.0, 0.0);
        return;
    }

    // Calculate the angle x and y needed to move to from the mouse
    float angleX = -mouse.x * 16.0 / float(iResolution.x);
    float angleY =
        mix(MIN_CAMERA_ANGLE, MAX_CAMERA_ANGLE, mouse.y / float(iResolution.y));

    // Rotate the camra, centered on the origin, scaled by offset
    cameraPos.x = sin(angleX) * sin(angleY) * CAMERA_Z_OFFSET;
    cameraPos.y = -cos(angleY) * CAMERA_Z_OFFSET;
    cameraPos.z = cos(angleX) * sin(angleY) * CAMERA_Z_OFFSET;

    // Offset the camera pos to the center
    cameraPos += CAMERA_CENTER;

    // Calculate the camera vectors
    cameraFwd = normalize(CAMERA_CENTER - cameraPos);
    cameraRight = normalize(cross(vec3(0.0, 1.0, 0.0), cameraFwd));
    cameraUp = normalize(cross(cameraFwd, cameraRight));
}

// Backup seed for when the blue noise texture isn't loaded
uint getBackupSeed(vec2 fragCoord, uint inputSeed) {
    return uint(fragCoord.x) * 1973u + uint(fragCoord.y) * 9277u +
               inputSeed * 26699u |
           1u;
}

// Seed pulled from blue noise
void setSeed(vec2 fragCoord, uint inputSeed, sampler2D noise) {

    // Pick a spot on the blue noise function and sample it
    vec2 noiseUV = fragCoord / 1024.0 +
                   fract(float(inputSeed) * vec2(0.6180339887, 0.7548776662));
    float blueNoise = texture(noise, noiseUV).r;

    // Inject it into the seed
    if (blueNoise > 0.0)
        seed = uint(blueNoise * 4294967295.0) ^ (inputSeed * uint(26699));
    else
        seed = getBackupSeed(fragCoord, inputSeed);
}

// Hash function for random uint
uint wang_hash() {
    seed = uint(seed ^ uint(61)) ^ uint(seed >> uint(16));
    seed *= uint(9);
    seed = seed ^ (seed >> 4);
    seed *= uint(0x27d4eb2d);
    seed = seed ^ (seed >> 15);
    return seed;
}

// Random float one from [0-1]
float randomNormalizedFloat() { return float(wang_hash()) / float(-1u); }

// Random normalized unit vector
vec3 randomUnitVector() {
    float z = randomNormalizedFloat() * 2.0f - 1.0f;
    float a = randomNormalizedFloat() * 6.28318530718;
    float r = sqrt(1.0f - z * z);
    return vec3(r * cos(a), r * sin(a), z);
}

// Halton 2, 3 series for anti-aliasing
vec2 halton(int index) {
    const vec2 coprimes = vec2(2.0f, 3.0f);
    vec2 s = vec2(index, index);
    vec4 a = vec4(1, 1, 0, 0);
    while (s.x > 0. && s.y > 0.) {
        a.xy = a.xy / coprimes;
        a.zw += a.xy * mod(s, coprimes);
        s = floor(s / coprimes);
    }
    return a.zw;
}

// Helper to avoid sin(0) returing 0
vec2 signNotZero(vec2 v) {
    return mix(vec2(-1.0), vec2(1.0), step(vec2(0.0), v));
}

// Packs a 3D unit normal into a 2D vector in the range [-1, 1]
vec2 packNormal(vec3 normal) {
    vec2 p = normal.xy / (abs(normal.x) + abs(normal.y) + abs(normal.z));
    return (normal.z <= 0.0) ? (1.0 - abs(p.yx)) * signNotZero(p) : p;
}

// Unpacks a 2D normal vector back into a 3D normal vector
vec3 unpackNormal(vec2 packedNormal) {
    vec3 n =
        vec3(packedNormal.xy, 1.0 - abs(packedNormal.x) - abs(packedNormal.y));
    if (n.z < 0.0) {
        n.xy = (1.0 - abs(n.yx)) * signNotZero(n.xy);
    }
    return normalize(n);
}

// Fetch the material of an id from the materials list
void fetchMaterial(out Material material, int materialID) {
    Material materials[7];

    materials[0] = Material(vec3(0.2, 0.7, 0.3), vec3(0.0), 1.0, 0.0);
    materials[1] = Material(vec3(1.0), vec3(0.8), 1.0, 0.0);
    materials[2] = Material(vec3(0.7, 0.8, 0.95), vec3(0.0), 1.0, 0.0);
    materials[3] = Material(vec3(0.7, 0.5, 0.5), vec3(0.0), 1.0, 0.0);
    materials[4] = Material(vec3(1.0), vec3(0.3, 0.2, 0.9), 1.0, 0.0);
    materials[5] = Material(vec3(0.8, 0.6, 0.4), vec3(0.0), 1.0, 0.0);
    materials[6] = Material(vec3(1.0), vec3(0.5, 0.1, 0.8), 1.0, 0.0);

    material = materials[materialID];
}

// Helper function to unpack G-Buffer data and retrieve hit/material properties
bool unpackGBuffer(const in Ray ray, out HitInfo hit, out Material material,
                   in sampler2D gBufferChannel, vec2 fragCoord) {
    // Get the g-buffer information
    vec4 gBuffer = texelFetch(gBufferChannel, ivec2(fragCoord), 0);

    // Get the hit information
    float dist = gBuffer.z;
    float encodedID = gBuffer.w;

    // Set hit info
    hit.hit = dist < FAR;
    hit.dist = dist;
    hit.normal = unpackNormal(gBuffer.xy); // Unpack the normal
    hit.hitPosition = ray.origin + ray.direction * hit.dist;

    // Send out the material
    fetchMaterial(material, int(gBuffer.w));

    return hit.hit;
}

// ----------------- Intersection Functions -----------------

SDFInfo sphereSDF(vec3 rayPosition, vec3 center, float radius) {
    SDFInfo sdfInfo;

    sdfInfo.dist = length(center - rayPosition) - radius;

    debug.sdfEvaluations++;

    return sdfInfo;
}

SDFInfo boxSDF(vec3 rayPosition, vec3 center, vec3 bounds) {
    SDFInfo sdfInfo;

    vec3 q = abs(center - rayPosition) - bounds;
    sdfInfo.dist = length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0);

    debug.sdfEvaluations++;

    return sdfInfo;
}

// https://www.reddit.com/r/opengl/comments/8ntzz5/fast_glsl_ray_box_intersection/
vec2 rayBoxIntersection(const Ray r, const vec3 boxMin, const vec3 boxMax) {
    vec3 tbot = 1.0 / r.direction * (boxMin - r.origin);
    vec3 ttop = 1.0 / r.direction * (boxMax - r.origin);
    vec3 tmin = min(ttop, tbot);
    vec3 tmax = max(ttop, tbot);
    vec2 t = max(tmin.xx, tmin.yz);
    float t0 = max(t.x, t.y);
    t = min(tmax.xx, tmax.yz);
    float t1 = min(t.x, t.y);
    // hit.tmin = t0;
    // hit.tmax = t1;
    bool didHit = t1 > max(t0, 0.0);

    debug.boxTests++;

    return didHit ? vec2(t0, t1) : vec2(FAR);
}

// ----------------- Entity Operations & Modifiers -----------------

// Pure Boolean operations
SDFInfo unionOperation(SDFInfo objectA, SDFInfo objectB) {
    SDFInfo sdfInfo;

    bool pickA = objectA.dist < objectB.dist;

    sdfInfo.dist = pickA ? objectA.dist : objectB.dist;
    sdfInfo.materialID = pickA ? objectA.materialID : objectB.materialID;

    return sdfInfo;
}

struct NodeInfo {
    vec3 aabbMin, aabbMax;
    int leftNodeIndex, rightNodeIndex;
    vec4 params1, params2;
    bool leaf;
    int index;
};

NodeInfo getNode(int nodeID, sampler2D accelerationTexture) {
    NodeInfo node;
    node.index = nodeID;

    vec4 aabbNodeLeft =
        texelFetch(accelerationTexture, ivec2(nodeID * 4, 0), 0);
    vec4 aabbNodeRight =
        texelFetch(accelerationTexture, ivec2(nodeID * 4 + 1, 0), 0);

    node.aabbMin = aabbNodeLeft.rgb;
    node.aabbMax = aabbNodeRight.rgb;

    node.leftNodeIndex = int(aabbNodeLeft.a);
    node.rightNodeIndex = int(aabbNodeRight.a);

    node.params1 = texelFetch(accelerationTexture, ivec2(nodeID * 4 + 2, 0), 0);
    node.params2 = texelFetch(accelerationTexture, ivec2(nodeID * 4 + 3, 0), 0);

    node.leaf = node.leftNodeIndex == -1;

    debug.textureFetches += 4;

    return node;
}

// SDFInfo map(const in Ray ray, const in sampler2D accelerationData, int
// startingNodeID, bool stopOnFirstLeaf) {
//     SDFInfo sdfInfo;
//     sdfInfo.dist = FAR;

//     NodeInfo node;
//     int currentNode = 0;
//     int rightNodeStack[16];
//     int stackPointer = -1;

//     for (int i = 0; i < 16; i++) {

//         if (stackPointer == -2) break;

//         node = getNode(currentNode, accelerationData);
//         if (rayBoxIntersection(ray, node.aabbMin, node.aabbMax) == FAR) {
//             // If it is a leaf, just go to the next node, otherwise pop a
//             node off the stack currentNode = node.leaf ? currentNode + 1 :
//             rightNodeStack[stackPointer--]; continue;
//         }

//         // Check to see if this is a leaf
//         if (node.leaf) {

//             float currentNodeDistance = 0.0;
//             int currentNodeObjectID = int(node.params2.a) % 100;

//             switch (currentNodeObjectID) {
//                 case SPHERE_ID:
//                     currentNodeDistance = sphereSDF(ray.origin,
//                     node.params1.xyz, node.params1.a).dist; break;
//                 case BOX_ID:
//                     currentNodeDistance = boxSDF(ray.origin,
//                     node.params1.xyz, node.params2.xyz).dist; break;
//                 default:
//                     break;
//             }

//             // Do sdf eval - temp to render the bounding boxes
//             sdfInfo.materialID = sdfInfo.dist < currentNodeDistance ?
//             sdfInfo.materialID : int(node.params2.a / 100.0); sdfInfo.dist =
//             min(sdfInfo.dist, currentNodeDistance); sdfInfo.nodeID =
//             sdfInfo.dist < currentNodeDistance ? sdfInfo.nodeID :
//             currentNode;

//             //if (stopOnFirstLeaf) return sdfInfo;

//         } else {
//             // Push this node to the stack
//             rightNodeStack[++stackPointer] = node.rightNodeIndex;
//         }

//         currentNode++;
//     }

//     return sdfInfo;
// }

// // Run the ray marching (sphere tracing) algorithm
// HitInfo marchRay(const in Ray cameraRay, const in sampler2D accelerationData)
// {

//     Ray ray = cameraRay;
//     HitInfo hitInfo;
//     hitInfo.hit = false;

//     // Save the total distance travelled
//     float totalDistanceTravelled = 0.0;

//     SDFInfo mappedSceneSDF;
//     mappedSceneSDF.dist = 0.0;
//     mappedSceneSDF.nodeID = 0;

//     // Loop until broken or max steps have been reached
//     for (int i = 0; i < MAX_STEPS_RAY_MARCHING; i++) {
//         // Step forward the ray by the last itteration's travel distance
//         ray.origin += ray.direction * mappedSceneSDF.dist;

//         // Map the current scene from the new ray origin
//         mappedSceneSDF = map(ray, accelerationData, mappedSceneSDF.nodeID,
//         mappedSceneSDF.nodeID != 0);

//         // Update the total distance traveled
//         totalDistanceTravelled += mappedSceneSDF.dist;

//         // No hit condition
//         if (totalDistanceTravelled >= FAR) break;

//         // Hit condition
//         if (mappedSceneSDF.dist < EPSILON) {
//             hitInfo.hit = true;
//             hitInfo.dist = totalDistanceTravelled;
//             hitInfo.hitPosition = ray.origin;
//             hitInfo.materialID = mappedSceneSDF.materialID;
//             break;
//         }
//     }

//     return hitInfo;
// }

// // Estimate the normal with a 4-tap - code taken from iq
// vec3 estimateNormal(const in Ray ray, const in HitInfo originalHit, const in
// sampler2D accelerationData) {
//     vec3 rayPosition = ray.origin + ray.direction * originalHit.dist;

//     const vec2 k = vec2(1,-1);
//     return normalize( k.xyy*map(Ray(rayPosition + k.xyy*EPSILON,
//     ray.direction), accelerationData, 0, false).dist +
//                       k.yyx*map(Ray(rayPosition + k.yyx*EPSILON,
//                       ray.direction), accelerationData, 0, false).dist +
//                       k.yxy*map(Ray(rayPosition + k.yxy*EPSILON,
//                       ray.direction), accelerationData, 0, false).dist +
//                       k.xxx*map(Ray(rayPosition + k.xxx*EPSILON,
//                       ray.direction), accelerationData, 0, false).dist);
// }

// ----------------- BVH Builder -----------------

#include "common.glsl"

struct MapInfo {
    float dist;
    int materialID;
};

struct TestLeafInfo {
    int nodeIndex;
    float boundingBoxMin;
    float boundingBoxMax;
};

#define NODE_INDEX_STACK_SIZE MAX_OPPERATIONS

#define NODE_CACHE_LIMIT 4
#define TEST_LEAF_INFO_ARRAY_SIZE MAX_SDFS

int totalHitLeafNodes = 0;

NodeInfo hitLeafNodeCache[NODE_CACHE_LIMIT];
int hitLeafCachePointer = 0;

TestLeafInfo hitLeafNodeIndexArray[TEST_LEAF_INFO_ARRAY_SIZE];
int hitLeafIndexStackPointer = 0;

SDFInfo evaluateSDF(Ray ray, NodeInfo node) {
    SDFInfo sdf;
    int sdfID = int(node.params2.a) % 100;

    switch (sdfID) {
    case SPHERE_ID:
        sdf = sphereSDF(ray.origin, node.params1.xyz, node.params1.a);
        break;
    case BOX_ID:
        sdf = boxSDF(ray.origin, node.params1.xyz, node.params2.xyz);
        break;
    default:
        break;
    }

    sdf.materialID = int(node.params2.a / 100.0);

    return sdf;
}

// Originally based on
// https://github.com/sivansh11/bvh/blob/master/src/traversal.cpp
MapInfo map(const in Ray ray, NodeInfo rootNode) {

    // Define the structs
    MapInfo mapInfo;
    NodeInfo node = rootNode;

    // Set the default map values
    mapInfo.dist = FAR;
    mapInfo.materialID = 0;

    // Define the node stack
    int nodeIndexStack[NODE_INDEX_STACK_SIZE];
    int stackPointer = 0;

    while (true) {

        int leftNodeIndex = node.leftNodeIndex;
        int rightNodeIndex = node.rightNodeIndex;

        // Fetch left & right
        NodeInfo childLeft = getNode(node.leftNodeIndex, iChannel2);
        NodeInfo childRight = getNode(node.rightNodeIndex, iChannel2);

        vec2 aabbDistsLeft =
            rayBoxIntersection(ray, childLeft.aabbMin, childLeft.aabbMax);
        vec2 aabbDistsRight =
            rayBoxIntersection(ray, childRight.aabbMin, childRight.aabbMax);

        // Create leaf test booleans
        bool didLeftHitAndLeaf = aabbDistsLeft.x < FAR && childLeft.leaf;
        bool didRightHitAndLeaf = aabbDistsRight.x < FAR && childRight.leaf;

        SDFInfo closerSDF;
        NodeInfo closerNode;
        closerSDF.dist = FAR;

        // Evaluate nodes
        if (didLeftHitAndLeaf && didRightHitAndLeaf) {
            closerSDF = evaluateSDF(ray, childLeft);
            SDFInfo rightSDF = evaluateSDF(ray, childRight);

            bool rightSDFCloser = closerSDF.dist > rightSDF.dist;

            if (rightSDFCloser) {
                closerNode = childRight;

            } else {
                closerNode = childLeft;
            }

            hitLeafNodeCache[hitLeafCachePointer++] = childLeft;
            hitLeafNodeIndexArray[hitLeafIndexStackPointer++] =
                TestLeafInfo(leftNodeIndex, aabbDistsLeft.x, aabbDistsLeft.y);

            hitLeafNodeCache[hitLeafCachePointer++] = childRight;
            hitLeafNodeIndexArray[hitLeafIndexStackPointer++] = TestLeafInfo(
                rightNodeIndex, aabbDistsRight.x, aabbDistsRight.y);
            closerSDF.dist = rightSDFCloser ? rightSDF.dist : closerSDF.dist;
            closerSDF.materialID =
                rightSDFCloser ? rightSDF.materialID : closerSDF.materialID;

            totalHitLeafNodes += 2;
        } else if (didLeftHitAndLeaf) {
            closerSDF = evaluateSDF(ray, childLeft);

            closerNode = childLeft;
            hitLeafNodeCache[hitLeafCachePointer++] = childLeft;

            hitLeafNodeIndexArray[hitLeafIndexStackPointer++] =
                TestLeafInfo(leftNodeIndex, aabbDistsLeft.x, aabbDistsLeft.y);

            totalHitLeafNodes++;
        } else if (didRightHitAndLeaf) {
            closerSDF = evaluateSDF(ray, childRight);

            closerNode = childRight;
            hitLeafNodeCache[hitLeafCachePointer++] = childRight;

            hitLeafNodeIndexArray[hitLeafIndexStackPointer++] = TestLeafInfo(
                rightNodeIndex, aabbDistsRight.x, aabbDistsRight.y);

            totalHitLeafNodes++;
        }

        mapInfo.materialID = closerSDF.dist < mapInfo.dist
                                 ? closerSDF.materialID
                                 : mapInfo.materialID;
        mapInfo.dist =
            closerSDF.dist < mapInfo.dist ? closerSDF.dist : mapInfo.dist;

        // Create opperation test booleans
        bool didLeftHitAndNotLeaf = aabbDistsLeft.x < FAR && !childLeft.leaf;
        bool didRightHitAndNotLeaf = aabbDistsRight.x < FAR && !childRight.leaf;

        // Check for branches and set next node
        if (didLeftHitAndNotLeaf && didRightHitAndNotLeaf) {
            if (stackPointer >= NODE_INDEX_STACK_SIZE)
                break;

            if (aabbDistsLeft.x <= aabbDistsRight.x) {
                node = childLeft;
                nodeIndexStack[stackPointer++] = rightNodeIndex;
            } else {
                node = childRight;
                nodeIndexStack[stackPointer++] = leftNodeIndex;
            }
        } else if (didLeftHitAndNotLeaf) {
            node = childLeft;
        } else if (didRightHitAndNotLeaf) {
            node = childRight;
        } else {
            if (stackPointer == 0)
                break;

            node = getNode(nodeIndexStack[--stackPointer], iChannel2);
        }
    }

    return mapInfo;
}

// Run the ray marching (sphere tracing) algorithm
HitInfo marchRay(const in Ray cameraRay) {

    // Define the structs to be used
    Ray ray = cameraRay;
    HitInfo marchInfo;
    MapInfo mappedSceneSDF;

    // Set default marching info
    marchInfo.hit = false;
    marchInfo.dist = 0.0;
    marchInfo.hitPosition = vec3(0.0);

    // Fetch the root node
    NodeInfo rootNode = getNode(0, iChannel2);
    if (rootNode.leaf) {
        vec2 rootAABBTestDists =
            rayBoxIntersection(ray, rootNode.aabbMin, rootNode.aabbMax);
        if (rootAABBTestDists.x >= FAR)
            return marchInfo;

        hitLeafNodeCache[hitLeafCachePointer++] = rootNode;
        hitLeafNodeIndexArray[hitLeafIndexStackPointer++] =
            TestLeafInfo(0, rootAABBTestDists.x, rootAABBTestDists.y);
        totalHitLeafNodes++;

    } else {
        MapInfo mappedSceneSDF = map(ray, rootNode);

        if (mappedSceneSDF.dist >= FAR)
            return marchInfo;
    }

    // Set the inital stepLength and total distance by the first jump
    float stepLength = mappedSceneSDF.dist;
    float totalDistanceTravled = stepLength;

    // Loop until broken or max steps have been reached
    for (debug.stepsTaken = 0; debug.stepsTaken < MAX_STEPS_RAY_MARCHING;
         debug.stepsTaken++) {

        ray.origin += ray.direction * stepLength;

        SDFInfo closestSDF;
        closestSDF.dist = FAR;

        for (int i = 0; i < totalHitLeafNodes; i++) {

            // Get the current testNodeInfo
            TestLeafInfo currentLeafInfo = hitLeafNodeIndexArray[i];

            // Validate the current testLeafNodeInfo
            bool currentLeafOutBounds;

            // Test against the current ray position
            currentLeafOutBounds =
                totalDistanceTravled > currentLeafInfo.boundingBoxMax;

            if (currentLeafOutBounds)
                continue;

            // Fetch & Evaluate the current node
            NodeInfo currentLeaf = hitLeafNodeCache[i];

            SDFInfo currentSDF = evaluateSDF(ray, currentLeaf);

            if (currentSDF.dist < closestSDF.dist)
                closestSDF = currentSDF;
        }

        stepLength = closestSDF.dist;
        totalDistanceTravled += stepLength;

        // Miss condition
        if (totalDistanceTravled >= FAR) {
            break;
        }

        // Hit condition
        if (stepLength <= EPSILON) {
            marchInfo.hit = true;
            marchInfo.dist = totalDistanceTravled;
            marchInfo.hitPosition = ray.origin;
            marchInfo.materialID = closestSDF.materialID;
            break;
        }
    }

    return marchInfo;
}

// Sky coloring
vec3 colorSky(const in Ray ray) {
    vec3 sunDir = normalize(vec3(0.4, 0.8, 0.3));
    float sunDot = max(dot(ray.direction, sunDir), 0.0);

    // Horizon/zenith gradient
    float t = max(ray.direction.y, 0.0);
    vec3 sky = mix(vec3(0.7, 0.85, 1.0), vec3(0.15, 0.35, 0.7), pow(t, 0.6));

    // Sun disc + halo
    sky += vec3(1.2, 1.0, 0.6) * pow(sunDot, 128.0) * 8.0; // disc
    sky += vec3(0.9, 0.7, 0.4) * pow(sunDot, 4.0) * 0.4;   // halo

    // Multiply the final sky color by an exposure amount
    return sky * SKYBOX_COLOR_MULT;
}

void mainImage(out vec4 fragColor, in vec2 fragCoord) {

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
    HitInfo sceneInfo = marchRay(ray);
    Material mat;
    fetchMaterial(mat, sceneInfo.materialID);

    vec3 color = sceneInfo.hit ? mat.color : colorSky(ray);

    float totalBoxTestDebugRange = 20.0;
    float totalStepsDebugRange = 20.0;
    float totalTextureFetchesDebugRange = 29.0;

    // color += vec3(1.0 / totalBoxTestDebugRange, 0.0, float(debug.boxTests) <
    //     totalBoxTestDebugRange ? 0.0 : 1.0) * float(debug.boxTests);
    color += vec3(1.0 / totalStepsDebugRange, 0.0,
                  float(debug.stepsTaken) < totalStepsDebugRange ? 0.0 : 1.0) *
             float(debug.stepsTaken);
    // color += vec3(1.0 / totalTextureFetchesDebugRange, 0.0,
    // float(debug.textureFetches) < totalTextureFetchesDebugRange ? 0.0 : 1.0)
    // * float(debug.textureFetches);

    // debug.tempBoolean = true;
    fragColor = vec4(false ? vec3(0.0, 1.0, 0.0) : color, 0.0);
}

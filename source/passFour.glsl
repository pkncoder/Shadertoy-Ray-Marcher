#include "common.glsl"

struct MapInfo {
    float dist;
    int materialID;

    NodeInfo closestNode;

    float testBoundMin;
    float testBoundMax;
};

struct SDFTestInfo {
    SDFInfo sdf;
    bool targetNodeIsValid;
};

#define NODE_INDEX_STACK_SIZE 16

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

SDFTestInfo testTargetNode(Ray ray, NodeInfo targetNode,
                           float maxTravelDistance) {
    SDFTestInfo test;

    SDFInfo sdfInfo = evaluateSDF(ray, targetNode);
    test.sdf = sdfInfo;

    test.targetNodeIsValid = sdfInfo.dist < maxTravelDistance;
    return test;
}

float[4] Swap(float values[4], int a, int b) {
    float temp = values[a];
    values[a] = values[b];
    values[b] = temp;

    return values;
}

float[4] Sort4Ascending(float values[4]) {
    if (values[0] > values[2])
        values = Swap(values, 0, 2);
    if (values[1] > values[3])
        values = Swap(values, 1, 3);

    if (values[0] > values[1])
        values = Swap(values, 0, 1);
    if (values[2] > values[3])
        values = Swap(values, 2, 3);

    if (values[1] > values[2])
        values = Swap(values, 1, 2);

    return values;
}

// Originally based on
// https://github.com/sivansh11/bvh/blob/master/src/traversal.cpp
MapInfo map(const in Ray ray, NodeInfo rootNode, int skipNodeIndex) {

    // Define the structs
    MapInfo mapInfo;
    NodeInfo node = rootNode;

    // Set the default map values
    mapInfo.dist = FAR;
    mapInfo.materialID = 0;

    mapInfo.testBoundMin = FAR;
    mapInfo.testBoundMax = FAR;

    // Define the node stack
    int nodeIndexStack[NODE_INDEX_STACK_SIZE];
    int stackPointer = 0;

    // TODO: add back a while loop exit instead of another branch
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

        {
            float oldTestBoundMin = mapInfo.testBoundMin;
            float oldTestBoundMax = mapInfo.testBoundMax;

            float minDistsArr[4] =
                float[](childLeft.leaf ? aabbDistsLeft.x : FAR,
                        childLeft.leaf ? aabbDistsLeft.y : FAR,
                        childRight.leaf ? aabbDistsRight.x : FAR,
                        childRight.leaf ? aabbDistsRight.y : FAR);

            if (leftNodeIndex == skipNodeIndex) {
                minDistsArr[0] = FAR;
                minDistsArr[1] = FAR;
            } else if (rightNodeIndex == skipNodeIndex) {
                minDistsArr[2] = FAR;
                minDistsArr[3] = FAR;
            }

            float sortedMinArr[] = Sort4Ascending(minDistsArr);

            if (sortedMinArr[0] < mapInfo.testBoundMin)
                mapInfo.testBoundMin = sortedMinArr[0];

            if (mapInfo.testBoundMin == sortedMinArr[0]) {
                if (oldTestBoundMin < sortedMinArr[1] &&
                    oldTestBoundMin < mapInfo.testBoundMax) {
                    mapInfo.testBoundMax = oldTestBoundMin;
                } else if (oldTestBoundMin > sortedMinArr[1] &&
                           sortedMinArr[1] < mapInfo.testBoundMax) {
                    mapInfo.testBoundMax = sortedMinArr[1];
                }
            } else if (sortedMinArr[0] < mapInfo.testBoundMax) {
                mapInfo.testBoundMax = sortedMinArr[0];
            }
        }

        // Create leaf test booleans
        bool didLeftHitAndLeaf = aabbDistsLeft.x < FAR && childLeft.leaf &&
                                 leftNodeIndex != skipNodeIndex;
        bool didRightHitAndLeaf = aabbDistsRight.x < FAR && childRight.leaf &&
                                  rightNodeIndex != skipNodeIndex;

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

            closerSDF.dist = rightSDFCloser ? rightSDF.dist : closerSDF.dist;
            closerSDF.materialID =
                rightSDFCloser ? rightSDF.materialID : closerSDF.materialID;
        } else if (didLeftHitAndLeaf) {
            closerSDF = evaluateSDF(ray, childLeft);
            closerNode = childLeft;
        } else if (didRightHitAndLeaf) {
            closerSDF = evaluateSDF(ray, childRight);
            closerNode = childRight;
        }

        bool chooseCurrentSDF = closerSDF.dist < mapInfo.dist;

        if (chooseCurrentSDF) {
            mapInfo.closestNode = closerNode;
        }

        mapInfo.materialID = closerSDF.dist < mapInfo.dist
                                 ? closerSDF.materialID
                                 : mapInfo.materialID;
        mapInfo.dist =
            closerSDF.dist < mapInfo.dist ? closerSDF.dist : mapInfo.dist;

        // Create opperation test booleans
        bool didLeftHitAndNotLeaf = aabbDistsLeft.x < FAR && !childLeft.leaf &&
                                    leftNodeIndex != skipNodeIndex;
        bool didRightHitAndNotLeaf = aabbDistsRight.x < FAR &&
                                     !childRight.leaf &&
                                     rightNodeIndex != skipNodeIndex;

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

    // Set default marching info
    marchInfo.hit = false;
    marchInfo.dist = 0.0;
    marchInfo.hitPosition = vec3(0.0);

    float totalDistanceTravled = 0.0;

    // Fetch the root node
    NodeInfo rootNode = getNode(0, iChannel2);

    MapInfo mappedSceneSDF = map(ray, rootNode, -2);
    if (mappedSceneSDF.dist >= FAR)
        return marchInfo;

    NodeInfo targetNode = mappedSceneSDF.closestNode;
    int targetNodeIndex = targetNode.index;
    SDFTestInfo targetNodeInfo;

    ray.origin += ray.direction * mappedSceneSDF.testBoundMin;
    totalDistanceTravled += mappedSceneSDF.testBoundMin;

    float aabbRemainingDist =
        mappedSceneSDF.testBoundMax - mappedSceneSDF.testBoundMin;

    debug.tempFloat = -1.0;

    float stepLength = 0.0;

    bool mapSceneOverride = false;

    // Loop until broken or max steps have been reached
    for (debug.stepsTaken = 0; debug.stepsTaken < MAX_STEPS_RAY_MARCHING;
         debug.stepsTaken++) {

        ray.origin += ray.direction * stepLength;

        if (!mapSceneOverride) {

            // Increase the ray by the step length
            aabbRemainingDist -= stepLength;
    
            // Get the target node distance
            targetNodeInfo = testTargetNode(ray, targetNode, aabbRemainingDist);
    
            if (!targetNodeInfo.targetNodeIsValid) {
                // ray.origin += ray.direction * (aabbRemainingDist + EPSILON);
                // totalDistanceTravled += aabbRemainingDist + EPSILON;
    
                // WARN: skipping targetNodeIndex can cause issues if only
                // temporarly going through an aabb
                // mappedSceneSDF = map(ray, rootNode, -2);
                // if (mappedSceneSDF.dist >= FAR)
                //     break;
    
                // aabbRemainingDist =
                //     mappedSceneSDF.testBoundMax - mappedSceneSDF.testBoundMin;
                // debug.tempFloat = aabbRemainingDist;
                
                // // if (aabbEnterToExitDist < EPSILON) { debug.temp = true; break; }
                // targetNode = mappedSceneSDF.closestNode;
    
                // // if (targetNode.index == targetNodeIndex) { debug.temp = true;
                // // break; }
                // targetNodeIndex = targetNode.index;
    
                stepLength = 0.0;

                mapSceneOverride = true;
    
                continue;
            }
    
            // Update the step length for next ittr
            stepLength = targetNodeInfo.sdf.dist;
    
            // Add to the total travel distance
            totalDistanceTravled += targetNodeInfo.sdf.dist;
    
            // Subtract the aabbRemainingDist
            aabbRemainingDist -= stepLength;
        } else {
            mappedSceneSDF = map(ray, rootNode, -2);

        }
             
        stepLength = mapSceneOverride ? mappedSceneSDF.dist : targetNodeInfo.sdf.dist;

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
            marchInfo.materialID = mapSceneOverride ? mappedSceneSDF.materialID : targetNodeInfo.sdf.materialID;
            break;
        }
    }

    /*

    Map vs. TargetNode

    Map is a full-scene march - returning the distance of the closest node +
    information about it TargetNode is a fancy evaluateSDF() function that just
    evaluates the node given to it

    The goal of the new alg. is to only waste time running map() whenever
     \ there is no current target node. This will happen when:
     \   a). It is the start of marchRay() and we have no scene info
     \   b). The current targetNode has been invalidated (missed basically)

    How we will check for missing target node is by some aabb bounds.

    Once the ray has entered the aabb, it will keep marching until it either
     \ hits or exits its bounds. Hit will be tested by epsilon as always, but
     \ exit will be tested by basically an aabbMax. Assuming 1 primitive in
     \ the scene - aabbMin & max will just be that node's aabb. However, if
     \ there are at least 2 overlapping nodes - the aabb will become the
     \ space between the two aabbs. This is to avoid skipping a node due to
     \ it overlapping a target node.

    The space between the 2 nodes will be the first and second closest aabbs
     \ specifically between leafs (or sdfs). This information will be
     \ returned by map().

    Aside from skipping boxTests, assuming we keep the NodeInfo struct from
     \ the selected leaf node (sdf), we can also skip the texture fetch.
     \ Hypothetically, this will greatly reduce the total number of texture
     \ fetches required to render the scene.


    Setting up for march loop

        1. Define structs & variables
        2. Fetch rootNode for map() - may be replaced for simplicity or if
         \ children become curr + 1, curr + 2
        3. Find TargetNode by running map()

    Traverse loop

        1. Update rayOrigin
        2. Get the targetNode's distance
        3. Check the targetNode's valididy
            a. If valid - Update totalDist & check for exit conds.
            b. If not valid - Re-run map and get the new targetNode

    Post loop

        1. Return out the marching info

    What's required from map():
      - distance & materialID
      - closest node
      - targetDistNear
      - targetDistFar

    What's needed from testTargetNode
      - distance & materialID
      - targetNodeIsValid
    */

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
    float totalTextureFetchesDebugRange = 400.0;

    // color += vec3(1.0 / totalBoxTestDebugRange, 0.0, float(debug.boxTests) <
    //     totalBoxTestDebugRange ? 0.0 : 1.0) * float(debug.boxTests);
    // color += vec3(1.0 / totalStepsDebugRange, 0.0,
    //               float(debug.stepsTaken) < totalStepsDebugRange ? 0.0 : 1.0) *
    //          float(debug.stepsTaken);
    // color += vec3(1.0 / totalTextureFetchesDebugRange, 0.0,
    // float(debug.textureFetches) < totalTextureFetchesDebugRange ? 0.0 : 1.0)
    // * float(debug.textureFetches);

    // debug.tempBoolean = true;
    fragColor = vec4(false ? vec3(0.0, 1.0, 0.0) : color, 0.0);
}

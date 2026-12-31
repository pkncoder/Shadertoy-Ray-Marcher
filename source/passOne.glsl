#include "common.glsl"

#define RED vec3(1, 0, 0)
#define BLUE vec3(0, 0, 1)
#define PINK vec3(1, 0, 1)

#define OPPERATION_STACK_SIZE MAX_OPPERATIONS
#define PIXEL_DATA_ARRAY_SIZE ((MAX_SDFS + MAX_OPPERATIONS) * NODE_STRIDE)

// Globals

int currentNodeIndex = -1;

int opperationStack[OPPERATION_STACK_SIZE];
int opperationStackIndex = -1;

int pushOpp(int opperationNodeID,
            inout vec4 scenePixelDataArray[PIXEL_DATA_ARRAY_SIZE]) {

    // Increase stack Id and then "push" the node on the stack
    opperationStack[++opperationStackIndex] = opperationNodeID;

    return opperationNodeID;
}

int popOpp(inout vec4 scenePixelDataArray[PIXEL_DATA_ARRAY_SIZE]) {

    int opperationNodePixelIndex =
        opperationStack[opperationStackIndex] * NODE_STRIDE;

    // Fetch the l/r node aabbs
    vec3 leftAABBMin =
        scenePixelDataArray
            [int(scenePixelDataArray[opperationNodePixelIndex].a) * NODE_STRIDE]
                .xyz;
    vec3 leftAABBMax =
        scenePixelDataArray[int(scenePixelDataArray[opperationNodePixelIndex]
                                    .a) *
                                NODE_STRIDE +
                            1]
            .xyz;

    vec3 rightAABBMin =
        scenePixelDataArray
            [int(scenePixelDataArray[opperationNodePixelIndex + 1].a) *
             NODE_STRIDE]
                .xyz;
    vec3 rightAABBMax =
        scenePixelDataArray
            [int(scenePixelDataArray[opperationNodePixelIndex + 1].a) *
                 NODE_STRIDE +
             1]
                .xyz;

    // Calc and set the current stack's aabbs
    scenePixelDataArray[opperationNodePixelIndex].xyz =
        min(leftAABBMin, rightAABBMin);
    scenePixelDataArray[opperationNodePixelIndex + 1].xyz =
        max(leftAABBMax, rightAABBMax);

    // Decrease stack id
    opperationStackIndex--;

    return opperationNodePixelIndex / 4;
}

void set(int setNodeIndex,
         inout vec4 scenePixelDataArray[PIXEL_DATA_ARRAY_SIZE]) {

    if (opperationStackIndex < 0)
        return;

    int nodeStartingPixelIndex =
        opperationStack[opperationStackIndex] * NODE_STRIDE;

    // Check the opperation's left node to see if it has been written yet
    if (scenePixelDataArray[nodeStartingPixelIndex].a ==
        -1.0) { // Set left node index
        scenePixelDataArray[nodeStartingPixelIndex].a = float(setNodeIndex);
    } else { // Set right node index
        scenePixelDataArray[nodeStartingPixelIndex + 1].a = float(setNodeIndex);
    }
}

int buildSphere(vec3 center, float radius, int materialID,
                inout vec4 scenePixelDataArray[PIXEL_DATA_ARRAY_SIZE]) {

    // Increase node id
    currentNodeIndex++;
    int nodeStartingPixelIndex = currentNodeIndex * NODE_STRIDE;

    // Calc and set the aabb
    scenePixelDataArray[nodeStartingPixelIndex] =
        vec4(center - vec3(radius), -1);
    scenePixelDataArray[nodeStartingPixelIndex + 1] =
        vec4(center + vec3(radius), -1);

    /*
      0 - vec4(aabbMin, empty)
      1 - vec4(aabbMax, empty)
      2 - vec4(center, radius)
      3 - vec4(empty, materialID)
    */

    int encodedID = materialID * 100 + SPHERE_ID;

    // Set parameters
    scenePixelDataArray[nodeStartingPixelIndex + 2] = vec4(center, radius);
    scenePixelDataArray[nodeStartingPixelIndex + 3] =
        vec4(vec3(0.0), encodedID);

    return currentNodeIndex;
}

int buildBox(vec3 center, vec3 bounds, int materialID,
             inout vec4 scenePixelDataArray[PIXEL_DATA_ARRAY_SIZE]) {

    // Increase node id
    currentNodeIndex++;
    int nodeStartingPixelIndex = currentNodeIndex * NODE_STRIDE;

    // Calc and set the aabb
    scenePixelDataArray[nodeStartingPixelIndex] = vec4(center - bounds, -1);
    scenePixelDataArray[nodeStartingPixelIndex + 1] = vec4(center + bounds, -1);

    /*
      0 - vec4(aabbMin, empty)
      1 - vec4(aabbMax, empty)
      2 - vec4(center, empty)
      3 - vec4(bounds, materialID)
    */

    int encodedID = materialID * 100 + BOX_ID;

    // Set parameters
    scenePixelDataArray[nodeStartingPixelIndex + 2] = vec4(center, 0.0);
    scenePixelDataArray[nodeStartingPixelIndex + 3] = vec4(bounds, encodedID);

    return currentNodeIndex;
}

int buildUnion(inout vec4 scenePixelDataArray[PIXEL_DATA_ARRAY_SIZE]) {

    // Increase node id
    currentNodeIndex++;
    int nodeStartingPixelIndex = currentNodeIndex * NODE_STRIDE;

    // Set parameters

    /*
      0 - vec4(aabbMin, leftNode)
      1 - vec4(aabbMax, rightNode)
      2 - vec4(params1)
      3 - vec4(params2)
    */

    scenePixelDataArray[nodeStartingPixelIndex] = vec4(vec3(0.0), -1);
    scenePixelDataArray[nodeStartingPixelIndex + 1] = vec4(vec3(0.0), -1);
    scenePixelDataArray[nodeStartingPixelIndex + 2] = vec4(0.0);
    scenePixelDataArray[nodeStartingPixelIndex + 3] = vec4(vec3(0.0), UNION_ID);

    return currentNodeIndex;
}

#define SCENE(tree)                                                            \
    void buildBVH(inout vec4 scenePixelDataArray[PIXEL_DATA_ARRAY_SIZE]) {     \
        tree                                                                   \
    }

#define SPHERE(center, radius, materialID)                                     \
    set(buildSphere(center, radius, materialID, scenePixelDataArray),          \
        scenePixelDataArray);
#define BOX(center, bounds, materialID)                                        \
    set(buildBox(center, bounds, materialID, scenePixelDataArray),             \
        scenePixelDataArray);

#define UNION(objectA, objectB)                                                \
    pushOpp(buildUnion(scenePixelDataArray), scenePixelDataArray);             \
    objectA objectB set(popOpp(scenePixelDataArray), scenePixelDataArray);

/*
SCENE(
    UNION(
        SPHERE(vec3(0.8, 0.3, 0.8), 0.4, 0),
        BOX(vec3(0.2, 0.6, 0.5), vec3(0.6, 0.1, 0.9), 0)
    )
)

SCENE(
    UNION(
        UNION(
            SPHERE(vec3(0.9, 0.5, -0.3), 0.8, 0),
            BOX(vec3(-1.0, -0.3, 0.2), vec3(0.4, 0.8, 0.3), 0)
        ),
        SPHERE(vec3(0.0, -0.3, -0.3), 0.7, 0)
    )
)

SCENE(
    UNION(
        SPHERE(vec3(-0.2, -1.2, 0.5), 0.4, 2),
        UNION(
            SPHERE(vec3(2.0, 1.5, -1.3), 0.2, 1),
            BOX(vec3(0.0), vec3(0.5, 0.3, 0.6), 3)
        )
    )
)

SCENE(
    UNION(
        UNION(
            BOX(vec3(2.0, 0.1, 0.4), vec3(0.4, 0.6, 0.1), 6),

            SPHERE(vec3(-0.2, -1.2, 0.5), 0.4, 3)
        ),
        UNION(
            SPHERE(vec3(2.0, 1.5, -1.3), 0.2, 2),
            BOX(vec3(0.0), vec3(0.5, 0.3, 0.6), 5)
        )
    )
)


SCENE(
    UNION(
        UNION(
            SPHERE(vec3(-1.5, 0.0, 4.0), 1.0, 4),
            UNION(
                BOX(vec3(0.0, 0.0, 5.0), vec3(1.0), 2),
                SPHERE(vec3(0.6, 0.6, 4.4), 1.0, 0)
            )
        ),
        SPHERE(vec3(1.4, 1.6, 3.5), 0.4, 1)
    )
)

*/

// #define UNION4(a, b, c, d) UNION(UNION(a, b), UNION(c, d))
// #define UNION8(a, b, c, d, e, f, g, h) UNION(UNION4(a, b, c, d), UNION4(e, f,
// g, h)) #define UNION16(a, b, c, d, e, f, g, h, i, j, k, l, m, n, o, p)
// UNION(UNION8(a, b, c, d, e, f, g, h), UNION8(i, j, k, l, m, n, o, p))

// #define SPHERELAYER(X, Y, Z, MATID) \
// UNION16( \
//         SPHERE(vec3(1.0 + X, 0.0 + Y, 1.0 + Z), 0.5, MATID), \
//         SPHERE(vec3(1.0 + X, 0.0 + Y, 2.0 + Z), 0.5, MATID), \
//         SPHERE(vec3(1.0 + X, 0.0 + Y, 3.0 + Z), 0.5, MATID), \
//         SPHERE(vec3(1.0 + X, 0.0 + Y, 4.0 + Z), 0.5, MATID), \
//         SPHERE(vec3(2.0 + X, 0.0 + Y, 1.0 + Z), 0.5, MATID), \
//         SPHERE(vec3(2.0 + X, 0.0 + Y, 2.0 + Z), 0.5, MATID), \
//         SPHERE(vec3(2.0 + X, 0.0 + Y, 3.0 + Z), 0.5, MATID), \
//         SPHERE(vec3(2.0 + X, 0.0 + Y, 4.0 + Z), 0.5, MATID), \
//         SPHERE(vec3(3.0 + X, 0.0 + Y, 1.0 + Z), 0.5, MATID), \
//         SPHERE(vec3(3.0 + X, 0.0 + Y, 2.0 + Z), 0.5, MATID), \
//         SPHERE(vec3(3.0 + X, 0.0 + Y, 3.0 + Z), 0.5, MATID), \
//         SPHERE(vec3(3.0 + X, 0.0 + Y, 4.0 + Z), 0.5, MATID), \
//         SPHERE(vec3(4.0 + X, 0.0 + Y, 1.0 + Z), 0.5, MATID), \
//         SPHERE(vec3(4.0 + X, 0.0 + Y, 2.0 + Z), 0.5, MATID), \
//         SPHERE(vec3(4.0 + X, 0.0 + Y, 3.0 + Z), 0.5, MATID), \
//         SPHERE(vec3(4.0 + X, 0.0 + Y, 4.0 + Z), 0.5, MATID) \
//         )

SCENE(UNION(UNION(SPHERE(vec3(-1.5, 0.0, 4.0), 1.0, 4),
                  UNION(SPHERE(vec3(0.0, 0.0, 5.0), (1.0), 2),
                        SPHERE(vec3(0.6, 0.6, 4.4), 1.0, 0))),
            SPHERE(vec3(1.4, 1.6, 3.5), 0.4, 1)))

// SCENE(
//     UNION(
//         SPHERE(vec3(0.0, 0.0, 5.0), 1.0, 0),
//         SPHERE(vec3(100.0, 100.0, 100.0), 5.0, 0)
//     )
// )

void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    if (iFrame == 0) {
        vec4 scenePixelDataArray[PIXEL_DATA_ARRAY_SIZE];
        buildBVH(scenePixelDataArray);
        fragColor = scenePixelDataArray[int(fragCoord.x)];
    } else {
        fragColor = texelFetch(iChannel0, ivec2(fragCoord), 0);
    }
}

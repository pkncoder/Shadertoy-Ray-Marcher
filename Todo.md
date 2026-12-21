---
tags:
  - programing
  - project
  - todo
---
# Todo.md

This file contains information to store for this project, including:
- Todos
- Development Phases & Status
- Checklists for use during development

## Table of Contents

<!--toc:start-->
- [[#Development Phases]]
- [[#Todos]]
  - [[#Todo - Code]]
  - [[#Todo - Not Code]]
  - [[#Todo - Future Todos]]
  - [[#Todo - Editor]]
  - [[#Finished Todos]]
- [[#Ideas]]
- [[#Checklists]]
  - [[#Refactor Checklist]]
<!--toc:end-->
## Todos

### Todo - Code

- [ ] Add back in initial yaw/pitch on camera default
- [ ] Add inverseDirection to ray mostly for Ray-AABB

### Todo - Not Code

- [ ] Figure out how to stop recreating HitInfos in sdfs

### Todo - Editor

- [ ] Get rid of marksman errors
	- [ ] error MD022/blanks-around-headings
	- [ ] error MD013/line-length
    - [ ] error MD007/ul-indent

### Todo - Future Todos

- [ ] Create a python program to convert my .glsl files into shadertoy compatible files
	- Get rid of \#includes
	- Add headers for file metadata and sources
	- Export into a folder & append the files
    - Use a project file for how many passes, channel definitions, and extra naming stuff
## Ideas

- Analytical Gradients for ray marching normals
- Adding fBM support for texturing materials
- Adding fBM support for bump mapping & normals
- Skip sampling the scene when multiple samples when there is a no-hit for the first hit
- Dither support
- Resolution tricks (adaptive resolution / upscaling)
- Cone trace secondary rays, and tighten cone when needed via roughness (ex. specular bulb)
- For post, maybe do a screen space path trace just for the fog
    - Not sure if that would work, I'll think on it later
    - I may have to add it to processBounce()
- See if I can pre-calculate the FOV + cameraDist during runtime
- Change all of the flags for sdfs and stuff into a boolean
- Neural SDFs [link](https://www.shadertoy.com/view/wtVyWK)
- Color modifier filter / Art style modifier / color palette modifier
	- Ex.
		- Base color modifier
		- Brightness
		- Darkness
		- Tint
		- Saturation
	- Add multiple color palette modifiers at the same time
	- See: [link](https://www.youtube.com/watch?v=wA1KVZ1eOuA)
- Ray tracer and a path tracer renderer
- Interference overlay (see the error videos on front-facing flat planes)
- Only pull the max number of items needed from the bvh texture based on object id
	- Ex. Union only does 2 calls (min,max)
	- Ex. SmoothUnion does 3 calls (min,max,params)
	- Under packing these could 2 fetches (min+max,l/r ids+params)
	- This could be taken further for primitives like spheres with 1 fetch (params - center+radius)
	- Again, could reduce fetches / increase space by getting rid of center for just translate
- Override the scene data array with new nodes once the unions are finished - if need to keep that array
- Use nested if-statements as the builder for build-bvh
- Use the pass that just passes on the bvh data after generation to grab root node or leaf node information
- Bring cone-tracing by advancing across a path in the cone-cast every frame - accumulated throughout
- Make a global and static debug counter so I can just stick with the one debug list
- Hold the frag position in global so I can test against it to turn on or off based on position

## Finished Todos

- [x] Figure out how materials will work to distinguish them
- [x] Figure out how computing the BDRF will work
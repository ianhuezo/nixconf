precision mediump float;
#ifdef VULKAN
layout(location = 0) in vec2 vUv;
layout(location = 0) out vec4 fragColor;
#else
in vec2 vUv;
uniform float uTime;
uniform vec3 uColor;
out vec4 fragColor;
#endif

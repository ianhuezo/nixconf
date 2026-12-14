#ifdef VULKAN
#define VERTEX_ID gl_VertexIndex
layout(location = 0) out vec2 vUv;
#else
#define VERTEX_ID gl_VertexID
uniform mat4 uViewProjection;
uniform vec3 uCenter;
uniform vec2 uSize;
out vec2 vUv;
#endif

void main()
{
    vec2 corner = vec2(VERTEX_ID & 1, VERTEX_ID >> 1);
    vUv = vec2(corner.x * 2.0 - 1.0, corner.y);
    vec3 position = uCenter + vec3(vUv.x * uSize.x, (corner.y - 0.25) * uSize.y, 0.0);
    gl_Position = uViewProjection * vec4(position, 1.0);
}

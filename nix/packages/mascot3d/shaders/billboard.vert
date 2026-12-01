uniform mat4 uViewProjection;
uniform vec3 uCenter;
uniform vec2 uSize;
out vec2 vUv;

void main()
{
    vec2 corner = vec2(gl_VertexID & 1, gl_VertexID >> 1);
    vUv = vec2(corner.x * 2.0 - 1.0, corner.y);
    vec3 position = uCenter + vec3(vUv.x * uSize.x, (corner.y - 0.25) * uSize.y, 0.0);
    gl_Position = uViewProjection * vec4(position, 1.0);
}

layout(location = 0) in vec3 aPosition;
layout(location = 1) in vec4 aNormal;
layout(location = 2) in vec2 aUv;
layout(location = 3) in uvec4 aJoints;
layout(location = 4) in vec4 aWeights;
uniform mat4 uViewProjection;
uniform mat4 uModel;
uniform bool uSkinned;
layout(std140) uniform Joints { mat4 uJoints[MAX_JOINTS]; };
out vec3 vNormal;
out vec2 vUv;
out vec3 vPosition;

void main()
{
    mat4 model = uModel;
    if (uSkinned)
        model *= aWeights.x * uJoints[aJoints.x] + aWeights.y * uJoints[aJoints.y]
               + aWeights.z * uJoints[aJoints.z] + aWeights.w * uJoints[aJoints.w];
    vec4 position = model * vec4(aPosition, 1.0);
    vNormal = mat3(model) * aNormal.xyz;
    vUv = aUv;
    vPosition = position.xyz;
    gl_Position = uViewProjection * position;
}

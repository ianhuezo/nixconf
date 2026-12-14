layout(std140, set = 0, binding = 0) uniform Frame
{
    mat4 uViewProjection;
    vec3 uLight;
    float uTime;
    vec3 uAmbient;
    int uLightCount;
    vec3 uLightColor;
    vec4 uLights[MAX_LIGHTS];
    vec3 uLightColors[MAX_LIGHTS];
};
#ifdef EFFECT
layout(push_constant) uniform Push
{
    vec3 uCenter;
    vec3 uColor;
    vec2 uSize;
};
#else
layout(push_constant) uniform Push
{
    mat4 uModel;
    vec4 uColor;
    vec3 uEmissive;
    float uCutoff;
    int uAlphaMode;
    bool uSkinned;
    bool uTextured;
    bool uEmissiveTextured;
    bool uUnlit;
};
#endif

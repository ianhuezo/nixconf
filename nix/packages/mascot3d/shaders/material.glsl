precision mediump float;
#ifdef VULKAN
layout(location = 0) in vec3 vNormal;
layout(location = 1) in vec2 vUv;
layout(location = 2) in vec3 vPosition;
layout(set = 2, binding = 0) uniform sampler2D uTexture;
layout(set = 2, binding = 1) uniform sampler2D uEmissiveTexture;
layout(location = 0) out vec4 fragColor;
#else
in vec3 vNormal;
in vec2 vUv;
in vec3 vPosition;
uniform sampler2D uTexture;
uniform sampler2D uEmissiveTexture;
uniform bool uTextured;
uniform bool uEmissiveTextured;
uniform vec4 uColor;
uniform vec3 uEmissive;
uniform int uAlphaMode;
uniform float uCutoff;
uniform bool uUnlit;
uniform vec3 uLight;
uniform vec3 uAmbient;
uniform vec3 uLightColor;
uniform int uLightCount;
uniform vec4 uLights[MAX_LIGHTS];
uniform vec3 uLightColors[MAX_LIGHTS];
uniform float uTime;
out vec4 fragColor;
#endif

vec4 baseColor()
{
    vec4 color = uColor;
    if (uTextured)
        color *= texture(uTexture, vUv);
    if (uAlphaMode == 1 && color.a < uCutoff)
        discard;
    if (uAlphaMode != 2)
        color.a = 1.0;
    return color;
}

vec3 emissive()
{
    vec3 color = uEmissive;
    if (uEmissiveTextured)
        color *= texture(uEmissiveTexture, vUv).rgb;
    return color;
}

vec3 pointLight(int i, vec3 n)
{
    vec3 toLight = uLights[i].xyz - vPosition;
    float dist = length(toLight);
    float falloff = clamp(1.0 - dist / uLights[i].w, 0.0, 1.0);
    return uLightColors[i] * falloff * falloff * (0.35 + 0.65 * max(dot(n, toLight / max(dist, 1e-4)), 0.0));
}

vec3 lighting(vec3 n)
{
    vec3 light = uAmbient + uLightColor * max(dot(n, uLight), 0.0);
    for (int i = 0; i < uLightCount; ++i)
        light += pointLight(i, n);
    return light;
}

vec4 finish(vec3 rgb, float alpha)
{
    float peak = max(max(rgb.r, rgb.g), rgb.b);
    rgb = mix(rgb, vec3(peak), clamp(peak - 1.0, 0.0, 1.0));
    return vec4(min(rgb, vec3(1.0)) * alpha, alpha);
}

#version 440

layout(location = 0) in vec2 texCoord;
layout(location = 1) in vec2 shadowTexCoord;
layout(location = 2) flat in vec3 colorAdjust;
layout(location = 3) flat in vec4 colorization;
layout(location = 4) flat in vec4 shadowWeights1;
layout(location = 5) flat in float shadowWeight2;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;

    float shadowScale;
    vec2 shadowOffset;
    vec2 centerOffset;

    float contrast;
    float brightness;
    float saturation;
    vec4 colorizationColor;
    vec4 blurWeight1;
    vec2 blurWeight2;
    vec4 mask;
    float maskInverted;
    vec4 shadowColor;
    vec4 shadowBlurWeight1;
    vec2 shadowBlurWeight2;
};

layout(binding = 1) uniform sampler2D src;
layout(binding = 2) uniform sampler2D blurSrc1;
layout(binding = 3) uniform sampler2D blurSrc2;
layout(binding = 4) uniform sampler2D blurSrc3;
layout(binding = 5) uniform sampler2D blurSrc4;

void main() {
    vec4 color = texture(src, texCoord);

    color.rgb = (color.rgb - 0.5 * color.a) * (1.0 + colorAdjust.x) + 0.5 * color.a;
    color.rgb += colorAdjust.y * color.a;
    float gray = dot(color.rgb, vec3(0.299, 0.587, 0.114));
    color.rgb = gray * colorization.rgb * colorization.a + color.rgb * (1.0 - colorization.a);
    color.rgb = mix(vec3(gray), color.rgb, 1.0 + colorAdjust.z);

    float shadow = texture(src, shadowTexCoord).a * shadowWeights1[0];
    shadow += texture(blurSrc1, shadowTexCoord).a * shadowWeights1[1];
    shadow += texture(blurSrc2, shadowTexCoord).a * shadowWeights1[2];
    shadow += texture(blurSrc3, shadowTexCoord).a * shadowWeights1[3];
    shadow += texture(blurSrc4, shadowTexCoord).a * shadowWeight2;
    float aa = color.a + (1.0 - color.a) * (1.0 - shadow);
    aa = min(1.0, aa);
    color = mix(shadowColor, color, aa);

    fragColor = color * qt_Opacity;
}

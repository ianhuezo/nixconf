#version 440

layout(location = 0) in vec2 texCoord;
layout(location = 1) flat in vec3 colorAdjust;
layout(location = 2) flat in vec4 colorization;
layout(location = 3) flat in vec4 maskRange;
layout(location = 4) flat in float maskInvert;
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
layout(binding = 2) uniform sampler2D maskSrc;

void main() {
    vec4 color = texture(src, texCoord);

    color.rgb = (color.rgb - 0.5 * color.a) * (1.0 + colorAdjust.x) + 0.5 * color.a;
    color.rgb += colorAdjust.y * color.a;
    float gray = dot(color.rgb, vec3(0.299, 0.587, 0.114));
    color.rgb = gray * colorization.rgb * colorization.a + color.rgb * (1.0 - colorization.a);
    color.rgb = mix(vec3(gray), color.rgb, 1.0 + colorAdjust.z);

    float alphaMask = texture(maskSrc, texCoord).a;
    float m1 = smoothstep(maskRange[0], maskRange[1], alphaMask);
    float m2 = smoothstep(maskRange[2], maskRange[3], (1.0 - alphaMask));
    float mm = m1 * m2;
    color *= (1.0 - maskInvert) * mm + maskInvert * (1.0 - mm);

    fragColor = color * qt_Opacity;
}

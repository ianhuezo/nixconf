#version 440

layout(location = 0) in vec4 qt_Vertex;
layout(location = 1) in vec2 qt_MultiTexCoord0;
layout(location = 0) out vec2 texCoord;
layout(location = 1) out vec2 shadowTexCoord;
layout(location = 2) flat out vec3 colorAdjust;
layout(location = 3) flat out vec4 colorization;
layout(location = 4) flat out vec4 shadowWeights1;
layout(location = 5) flat out float shadowWeight2;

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

void main() {
    texCoord = qt_MultiTexCoord0;
    shadowTexCoord = qt_MultiTexCoord0 - shadowOffset;
    shadowTexCoord = (shadowTexCoord * shadowScale) + centerOffset;
    colorAdjust = vec3(contrast, brightness, saturation);
    colorization = colorizationColor;
    shadowWeights1 = shadowBlurWeight1;
    shadowWeight2 = shadowBlurWeight2[0];
    gl_Position = qt_Matrix * qt_Vertex;
}

#version 440

layout(location = 0) in vec4 qt_Vertex;
layout(location = 1) in vec2 qt_MultiTexCoord0;
layout(location = 7) in float qt_Order;
layout(location = 0) out vec2 qt_TexCoord0;
layout(location = 1) flat out vec4 background;
layout(location = 2) flat out vec4 border;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 backgroundColor;
    vec4 borderColor;
};

void main() {
    qt_TexCoord0 = qt_MultiTexCoord0;
    background = backgroundColor;
    border = borderColor;
    gl_Position = qt_Matrix * qt_Vertex;
    gl_Position.z = qt_Order * gl_Position.w;
}

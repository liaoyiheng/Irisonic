#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 itemSize;
    float cornerRadius;
};

layout(binding = 1) uniform sampler2D source;

void main() {
    vec4 tex = texture(source, qt_TexCoord0);
    vec2 halfSize = max(itemSize * 0.5, vec2(1.0));
    float r = clamp(cornerRadius, 0.0, min(halfSize.x, halfSize.y));
    vec2 p = (qt_TexCoord0 - vec2(0.5)) * itemSize;
    vec2 q = abs(p) - (halfSize - vec2(r));
    float dist = length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - r;
    float aa = max(0.75, fwidth(dist));
    float mask = 1.0 - smoothstep(-aa * 0.5, aa * 0.5, dist);
    fragColor = tex * (mask * qt_Opacity);
}

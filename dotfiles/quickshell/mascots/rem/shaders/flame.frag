float hash(float n)
{
    return fract(sin(n) * 43758.5453);
}

float noise(float x)
{
    float i = floor(x);
    float f = fract(x);
    return mix(hash(i), hash(i + 1.0), f * f * (3.0 - 2.0 * f));
}

void main()
{
    vec3 core = mix(uColor, vec3(1.0), 0.55);
    vec3 edge = uColor * vec3(0.5, 0.1, 0.65);
    float y = vUv.y;
    float sway = (noise(uTime * 4.0 + y * 3.0) - 0.5) * 0.5 * y * y;
    vec2 p = vec2(vUv.x - sway, y - 0.28) / (0.88 + 0.12 * noise(uTime * 9.0));
    p.y /= p.y > 0.0 ? 2.4 + 0.5 * noise(uTime * 6.0) : 0.9;
    float d = length(p) / 0.3;
    float body = 1.0 - smoothstep(0.55, 1.0, d);
    float inner = 1.0 - smoothstep(0.0, 0.6, d);
    float glow = exp(-length(vec2(vUv.x, (y - 0.28) * 1.4)) * 3.5) * 0.45;
    vec3 color = mix(mix(edge, uColor, body), core, inner);
    float alpha = clamp(body + glow, 0.0, 1.0);
    fragColor = vec4(color * alpha, alpha * 0.8);
}

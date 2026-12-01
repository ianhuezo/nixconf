void main()
{
    vec4 color = baseColor();
    vec3 light = uUnlit ? vec3(1.0) : lighting(normalize(vNormal));
    fragColor = finish(color.rgb * light + emissive(), color.a);
}

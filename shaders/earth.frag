#include <flutter/runtime_effect.glsl>
precision highp float;
uniform vec2 resolution;
uniform float radius;
uniform float longitude;
uniform float latitude;
uniform sampler2D surface;
out vec4 fragColor;

void main() {
    // Invert the orthographic projection used for the great circle.
    vec2 p = (FlutterFragCoord().xy - resolution * 0.5) / radius;
    p.y = -p.y;
    float r = length(p);
    if (r > 1.0) {
        float halo = 0.6 * exp(-19.0 * (r - 1.0));
        fragColor = vec4(vec3(0.11, 0.73, 0.65) * halo, halo);
        return;
    }
    float z = sqrt(max(0.0,1.0-r*r));
    float y = p.y*cos(latitude) + z*sin(latitude);
    float depth = z*cos(latitude) - p.y*sin(latitude);
    vec2 uv = vec2(fract(0.5+(longitude+atan(p.x,depth))/6.2831853),
                   0.5-asin(clamp(y,-1.0,1.0))/3.14159265);
    vec3 tex = texture(surface,uv).rgb;
    float land = smoothstep(0.035,0.19,tex.r+tex.g-tex.b);
    vec3 ocean = vec3(0.014,0.068,0.135) + tex*0.32;
    vec3 mineral = vec3(0.026,0.23,0.21) + tex * vec3(0.93,0.78,0.52);
    vec3 n = vec3(p,z);
    float light = max(0.0,dot(n,normalize(vec3(-0.58,0.64,0.5))));
    vec3 color = mix(ocean,mineral,land)*(0.52+light*0.87);
    color += vec3(0.14,0.84,0.77)*pow(1.0-z,2.8);
    color += vec3(0.16,0.32,0.31)*pow(light,10.0)*(1.0-land);
    fragColor = vec4(color,1.0);
}

#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform vec4 uBaseColor;
uniform float uGrainStrength;
uniform float uShowLines;
uniform float uLineSpacing;
uniform float uScrollOffset;

out vec4 fragColor;

float hash21(vec2 p) {
  p = fract(p * vec2(123.34, 456.21));
  p += dot(p, p + 45.32);
  return fract(p.x * p.y);
}

float valueNoise(vec2 p) {
  vec2 i = floor(p);
  vec2 f = fract(p);
  f = f * f * (3.0 - 2.0 * f);
  float a = hash21(i);
  float b = hash21(i + vec2(1.0, 0.0));
  float c = hash21(i + vec2(0.0, 1.0));
  float d = hash21(i + vec2(1.0, 1.0));
  return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

void main() {
  vec2 frag = FlutterFragCoord().xy;
  vec2 uv = frag / max(uSize, vec2(1.0));

  vec2 paperCoord = vec2(frag.x, frag.y + uScrollOffset);
  float fine = hash21(floor(paperCoord * 1.15)) - 0.5;
  float fiberH = valueNoise(vec2(paperCoord.x * 0.06, paperCoord.y * 0.35)) - 0.5;
  float fiberV = valueNoise(vec2(paperCoord.x * 0.32, paperCoord.y * 0.07)) - 0.5;
  float grain = (fine * 0.45 + fiberH * 0.35 + fiberV * 0.20) * uGrainStrength;

  vec2 centered = uv - 0.5;
  float vignette = dot(centered, centered) * 0.045;

  vec3 col = uBaseColor.rgb + vec3(grain) - vec3(vignette * 0.5, vignette * 0.65, vignette * 0.85);

  if (uShowLines > 0.5 && uLineSpacing > 4.0) {
    float y = mod(paperCoord.y, uLineSpacing);
    float lineMask = 1.0 - smoothstep(0.0, 1.1, abs(y - (uLineSpacing - 1.0)));
    float isDark = step(dot(uBaseColor.rgb, vec3(0.299, 0.587, 0.114)), 0.35);
    vec3 lineCol = mix(vec3(0.42, 0.31, 0.22), vec3(0.55, 0.52, 0.50), isDark);
    col = mix(col, lineCol, lineMask * mix(0.075, 0.11, isDark));
  }

  fragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
}

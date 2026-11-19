#version 460 core
#include <flutter/runtime_effect.glsl>

// Colour adjustments. Drawn once into an offscreen canvas with identity transform and the same
// size as uImage, so FlutterFragCoord() is the pixel position (no device-pixel/transform mapping).
// All sliders are -1..1 (sharpen 0..1); 0 = unchanged.
uniform vec2 uSize;
uniform float uExposure;
uniform float uBrightness;
uniform float uContrast;
uniform float uHighlights;
uniform float uShadows;
uniform float uSaturation;
uniform float uTemperature;
uniform float uTint;
uniform float uSharpen;
uniform sampler2D uImage;

out vec4 fragColor;

const vec3 LUMA = vec3(0.2126, 0.7152, 0.0722);

vec4 straight(vec4 c) { return c.a > 0.0 ? vec4(c.rgb / c.a, c.a) : vec4(0.0); }

void main() {
  vec2 uv = FlutterFragCoord().xy / uSize;
  vec4 src = straight(texture(uImage, uv));
  vec3 c = src.rgb;

  if (uSharpen > 0.0) {
    vec2 t = 1.0 / uSize;
    vec3 blur = (straight(texture(uImage, uv + vec2(t.x, 0.0))).rgb + straight(texture(uImage, uv - vec2(t.x, 0.0))).rgb +
                 straight(texture(uImage, uv + vec2(0.0, t.y))).rgb + straight(texture(uImage, uv - vec2(0.0, t.y))).rgb) * 0.25;
    c += (c - blur) * uSharpen * 2.0;
  }

  c *= exp2(uExposure * 2.0);  // ±2 stops
  c += uBrightness * 0.25;
  c = (c - 0.5) * (1.0 + uContrast) + 0.5;

  float l = dot(clamp(c, 0.0, 1.0), LUMA);
  c += uShadows * 0.35 * (1.0 - smoothstep(0.0, 0.55, l));
  c += uHighlights * 0.35 * smoothstep(0.45, 1.0, l);

  float g = dot(c, LUMA);
  c = mix(vec3(g), c, 1.0 + uSaturation);

  c.r += uTemperature * 0.12;
  c.b -= uTemperature * 0.12;
  c.g -= uTint * 0.1;  // + = magenta, - = green

  c = clamp(c, 0.0, 1.0);
  fragColor = vec4(c * src.a, src.a);
}

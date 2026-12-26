#version 460 core

#include <flutter/runtime_effect.glsl>

// page_sharpen.dart sets the uniforms in this order

uniform vec2 uOrigin;    // top left of the picture on the canvas
uniform vec2 uSize;      // size of the picture on the canvas
uniform vec2 uTexel;     // one pixel in texture coordinates
uniform sampler2D uPage;

out vec4 fragColor;

const float STRENGTH = 1.2;

void main() {
  vec2 uv = (FlutterFragCoord().xy - uOrigin) / uSize;
  vec4 dot = texture(uPage, uv);
  vec3 left = texture(uPage, uv - vec2(uTexel.x, 0.0)).rgb;
  vec3 right = texture(uPage, uv + vec2(uTexel.x, 0.0)).rgb;
  vec3 above = texture(uPage, uv - vec2(0.0, uTexel.y)).rgb;
  vec3 below = texture(uPage, uv + vec2(0.0, uTexel.y)).rgb;
  vec3 least = min(dot.rgb, min(min(left, right), min(above, below)));
  vec3 most = max(dot.rgb, max(max(left, right), max(above, below)));
  vec3 mean = (left + right + above + below) * 0.25;
  fragColor =
      vec4(clamp(dot.rgb + STRENGTH * (dot.rgb - mean), least, most), dot.a);
}

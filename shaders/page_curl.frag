#version 460 core

#include <flutter/runtime_effect.glsl>

// book_curl.dart sets the uniforms in this order

uniform vec2 uSize;      // the page, in logical pixels
uniform vec2 uCorner;    // the point of the page being turned
uniform vec2 uFinger;    // where that point is pulled to
uniform float uRadius;   // the cylinder's radius
uniform vec4 uPaper;     // the page's colour, for its back
uniform sampler2D uPage;

out vec4 fragColor;

const float PI = 3.14159265;

const float BACK = 0.96;

bool onPage(vec2 q) {
  return q.x >= 0.0 && q.y >= 0.0 && q.x <= uSize.x && q.y <= uSize.y;
}

vec3 printed(vec2 q) {
  vec4 t = texture(uPage, q / uSize);
  return t.rgb + (1.0 - t.a) * uPaper.rgb;
}

vec3 reverse(vec2 q) {
  return mix(uPaper.rgb, printed(q), 0.14);
}

// GLSL pow is undefined for a negative base
float bell(float x) {
  return exp(-x * x);
}

// Early returns can break sampler compile on Windows: flutter/flutter#190809
void main() {
  vec2 p = FlutterFragCoord().xy;
  vec2 pull = uCorner - uFinger;
  float reach = length(pull);
  vec2 n = reach < 0.5 ? vec2(1.0, 0.0) : pull / reach;
  float r = uRadius;
  vec2 axis = uFinger + n * max((reach - PI * r) * 0.5, 0.0);
  float d = dot(p - axis, n);
  vec2 foot = p - d * n;
  float a = asin(clamp(d / r, 0.0, 1.0));
  vec2 top = foot + n * ((PI - a) * r);
  vec2 bottom = foot + n * (a * r);

  vec4 color;
  if (reach < 0.5) {
    color = vec4(printed(p), 1.0);
  } else if (d < 0.0) {
    float under = min(reach / r, 1.0) * exp(d / (0.7 * r));
    color = vec4(printed(p) * (1.0 - 0.22 * under), 1.0);
  } else if (d <= r && onPage(top)) {
    float lit = BACK * (0.55 + 0.45 * cos(a));
    color = vec4(reverse(top) * lit + 0.05 * bell((a - 0.5) / 0.25), 1.0);
  } else if (d <= r && onPage(bottom)) {
    float turned = sin(a);
    float lit = 1.0 - 0.32 * turned * turned;
    color = vec4(printed(bottom) * lit + 0.04 * bell((turned - 0.5) / 0.2), 1.0);
  } else {
    vec2 rim = foot + n * (0.5 * PI * r);
    float gone = length(max(max(-rim, rim - uSize), 0.0));
    float shadow = 0.42 * (1.0 - smoothstep(0.0, r, gone)) *
        exp(-max(d - r, 0.0) / (0.45 * r + 6.0));
    color = vec4(0.0, 0.0, 0.0, shadow);
  }
  fragColor = color;
}

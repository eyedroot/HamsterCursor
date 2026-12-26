#include <metal_stdlib>
using namespace metal;

struct Frame {
  float4 x, y, z;
  float4 image;
  float4 gait;
  float4 look;
  float4 flex;
  float4 seed;
  float4 steps;
};

struct Shape {
  float nap, blink, run, tuck, stretch, breath, jiggle, lag;
  float3 ear, eye, paw, foot;
  float eyeHeight, reach, running, headScale;
  float3 headShift;
  float3 tapPoint, elbow;
  float3 fingertip, across;
  float strikingSide;
};

float sq(float a) { return a * a; }
float ellipse(float3 p, float3 r) { return (length(p / r) - 1.0f) * min(r.x, min(r.y, r.z)); }
float soft(float a, float b, float radius) {
  float k = saturate(0.5f + 0.5f * (b - a) / radius);
  return mix(b, a, k) - radius * k * (1.0f - k);
}
float capsule(float3 p, float3 a, float3 b, float r) {
  float3 d = b - a;
  return length(p - a - saturate(dot(p - a, d) / dot(d, d)) * d) - r;
}
float2 nearer(float2 hit, float d, float id) { return d < hit.x ? float2(d, id) : hit; }
float hash3(float3 p) {
  p = fract(p * float3(.1031, .1030, .0973));
  p += dot(p, p.yxz + 33.33f);
  return fract((p.x + p.y) * p.z);
}
float noise3(float3 p) {
  float3 i = floor(p), a = fract(p);
  a = a * a * (3.0f - 2.0f * a);
  float4 v = float4(hash3(i), hash3(i + float3(1, 0, 0)), hash3(i + float3(0, 1, 0)),
                    hash3(i + float3(1, 1, 0)));
  i.z += 1;
  float4 v1 = float4(hash3(i), hash3(i + float3(1, 0, 0)), hash3(i + float3(0, 1, 0)),
                     hash3(i + float3(1, 1, 0)));
  v = mix(v, v1, a.z);
  return mix(mix(v.x, v.y, a.x), mix(v.z, v.w, a.x), a.y);
}

Shape geometry(constant Frame &f, float s) {
  Shape a;
  a.nap = f.image.z;
  a.blink = f.image.w;
  a.run = f.gait.x;
  a.tuck = f.gait.y;
  a.stretch = f.gait.z;
  a.breath = f.gait.w;
  a.jiggle = f.flex.y;
  a.lag = s * f.flex.z;
  a.reach = max(f.look.z, f.look.w);
  a.strikingSide = 0;
  a.ear = float3(30.0 + s * f.flex.x * 13.0 + 2.0 * a.nap, -34 + 4 * a.tuck + s * a.run * 1.0 + 2 * a.nap,
                 7 - a.tuck * 4);
  a.eye = float3(17.9 + s * f.look.x * .75, -8.45 + f.look.y * .9, 42.7 - s * f.look.x * .35);
  a.eyeHeight = max(0.65f, 7.2f * (1.0f - a.blink));
  a.paw = float3(9.25 + 1.5 * a.nap, 20 + 4 * a.run * s - 2 * a.tuck, 40.4 - a.run * s * 2);
  a.foot = float3(21 + 3 * a.run * s, 42 + 3 * a.run * s - 9 * a.tuck - 3 * a.nap, 9 + 9 * a.run * s);
  a.running = f.steps.x;
  float cycle = f.steps.y * s;
  float lift = f.steps.z * s;
  float strideLength = 6.5 + 3.5 * f.steps.w;
  float frontLift = pow(saturate(lift), 1.35);
  float backLift = pow(saturate(-lift), 1.35);
  a.paw =
      mix(a.paw, float3(16, 38.5 - 5.5 * frontLift - 2.3 * cycle, 20 + cycle * strideLength), a.running);
  a.foot =
      mix(a.foot, float3(18, 40 - 5.5 * backLift - 2.3 * cycle, -19 - cycle * strideLength), a.running);
  a.headScale = 1. - .08 * a.running;
  a.headShift = float3(0, 2.6 + 1.1 * f.steps.z, 6.2 + 0.85 * sq(f.steps.y)) * a.running;
  a.ear.z -= a.running * 3.;
  return a;
}

// The paw tip follows the seed in display space while the body keeps its travel orientation.
void aimPaw(thread Shape &a, constant Frame &f, float3x3 inv, float3 scale, float bob) {
  if (a.reach <= 0.)
    return;
  float3 camera = inv[2];
  float side = abs(camera.x) > .42 ? sign(camera.x) : (f.look.z >= f.look.w ? -1. : 1.);
  a.strikingSide = side;
  float2 dir = normalize(f.seed.xy);
  float2 normal = float2(-dir.y, dir.x);
  float2 target =
      dir * clamp(length(f.seed.xy) - 31.5, 45., 50.5) + normal * (f.look.z > f.look.w ? 3. : -3.);
  target.y -= bob;
  float3 endpoint = inv * float3(target, 28. - 36. * smoothstep(0.1, 0.9, -camera.z)) / scale;
  float3 start = float3(side * a.paw.x, a.paw.yz);
  float3 anchor = float3(side * 17, 23., 25. - 10. * a.running);
  float3 bend = inv * float3(normal * side * 7., 10.);
  a.tapPoint = mix(start, endpoint, a.reach) + bend * (a.reach * (1. - a.reach) * 4.);
  a.elbow = mix(anchor, inv * float3(target * .67, 16. - 35. * smoothstep(0.1, 0.9, -camera.z)) / scale,
                a.reach);
  a.fingertip = normalize(inv * float3(dir, 0.));
  a.across = normalize(inv * float3(normal, 0.));
}

float coatDistance(float3 p, float3 head, thread const Shape &a) {
  float d =
      ellipse(p - float3(0, 7, -6 - 3 * a.running), float3(46, 39, 39) - float3(3, 2, -3) * a.running);
  float skull = ellipse(head - float3(0, -8, 13), float3(41.5, 34, 34.2));
  skull = soft(skull, ellipse(head - float3(24 + a.lag * 6, 5, 23.6), float3(20.3, 17.4, 18)), 14.6);
  skull = soft(skull, ellipse(head - float3(6, 3, 42.7), float3(10.5, 8, 8.4)), 5.);
  float body = soft(d, skull * a.headScale, 11.);
  float belly = ellipse(p - float3(0, 9, 2), float3(41, 34, 42));
  return mix(body, soft(body, belly, 8.), a.running);
}

float2 scene(float3 point, thread const Shape &a) {
  float3 p = point;
  p.x = abs(p.x);
  float3 head = (p - a.headShift) / a.headScale;
  float2 h = float2(coatDistance(p, head, a), 1);
  if (head.y < -5) {
    float3 e = head - a.ear;
    e.z -= e.x * .16;
    float ear = ellipse(e, float3(13.1, 13.6, 7.2));
    float bowl = ellipse(e - float3(0, -.25, 7.9), float3(9, 10, 5.4));
    h = nearer(h, -soft(-ear, bowl, 1.4) * a.headScale, 2);
  }
  if (head.z > 12) {
    if (a.blink < .9) {
      float3 eye = head - a.eye;
      eye.z += eye.x * .40;
      h = nearer(h, ellipse(eye, float3(6.72, a.eyeHeight, 4.55)) * a.headScale, 3);
    }
    h = nearer(
        h,
        ellipse(head - float3(0, .6, 51), float3(3.9 - clamp(head.y, -1.7f, 2.8f) * .38, 2.4, 2.6)) *
            a.headScale,
        4);
  }
  if (a.reach > 0.) {
    float3 hand = point - a.tapPoint;
    float forearm = capsule(point, a.elbow, a.tapPoint - a.fingertip * (3.5 * a.reach), 5.55);
    h = nearer(h, forearm, 5);
    float fingers = length(hand) - (5.4 + 2. * a.reach);
    for (int j = -1; j <= 1; j++) {
      float3 toe = hand - (a.fingertip * (5.9 - .9 * abs(j)) + a.across * (3.55 * j)) * a.reach;
      fingers = soft(fingers, length(toe) - (1.7 + 1.1 * a.reach), 1.);
    }
    h = nearer(h, fingers, 9);
  }
  if (p.y > -16) {
    if (a.strikingSide * point.x <= 0.) {
      float3 paw = p - a.paw;
      float arm = capsule(p, a.paw + float3(2, 2 - 8 * a.running, -2),
                          float3(17, 23, 25 - 10 * a.running), 6.15 - 1.25 * a.running);
      h = nearer(h, arm, 5);
      float fingers = ellipse(paw, float3(5.5 + 1.5 * a.running, 5.2, 4.6 + 3.5 * a.running));
      for (int j = -1; j <= 1; j++) {
        float3 toe = paw - float3(2.55 * j, -3.6 + 0.6 * abs(j), 1.6);
        fingers = soft(fingers, ellipse(toe, float3(1.55, 2.6, 1.72)), .62);
      }
      h = nearer(h, fingers, 6);
    }
    float3 foot = p - a.foot;
    float thigh = capsule(p, a.foot + float3(0, -4 - 3 * a.running, -3),
                          float3(18, 22, -21 * a.running + 1), 7.4 - 1.5 * a.running);
    h = nearer(h, thigh, 5);
    float hind = ellipse(foot, float3(8.3, 5.55, 10));
    for (int j = -1; j <= 1; j++) {
      float3 toe = foot - float3(3.5 * j, 0, 7.7 - abs(j) * 0.7);
      hind = soft(hind, ellipse(toe, float3(2.1, 3.45, 4.8)), 1.3);
    }
    h = nearer(h, hind, 7);
    h = nearer(h, ellipse(p - float3(0, 13 - 10 * a.running, -39 - 11 * a.running), float3(7.5, 7.0, 7)),
               8);
  }
  return h;
}

float3 surfaceNormal(float3 p, thread const Shape &a) {
  float2 e = float2(.19, -.19);
  return normalize(e.xyy * scene(p + e.xyy, a).x + e.yyx * scene(p + e.yyx, a).x +
                   e.yxy * scene(p + e.yxy, a).x + e.xxx * scene(p + e.xxx, a).x);
}

float3 furColor(float3 p, float coat, float fibers) {
  float3 top = float3(.92, .624, .325);
  float3 shade = float3(.56, .282, .105);
  float3 cream = float3(1.0, .94, .827);
  if (coat == 1) {
    top = float3(.635, .48, .39);
    shade = float3(.326, .203, .162);
    cream = float3(.979, .912, .855);
  } else if (coat == 2) {
    top = float3(.92, .913, .89);
    shade = float3(.64, .619, .635);
    cream = float3(.998, .987, .96);
  }
  float3 q = float3(abs(p.x), p.y, p.z);
  float mottled = (noise3(p * .12) - .5) * 1.5 + fibers;
  float blaze = 10 * exp(-sq(q.x / 6.0));
  float edge = q.y + q.z * .29 - 12.4 + blaze + 4 * smoothstep(15., 26., q.x) - .11 * max(q.x - 31., 0.);
  float mask = smoothstep(-3.5, 3.5, edge + mottled * 2.5);
  float stripe = (1 - smoothstep(3., 11., q.x + mottled * 2)) * smoothstep(-11., 8., -q.z);
  float brown = 0.14 + 0.61 * stripe +
                .43 * exp(-sq((q.x - 28) / 9) - sq((q.y + 15) / 13)) * smoothstep(13., 25., q.z);
  float3 color = mix(top, shade, brown - .13 * mottled);
  color = mix(color, cream, mask);
  return color;
}

float3 shade(float3 p, float3 n, float3 camera, float3 light, float id, thread const Shape &a,
             float coat) {
  float3 q = float3(abs(p.x), p.y, p.z);
  float3 body = q;
  if (id <= 4)
    q = (q - a.headShift) / a.headScale;
  float ndl = dot(n, light);
  float facing = saturate(dot(camera, n));
  float rim = 1.0 - facing;
  float3 halfVec = normalize(camera + light);
  float spec = saturate(dot(n, halfVec));
  float3 ivory = float3(1, .94, .85);
  float3 pigment = ivory;
  float occlusion = 1.0;
  float velvet = 0.0;
  float gleam = 0;
  if (id == 1 || id == 5 || id == 8) {
    float3 flow = normalize(float3(p.x * .019, .75, -.78));
    float3 t = p;
    if (p.z > 12.0) {
      float r = length(float2(p.x, p.y * 1.15 - 1));
      float theta = atan2(p.y * 1.15 - 1, p.x);
      float2 fan = float2(cos(theta), sin(theta));
      float3 brushed = float3(fan * (22. + .24 * r), r * .3);
      t = mix(p, brushed, smoothstep(12., 32., p.z) * smoothstep(1., 16., r));
    } else {
      t = p - flow * dot(p, flow) * 0.44 * smoothstep(12., -10., p.z);
    }
    float fibers = noise3(t * 2.65) - .5;
    fibers += 0.5 * (noise3(t * 1.1) - .5);
    pigment = id == 1 ? furColor(p, coat, fibers) : ivory;
    velvet = 1;
    pigment *= 1. + fibers * .235;
    if (id == 1) {
      float3 eye = q - a.eye;
      float socket = length(eye.xy * float2(1, 1.0 + .52 * a.blink));
      if (q.z > 23) {
        float border = smoothstep(5., 11., socket);
        occlusion *= mix(.62, 1., border + .3 * a.blink);
        float blush = exp(-sq((q.x - 28) / 7.) - sq((q.y - 4) / 4.));
        pigment = mix(pigment, float3(1, .636, .546), blush * .48);
        if (q.z > 41.0) {
          float fleck = exp(-2. * dot(q.xy - float2(9.4, 3.8), q.xy - float2(9.4, 3.8))) +
                        exp(-2. * dot(q.xy - float2(11.2, 5.7), q.xy - float2(11.2, 5.7))) +
                        exp(-2. * dot(q.xy - float2(9.0, 7.2), q.xy - float2(9.0, 7.2)));
          pigment *= 1. - .33 * fleck;
        }
        float lip = abs(q.y - 4.5 - 1.7 * sin(q.x * .475));
        if (q.x < 6.65 && q.z > 45) {
          pigment = mix(pigment, float3(.315, .144, .127), 1. - smoothstep(.28, .93, lip));
        }
        if (a.blink > .86 && abs(eye.x) < 5.8) {
          float lid = abs(eye.y - 1.35 + sq(eye.x) * .075);
          pigment = mix(pigment, float3(.15, .07, .056), smoothstep(1.6, .72, lid));
        }
      }
      float pawDist = a.strikingSide * p.x > 0. ? length(p - a.tapPoint)
                                                : length((body - a.paw) * float3(1, .83, .7));
      occlusion *= .68 + .32 * smoothstep(3., 13., pawDist);
      occlusion *= .74 + .26 * smoothstep(2., 19., length(q - a.ear) - 8.);
    }
  } else if (id == 2) {
    float3 e = q - a.ear;
    float d = length(e.xy * float2(1, .935));
    float inner = (1. - smoothstep(8.4, 11.8, d)) * smoothstep(0., 3., e.z);
    pigment = mix(furColor(float3(q.x, -30, 12), coat, 0),
                  mix(float3(.81, .465, .423), float3(1, .768, .68), smoothstep(-5., 7., e.y)), inner);
    occlusion = .84 + .16 * smoothstep(0., 12., d);
    velvet = .65;
  } else if (id == 3) {
    float3 eyeColor = mix(float3(.052, .040, .048), float3(.266, .136, .076), smoothstep(.20, .91, n.y));
    float3 eyeN = normalize(float3(n.x - .3 * sign(p.x) * n.z, n.y, n.z));
    float3 view = normalize(float3(camera.x * .6, camera.y * .6, camera.z));
    float flash = saturate(dot(eyeN, normalize(view + light * .75)));
    float glint = pow(flash, 66.);
    float broad = pow(flash, 12.);
    float point = pow(saturate(dot(eyeN, normalize(view * 2.4 - light))), 126.);
    return eyeColor + float3(.17, .216, .277) * broad +
           float3(1., 1., .99) * (glint * 1.71 + point * .63) + 0.12 * rim * rim;
  } else if (id == 4) {
    pigment = float3(.94, .525, .49);
    pigment *= 1. - .59 * exp(-sq((q.x - 2.0) / .85) - sq((q.y - .74) / .52));
    gleam = .36 * pow(spec, 16.);
  } else {
    pigment = mix(float3(.969, .59, .471), float3(1., .802, .68), smoothstep(-.4, .85, ndl));
    if (id == 7)
      pigment *= .87 + .13 * smoothstep(-3., 3., p.z - a.foot.z);
    if (id == 9) {
      float3 local = p - a.tapPoint;
      float2 uv = float2(dot(local, a.across), dot(local, a.fingertip));
      float pad = 1. - smoothstep(2.7, 3.8, length(uv * float2(.92, 1.18)));
      pigment = mix(pigment, float3(.965, .39, .38), pad * a.reach);
    }
  }
  if (id == 1 || id == 2 || id == 5 || id == 6 || id == 7) {
    float localAO = saturate(0.9 - scene(p + n * 3.6, a).x / 3.6);
    float wideAO = saturate(0.85 - scene(p + n * 9.0, a).x / 9.0);
    occlusion *= 1. - .17 * localAO - .16 * wideAO;
  }
  float wrap = saturate((ndl + .63) / 1.63);
  float3 rgb = pigment * (float3(.612, .58, .572) + float3(.505, .509, .48) * wrap);
  rgb += float3(.078, .035, .008) * (1. - wrap);
  rgb += float3(.99, .86, .71) * velvet * (.19 * pow(rim, 2.4) + .069 * spec * spec);
  rgb *= .85 + .15 * smoothstep(.0, .37, facing);
  return rgb * occlusion + gleam;
}

// Depth-test each whisker against the face so the far whiskers disappear in profile.
float4 whiskers(float2 xy, float bodyZ, float3x3 rot, float3 scale, float nap, float tuck, float pixel) {
  float4 best = float4(0);
  for (int side = -1; side <= 1; side += 2) {
    for (int j = -1; j <= 1; j++) {
      float3 root = float3(side * (10.5 - abs(j)), 5.5 + 1.65 * j, 50.15);
      float3 end = float3(side * (40 - 3 * abs(j) - nap * 5 - tuck * 7), 8 + 9.5 * j + nap * 3,
                          46 - 2 * j - 5 * tuck);
      float3 ctrl = mix(root, end, .54) + float3(side * 1.6, -3.3 + 1.22 * j, 4.);
      float3 a = rot * (root * scale);
      float3 b = rot * (ctrl * scale);
      float3 d = rot * (end * scale);
      if (any(xy < min(min(a.xy, b.xy), d.xy) - 1.5) || any(xy > max(max(a.xy, b.xy), d.xy) + 1.5))
        continue;
      for (int k = 0; k < 4; k++) {
        float f = float(k) * .25;
        float g = f + .25;
        float3 start = mix(mix(a, b, f), mix(b, d, f), f);
        float3 delta = mix(mix(a, b, g), mix(b, d, g), g) - start;
        float along = saturate(dot(xy - start.xy, delta.xy) / max(.001, dot(delta.xy, delta.xy)));
        float3 center = start + along * delta;
        if (center.z < bodyZ - .1)
          continue;
        float u = f + along * .25;
        float dist = length(center.xy - xy);
        float width = .30 * (1. - u * .75);
        float alpha = (1. - smoothstep(max(0., width - pixel * .56), width + pixel * .56, dist));
        alpha *= .74 * (1. - smoothstep(.78, 1., u)) * min(1., .64 / pixel);
        if (alpha > best.a)
          best = float4(mix(float3(.37, .24, .16), float3(1., .96, .84), smoothstep(.1, .68, u)), alpha);
      }
    }
  }
  return best;
}

kernel void shadeHamster(constant Frame &f [[buffer(0)]], device half4 *colors [[buffer(1)]],
                         uint2 pos [[thread_position_in_grid]]) {
  const uint size = uint(f.image.x);
  uint idx = pos.y * size + pos.x;
  float2 xy = (float2(pos) + .5) * 128. / float(size) -
              float2(64., 66. + 12 * f.image.z - sq(f.steps.y) * 4.55 * f.steps.x);
  colors[idx] = half4(0);
  if (dot(xy, xy) > 66. * 66.)
    return;
  float3x3 inv = transpose(float3x3(f.x.xyz, f.y.xyz, f.z.xyz));
  float3 scale = float3(1. + f.image.z * .075 + f.flex.y * .045,
                        1. - f.image.z * .30 + f.gait.z * .05 + .014 * f.gait.w - f.flex.y * .067, 1.);
  float pulse = (2. * sq(f.steps.y) - 1.) * f.steps.x;
  scale *= float3(1. - pulse * .013, 1. + pulse * .024, 1. - pulse * .012);
  scale *= 1. - .072 * f.steps.x;
  float3 camera = inv * float3(0, 0, 1);
  float3 ray = -camera / scale;
  float3 org = (inv * float3(xy, 66.)) / scale;
  float3 light = inv * normalize(float3(-.47, -.69, .64));
  float t = max(1., 66. - sqrt(max(.1, 63. * 63. - dot(xy, xy))));
  float2 hit = float2(1000, 0);
  float bob = 2. + 12. * f.image.z - sq(f.steps.y) * 4.55 * f.steps.x;
  Shape left = geometry(f, -1.);
  Shape right = geometry(f, 1.);
  aimPaw(left, f, inv, scale, bob);
  aimPaw(right, f, inv, scale, bob);
  float3 p;
  float minimum = 1e3, closest = 0;
  for (int j = 0; j < 72; j++) {
    p = org + ray * t;
    Shape a = p.x < 0 ? left : right;
    hit = scene(p, a);
    if (hit.x < minimum) {
      minimum = hit.x;
      closest = t;
    }
    if (hit.x < .05)
      break;
    t += max(.054, hit.x * .82);
    if (t > 129.)
      break;
  }
  Shape face = geometry(f, 1.);
  float3 offset = transpose(inv) * (scale * face.headShift);
  float4 hair = whiskers(xy - offset.xy, minimum < .05 ? 66. - closest - offset.z : -100., transpose(inv),
                         scale * face.headScale, f.image.z, f.gait.y, 128. / size);
  if (minimum > 1.55) {
    colors[idx] = half4(half3(hair.rgb * hair.a), half(hair.a));
    return;
  }
  t = closest;
  p = org + ray * t;
  Shape a = p.x < 0 ? left : right;
  hit = scene(p, a);
  float3 normal = normalize(surfaceNormal(p, a) / scale);
  float coverage = 1.;
  if (minimum > .05) {
    if (hit.y == 1 || hit.y == 2 || hit.y == 5 || hit.y == 8) {
      float lengthScale = hit.y == 1 ? 1.25 : .8;
      float fluff = .4 + noise3(p * 2.1) * .75 + noise3(p * .76) * .2;
      coverage = 1. - smoothstep(.045, fluff * lengthScale, minimum);
    } else {
      coverage = 1. - smoothstep(.05, .24, minimum);
    }
  }
  float3 rgb = shade(p, normal, camera, light, hit.y, a, f.image.y);
  colors[idx] = half4(mix(float4(saturate(rgb) * coverage, coverage), float4(hair.rgb, 1), hair.a));
}

// Dilate the opaque part of the fur in screen space, then filter premultiplied edges.
kernel void outlineCoat(constant Frame &f [[buffer(0)]], device const half4 *colors [[buffer(1)]],
                        device half4 *outlined [[buffer(2)]], uint2 pos [[thread_position_in_grid]]) {
  const int dim = int(f.image.x);
  const int index = pos.y * dim + pos.x;
  float4 c = float4(colors[index]);
  if (c.a > .997) {
    outlined[index] = half4(c);
    return;
  }
  float stroke = 0;
  float radius = 3.9 * float(dim) / 128.;
  for (int i = 0; i < 24; i++) {
    float angle = float(i) * (2. * M_PI_F / 24.);
    float2 dir = float2(cos(angle), sin(angle));
    int2 q = clamp(int2(pos) + int2(round(dir * radius)), int2(0), int2(dim - 1));
    stroke = max(stroke, float(colors[q.y * dim + q.x].a));
  }
  stroke = smoothstep(.77, .99, stroke);
  outlined[index] = half4(c + float4(1., .999, .99, 1.) * (1. - c.a) * stroke);
}

kernel void finishCoat(constant Frame &f [[buffer(0)]], device const half4 *colors [[buffer(1)]],
                       device uchar4 *pixels [[buffer(2)]], uint2 pos [[thread_position_in_grid]]) {
  uint dim = uint(f.image.x), samples = uint(f.flex.w);
  float4 col = 0;
  uint2 base = pos * samples;
  float weights = 0;
  for (int y = -1; y <= int(samples); y++)
    for (int x = -1; x <= int(samples); x++) {
      int2 samplePos = clamp(int2(base) + int2(x, y), int2(0), int2(dim - 1));
      float2 d = (float2(x, y) + 0.5 - float(samples) * 0.5) / float(samples);
      float w = exp2(-4.10 * dot(d, d));
      col += float4(colors[samplePos.y * dim + samplePos.x]) * w;
      weights += w;
    }
  col /= weights;
  pixels[pos.y * (dim / samples) + pos.x] = uchar4(saturate(col) * 255. + .5);
}

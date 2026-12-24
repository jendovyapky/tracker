#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// Skleněná kapka s vodou. Předloha a ladění: navrhy-ios/kapka.html (WebGL). Souřadnice: střed koule 0,0, poloměr 1, y nahoru.

static float hash1(float n) { return fract(sin(n * 127.1) * 43758.5453); }

static float capsuleD(float2 p, float r1, float r2, float h) {
    p.x = abs(p.x);
    float b = (r1 - r2) / h, a = sqrt(1.0 - b * b), k = dot(p, float2(-b, a));
    if (k < 0.0) return length(p) - r1;
    if (k > a * h) return length(p - float2(0.0, h)) - r2;
    return dot(p, float2(a, b)) - r1;
}
static float dropD(float2 p) {
    float s = smoothstep(0.35, 1.05, p.y) * (1.0 - smoothstep(1.05, 1.6, p.y));
    return capsuleD(p, 1.0, 0.10, 1.52) + s * 0.022;
}
static float eyeD(float2 p, float2 c, float w, float h) {
    p -= c;
    float hh = max(h, w * 0.18), r = min(w, hh);
    float2 q = abs(p) - float2(w, hh) + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

[[ stitchable ]] half4 waterDrop(float2 pos, half4 color, float2 S, float T, float L, float K, float4 E, float SAD, device const float *H, int n) {
    float R = S.y * 0.315;
    float2 c = float2(S.x * 0.5, S.y * 0.375), px = float2(pos.x, S.y - pos.y), p = (px - c) / R;
    float aa = 0.6 / R;
    float d = dropD(p);
    float e = 0.004;
    float2 g = normalize(float2(dropD(p + float2(e, 0)) - dropD(p - float2(e, 0)), dropD(p + float2(0, e)) - dropD(p - float2(0, e))) + 1e-6);
    float inside = smoothstep(aa, -aa, d);

    // světlo z vody kolem a odlesk na zemi, u krajů plochy do ztracena
    float3 col = float3(0.10, 0.42, 0.95) * exp(-max(d, 0.0) * 3.2) * 0.20 * (0.25 + 0.75 * L);
    float2 fl = (p - float2(0.0, -1.10)) / float2(0.95, 0.06);
    col += float3(0.10, 0.45, 1.0) * exp(-dot(fl, fl) * 1.6) * 0.34 * (0.2 + 0.8 * L) * (1.0 - inside);
    float2 uv = pos / S;
    col *= smoothstep(0.0, 0.22, uv.x) * smoothstep(1.0, 0.78, uv.x) * smoothstep(0.0, 0.16, uv.y) * smoothstep(1.0, 0.975, uv.y);

    if (d < aa) {
        float t = clamp(-d / 0.55, 0.0, 1.0), nz = sqrt(1.0 - (1.0 - t) * (1.0 - t));
        float3 nn = normalize(float3(g * (1.0 - t), nz + 0.0001));
        float fres = pow(1.0 - nn.z, 2.6);
        float3 gl = float3(0.055, 0.075, 0.105) + float3(0.05, 0.08, 0.12) * (1.0 - t) + float3(0.02, 0.05, 0.10) * smoothstep(-1.0, 1.5, p.y);

        // hladina
        float base = mix(-0.98, 1.36, L);
        float amp = smoothstep(0.0, 0.06, L) * (1.0 - smoothstep(0.97, 1.03, L));
        float under = max(0.0, -base);
        float hw = 0.98 * sqrt(max(0.0, 1.0 - under * under)) * (1.0 - smoothstep(0.2, 1.5, base) * 0.86);
        float rx = p.x / max(hw, 0.05), ex = sqrt(max(0.0, 1.0 - rx * rx));
        float f = clamp((p.x * 0.5 + 0.5) * float(n - 1), 0.0, float(n) - 1.001);
        int i0 = int(f);
        float q0 = fract(f);
        q0 = q0 * q0 * (3.0 - 2.0 * q0);
        float wv = mix(H[i0], H[min(i0 + 1, n - 1)], q0);
        float ys = base + (wv + 0.012 * sin(p.x * 5.0 + T * 1.6) + 0.008 * sin(p.x * 9.0 - T * 2.1)) * amp + p.x * K;
        float th = 0.085 * hw * ex * amp, yb = ys + th, yf = ys - th;
        float inF = smoothstep(aa, -aa, p.y - yf), inB = smoothstep(aa, -aa, p.y - yb);
        float dep = clamp((yf - p.y) / 1.9, 0.0, 1.0);

        // voda: světlá u hladiny, tmavá v hloubce, světlo se láme u dna
        float3 w = mix(float3(0.22, 0.66, 1.0), float3(0.03, 0.30, 0.86), smoothstep(0.0, 0.55, dep));
        w = mix(w, float3(0.015, 0.13, 0.52), smoothstep(0.45, 1.0, dep));
        float2 q = (p - float2(0.16, -0.62)) / float2(0.62, 0.36);
        w += float3(0.10, 0.42, 0.62) * exp(-dot(q, q) * 1.5) * 0.75;
        float ca = sin(p.x * 7.0 + T * 0.9 + sin(p.y * 6.0 - T * 0.7) * 1.3) * sin(p.y * 8.0 - T * 0.6 + sin(p.x * 5.0 + T * 0.5) * 1.4);
        w += float3(0.12, 0.30, 0.36) * pow(max(ca, 0.0), 3.0) * 0.35 * smoothstep(0.0, 0.3, dep);
        w *= mix(1.0, 0.62, fres);
        w += float3(0.16, 0.50, 0.95) * pow(1.0 - t, 3.5) * 0.55;

        for (int i = 0; i < 9; i++) {
            float fi = float(i), sp = 0.10 + 0.11 * hash1(fi), ph = fract(T * sp + hash1(fi + 3.0)), r = 0.012 + 0.022 * hash1(fi + 7.0);
            float2 bc = float2((hash1(fi + 11.0) - 0.5) * 1.3 + 0.03 * sin(T * 2.0 + fi), mix(-0.95, ys - 0.03, ph));
            float2 o = (p - bc) / r;
            float a = smoothstep(aa, -aa, length(p - bc) - r) * smoothstep(0.0, 0.12, ph) * smoothstep(1.0, 0.93, ph) * step(0.05, L);
            w += a * (float3(0.35, 0.55, 0.7) * pow(clamp(length(o), 0.0, 1.0), 3.0) * 0.6 + float3(0.9) * smoothstep(0.45, 0.0, length(o - float2(-0.35, 0.4))) * 0.7);
        }

        float3 sur = mix(float3(0.30, 0.72, 1.0), float3(0.62, 0.88, 1.0), smoothstep(-1.0, 1.0, (p.y - ys) / max(th, 0.001)) * 0.6 + 0.2 * p.x);
        float3 b = mix(gl, sur, inB);
        b = mix(b, w, inF);
        b += float3(0.75, 0.92, 1.0) * smoothstep(aa * 2.6, 0.0, abs(p.y - yf)) * 0.55 * amp * step(abs(p.x), 0.98 * max(hw, 0.05));

        // sklo: lem, světlo zleva shora, protisvětlo zprava zdola, měkký odlesk
        b += float3(0.55, 0.75, 1.0) * fres * 0.30;
        float rim = smoothstep(0.0, 0.035, -d) * smoothstep(0.085, 0.035, -d);
        b += float3(0.85, 0.94, 1.0) * rim * (smoothstep(0.15, 0.95, dot(g, normalize(float2(-0.8, 0.6)))) * 0.75 + smoothstep(0.55, 1.0, dot(g, normalize(float2(0.7, -0.7)))) * 0.40);
        b += float3(1.0) * smoothstep(aa * 2.2, 0.0, abs(d + 0.004)) * 0.16;
        float2 hl = p - float2(-0.50, 0.38);
        float cs = cos(0.62), sn = sin(0.62);
        hl = float2(cs * hl.x - sn * hl.y, sn * hl.x + cs * hl.y) / float2(0.075, 0.24);
        b += float3(1.0) * exp(-dot(hl, hl) * 1.3) * 0.34;

        // oči: E = pohled x, y, víčka 0–1, radost 0–1
        float2 fp = p - float2(E.x * 0.10, -0.12 + E.y * 0.07);
        float eh = 0.150 * E.z;
        float ey = min(eyeD(fp, float2(-0.27, 0.0), 0.088, eh), eyeD(fp, float2(0.27, 0.0), 0.088, eh));
        if (SAD > 0.01) ey = max(ey, fp.y - (0.10 - 0.10 * SAD) + (abs(fp.x) - 0.27) * 0.55 * SAD);
        float2 fa = float2(abs(fp.x) - 0.27, fp.y + 0.05);
        float arc = max(abs(length(fa) - 0.125) - 0.042, -fa.y);
        arc = min(arc, length(float2(abs(fa.x) - 0.125, fa.y)) - 0.042);
        float ed = mix(ey, arc, E.w), em = smoothstep(aa, -aa, ed);
        b = mix(b, mix(b, float3(0.0, 0.05, 0.16), 0.35), smoothstep(0.09, -0.02, ed) * (1.0 - em) * 0.5);
        b = mix(b, float3(1.0), em);
        col = mix(col, b, inside);
    }
    float al = mix(max(col.x, max(col.y, col.z)), 1.0, inside);
    return half4(half3(clamp(col, 0.0, 1.0)), half(clamp(al, 0.0, 1.0)));
}

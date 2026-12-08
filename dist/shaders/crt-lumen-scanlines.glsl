/* Lumen scanlines (RetroArch GLSL, gl driver: GLSL ES 3.00 on GLES 3, 1.00 on GLES 2).
 * The lightest of Lumen's CRT looks (setting crt = scanlines), the same as the dashboard's
 * scanlines pass (src/crt.c, FS_LINE): each line of the game gets a bright middle and darker
 * edges, a parabola 1 - depth * (2f)^2 times a gain that wins back the light it takes. No
 * mask, no curvature, no halation, no vignette. Cores that render above 300 lines (480i,
 * enhanced resolutions) get one scanline per 2 (or 4...) of their lines.
 * Per pixel: one fract, one bilinear fetch, two multiply-adds and the colour's multiply.
 * With t the place in the line (0..1, f = t - 1/2) the parabola is rewritten as
 *    gain (1 - depth (2f)^2) = gain (1 - depth) + 4 depth gain (t - t^2)
 * (two constants from the vertex), and the line's centre, where native lines are sampled
 * so a line keeps one colour, is the pixel's own y moved by (1/2 - t) lines:
 *    y = (y_pixel + span / 2) - t span     (span = 0: the pixel's own y)
 * so the pixel needs no floor, no subtraction of 1/2 and no per-pixel products of
 * constants. Same output as the first version (commit 4a04769) to the rounding.
 * Preset: crt-lumen-scanlines.glslp. */
#version 130

#pragma parameter SCAN_DEPTH "Scanline depth" 0.40 0.0 1.0 0.05

#if __VERSION__ >= 300
#define COMPAT_FLAT flat
#else
#define COMPAT_FLAT
#endif

#if defined(VERTEX)

#if __VERSION__ >= 130
#define COMPAT_VARYING out
#define COMPAT_ATTRIBUTE in
#else
#define COMPAT_VARYING varying
#define COMPAT_ATTRIBUTE attribute
#endif

COMPAT_ATTRIBUTE vec4 VertexCoord;
COMPAT_ATTRIBUTE vec4 TexCoord;
COMPAT_VARYING vec2 vT;                 /* texture x; texture y + half a line (native lines) */
COMPAT_VARYING float vL;                /* line coordinate: its fraction is the place in the line */
COMPAT_FLAT COMPAT_VARYING vec4 vK;     /* a line in the texture (0: not native); gain (1 - depth); 4 depth gain */
uniform mat4 MVPMatrix;
uniform vec2 TextureSize;
uniform vec2 InputSize;

#ifdef PARAMETER_UNIFORM
uniform float SCAN_DEPTH;
#else
#define SCAN_DEPTH 0.40
#endif

void main()
{
   gl_Position = MVPMatrix * VertexCoord;
   float span = InputSize.y / TextureSize.y;     /* the image inside the (padded) texture */
   float lines = InputSize.y / exp2(max(ceil(log2(InputSize.y / 300.0)), 0.0));
   float nat = lines < InputSize.y - 0.5 ? 0.0 : 1.0;
   float ls = nat * span / lines;
   float gain = 1.0 / (1.0 - SCAN_DEPTH / 3.0);
   vT = vec2(TexCoord.x, TexCoord.y + 0.5 * ls);
   vL = TexCoord.y / span * lines;
   vK = vec4(ls, gain * (1.0 - SCAN_DEPTH), 4.0 * SCAN_DEPTH * gain, 0.0);
}

#elif defined(FRAGMENT)

#ifdef GL_ES
precision mediump float;
#if defined(GL_FRAGMENT_PRECISION_HIGH) || __VERSION__ >= 300
#define HP highp
#else
#define HP mediump
#endif
#else
#define HP
#endif

#if __VERSION__ >= 130
#define COMPAT_VARYING in
#define COMPAT_TEXTURE texture
out vec4 FragColor;
#else
#define COMPAT_VARYING varying
#define FragColor gl_FragColor
#define COMPAT_TEXTURE texture2D
#endif

uniform sampler2D Texture;
COMPAT_VARYING HP vec2 vT;
COMPAT_VARYING HP float vL;
COMPAT_FLAT COMPAT_VARYING HP vec4 vK;

void main()
{
   HP float t = fract(vL);
   vec3 c = COMPAT_TEXTURE(Texture, vec2(vT.x, vT.y - t * vK.x)).rgb;
   float u = t;                                 /* the parabola in mediump (FP16: twice the rate) */
   FragColor = vec4(c * (vK.y + vK.z * (u - u * u)), 1.0);
}
#endif

#include "GltfMascot.h"

#include <QCoreApplication>
#include <QOpenGLContext>
#include <QOpenGLExtraFunctions>
#include <QPointer>
#include <QQuickWindow>
#include <QSGSimpleTextureNode>
#include <QThreadPool>
#include <QtQuick/qsgtexture_platform.h>
#include <QtMath>

#include <cmath>

namespace {

const char *vertexSource = R"(
layout(location = 0) in vec3 aPosition;
layout(location = 1) in vec4 aNormal;
layout(location = 2) in vec2 aUv;
layout(location = 3) in uvec4 aJoints;
layout(location = 4) in vec4 aWeights;
uniform mat4 uViewProjection;
uniform mat4 uModel;
uniform bool uSkinned;
layout(std140) uniform Joints { mat4 uJoints[MAX_JOINTS]; };
out vec3 vNormal;
out vec2 vUv;
out vec3 vPosition;
void main()
{
    mat4 model = uModel;
    if (uSkinned)
        model *= aWeights.x * uJoints[aJoints.x] + aWeights.y * uJoints[aJoints.y]
               + aWeights.z * uJoints[aJoints.z] + aWeights.w * uJoints[aJoints.w];
    vec4 position = model * vec4(aPosition, 1.0);
    vNormal = mat3(model) * aNormal.xyz;
    vUv = aUv;
    vPosition = position.xyz;
    gl_Position = uViewProjection * position;
}
)";

const char *fragmentSource = R"(
precision mediump float;
in vec3 vNormal;
in vec2 vUv;
in vec3 vPosition;
uniform sampler2D uTexture;
uniform sampler2D uEmissiveTexture;
uniform bool uTextured;
uniform bool uEmissiveTextured;
uniform vec4 uColor;
uniform vec3 uEmissive;
uniform int uAlphaMode;
uniform float uCutoff;
uniform bool uUnlit;
uniform vec3 uLight;
uniform vec3 uAmbient;
uniform vec3 uLightColor;
uniform vec4 uFlame;
uniform vec3 uFlameColor;
out vec4 fragColor;
void main()
{
    vec4 color = uColor;
    if (uTextured)
        color *= texture(uTexture, vUv);
    if (uAlphaMode == 1 && color.a < uCutoff)
        discard;
    if (uAlphaMode != 2)
        color.a = 1.0;
    vec3 n = normalize(vNormal);
    vec3 light = uAmbient + uLightColor * max(dot(n, uLight), 0.0);
    if (uFlame.w > 0.0) {
        vec3 toFlame = uFlame.xyz - vPosition;
        float dist = length(toFlame);
        float falloff = clamp(1.0 - dist / uFlame.w, 0.0, 1.0);
        light += uFlameColor * falloff * falloff * (0.35 + 0.65 * max(dot(n, toFlame / max(dist, 1e-4)), 0.0));
    }
    if (uUnlit)
        light = vec3(1.0);
    vec3 emissive = uEmissive;
    if (uEmissiveTextured)
        emissive *= texture(uEmissiveTexture, vUv).rgb;
    vec3 rgb = color.rgb * light + emissive;
    float peak = max(max(rgb.r, rgb.g), rgb.b);
    rgb = mix(rgb, vec3(peak), clamp(peak - 1.0, 0.0, 1.0));
    fragColor = vec4(min(rgb, vec3(1.0)) * color.a, color.a);
}
)";

const char *flameVertexSource = R"(
uniform mat4 uViewProjection;
uniform vec3 uCenter;
uniform vec2 uSize;
out vec2 vUv;
void main()
{
    vec2 corner = vec2(gl_VertexID & 1, gl_VertexID >> 1);
    vUv = vec2(corner.x * 2.0 - 1.0, corner.y);
    vec3 position = uCenter + vec3(vUv.x * uSize.x, (corner.y - 0.25) * uSize.y, 0.0);
    gl_Position = uViewProjection * vec4(position, 1.0);
}
)";

const char *flameFragmentSource = R"(
precision mediump float;
in vec2 vUv;
uniform float uTime;
uniform vec3 uCore;
uniform vec3 uMid;
uniform vec3 uEdge;
out vec4 fragColor;
float hash(float n) { return fract(sin(n) * 43758.5453); }
float noise(float x) { float i = floor(x); float f = fract(x); return mix(hash(i), hash(i + 1.0), f * f * (3.0 - 2.0 * f)); }
void main()
{
    float y = vUv.y;
    float sway = (noise(uTime * 4.0 + y * 3.0) - 0.5) * 0.5 * y * y;
    vec2 p = vec2(vUv.x - sway, y - 0.28);
    p.y /= p.y > 0.0 ? 2.4 + 0.5 * noise(uTime * 6.0) : 0.9;
    float d = length(p) / 0.3;
    float body = 1.0 - smoothstep(0.55, 1.0, d);
    float core = 1.0 - smoothstep(0.0, 0.6, d);
    float glow = exp(-length(vec2(vUv.x, (y - 0.28) * 1.4)) * 3.5) * 0.45;
    vec3 color = mix(uEdge, uMid, body);
    color = mix(color, uCore, core);
    float alpha = clamp(body + glow, 0.0, 1.0);
    fragColor = vec4(color * alpha, alpha * 0.8);
}
)";

struct GpuPrimitive {
    GLuint vao = 0;
    GLuint vbo = 0;
    GLuint ibo = 0;
    GLsizei count = 0;
    GLenum indexType = GL_UNSIGNED_SHORT;
    bool skinned = false;
    int material = -1;
};

}

class GltfNode : public QSGSimpleTextureNode, protected QOpenGLExtraFunctions
{
public:
    explicit GltfNode(QQuickWindow *window)
        : m_window(window)
    {
        setFlag(UsePreprocess);
        setTextureCoordinatesTransform(MirrorVertically);
        QImage clear(1, 1, QImage::Format_RGBA8888_Premultiplied);
        clear.fill(Qt::transparent);
        m_texture.reset(window->createTextureFromImage(clear, QQuickWindow::TextureHasAlphaChannel));
        setTexture(m_texture.get());
    }

    ~GltfNode() override
    {
        if (!m_glReady || !QOpenGLContext::currentContext())
            return;
        release();
        releaseTargets();
    }

    void sync(GltfMascot *mascot)
    {
        if (mascot->m_model != m_model) {
            m_model = mascot->m_model;
            m_geometry = std::move(mascot->m_geometry);
            m_dirty = true;
            if (m_model && !m_geometry)
                QMetaObject::invokeMethod(mascot, "reload", Qt::QueuedConnection);
        }
        static const mascot::Rig noRig;
        const mascot::Rig &rig = mascot->m_rig ? *mascot->m_rig : noRig;
        const mascot::Settings &s = mascot->m_settings;
        m_animation = rig.clip;
        m_additive = rig.additive;
        m_blend = rig.blend;
        m_blendAdditive = rig.blendAdditive;
        m_blendScale = rig.blendScale;
        m_stabilize = rig.stabilize;
        m_attachments = rig.attachments;
        m_flameBone = rig.flameBone;
        m_additiveWeight = float(s.additiveWeight);
        m_additivePosition = s.additivePosition;
        m_blendWeight = float(s.blendWeight);
        m_blendSweep = s.blendRate;
        m_blendSweepRange = s.blendRange;
        m_time = mascot->m_time;
        m_yaw = float(s.yaw);
        m_fill = float(std::max(0.05, s.fill));
        m_unlit = s.unlit;
        const auto rgb = [](const QColor &c) { return QVector3D(c.redF(), c.greenF(), c.blueF()); };
        m_ambient = rgb(s.ambient);
        m_lightColor = rgb(s.key);
        m_flameColor = rgb(s.flameColor);
        m_flameOffset = s.flameOffset;
        m_flameSize = float(s.flameSize);
        m_flameRadius = float(s.flameRadius);
        m_flameIntensity = float(s.flameIntensity);
        const qreal dpr = m_window->effectiveDevicePixelRatio();
        m_size = QSize(std::max(1, qRound(mascot->width() * dpr)), std::max(1, qRound(mascot->height() * dpr)));
        setRect(mascot->boundingRect());
        m_pending = true;
    }

    void preprocess() override
    {
        if (!m_pending)
            return;
        m_pending = false;
        m_window->beginExternalCommands();
        if (!m_glReady) {
            initializeOpenGLFunctions();
            m_glReady = true;
        }
        if (m_dirty)
            upload();
        ensureTargets();
        glBindFramebuffer(GL_FRAMEBUFFER, m_msFbo);
        glViewport(0, 0, m_size.width(), m_size.height());
        glDisable(GL_SCISSOR_TEST);
        glDisable(GL_STENCIL_TEST);
        glColorMask(GL_TRUE, GL_TRUE, GL_TRUE, GL_TRUE);
        glDepthMask(GL_TRUE);
        glClearColor(0, 0, 0, 0);
        glClearDepthf(1);
        glClear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT);
        if (m_program && m_model)
            draw();
        glBindFramebuffer(GL_READ_FRAMEBUFFER, m_msFbo);
        glBindFramebuffer(GL_DRAW_FRAMEBUFFER, m_fbo);
        glBlitFramebuffer(0, 0, m_size.width(), m_size.height(), 0, 0, m_size.width(), m_size.height(),
                          GL_COLOR_BUFFER_BIT, GL_NEAREST);
        glBindFramebuffer(GL_FRAMEBUFFER, QOpenGLContext::currentContext()->defaultFramebufferObject());
        glBindVertexArray(0);
        glUseProgram(0);
        glBindBuffer(GL_UNIFORM_BUFFER, 0);
        glBindTexture(GL_TEXTURE_2D, 0);
        m_window->endExternalCommands();
    }

private:
    void ensureTargets()
    {
        if (m_fbo && m_targetSize == m_size)
            return;
        releaseTargets();
        m_targetSize = m_size;
        GLint maxSamples = 4;
        glGetIntegerv(GL_MAX_SAMPLES, &maxSamples);
        const GLsizei samples = std::min<GLint>(4, maxSamples);
        glGenRenderbuffers(1, &m_msColor);
        glBindRenderbuffer(GL_RENDERBUFFER, m_msColor);
        glRenderbufferStorageMultisample(GL_RENDERBUFFER, samples, GL_RGBA8, m_size.width(), m_size.height());
        glGenRenderbuffers(1, &m_msDepth);
        glBindRenderbuffer(GL_RENDERBUFFER, m_msDepth);
        glRenderbufferStorageMultisample(GL_RENDERBUFFER, samples, GL_DEPTH_COMPONENT24, m_size.width(), m_size.height());
        glBindRenderbuffer(GL_RENDERBUFFER, 0);
        glGenFramebuffers(1, &m_msFbo);
        glBindFramebuffer(GL_FRAMEBUFFER, m_msFbo);
        glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_RENDERBUFFER, m_msColor);
        glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_DEPTH_ATTACHMENT, GL_RENDERBUFFER, m_msDepth);
        glGenTextures(1, &m_colorTexture);
        glBindTexture(GL_TEXTURE_2D, m_colorTexture);
        glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, m_size.width(), m_size.height(), 0, GL_RGBA, GL_UNSIGNED_BYTE, nullptr);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
        glGenFramebuffers(1, &m_fbo);
        glBindFramebuffer(GL_FRAMEBUFFER, m_fbo);
        glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, m_colorTexture, 0);
        std::unique_ptr<QSGTexture> texture(QNativeInterface::QSGOpenGLTexture::fromNative(
            m_colorTexture, m_window, m_size, QQuickWindow::TextureHasAlphaChannel));
        setTexture(texture.get());
        m_texture = std::move(texture);
    }

    void releaseTargets()
    {
        if (m_fbo)
            glDeleteFramebuffers(1, &m_fbo);
        if (m_msFbo)
            glDeleteFramebuffers(1, &m_msFbo);
        if (m_colorTexture)
            glDeleteTextures(1, &m_colorTexture);
        if (m_msColor)
            glDeleteRenderbuffers(1, &m_msColor);
        if (m_msDepth)
            glDeleteRenderbuffers(1, &m_msDepth);
        m_fbo = m_msFbo = m_colorTexture = m_msColor = m_msDepth = 0;
    }

    void draw()
    {
        const mascot::Model &model = *m_model;
        const bool animated = m_animation >= 0 && size_t(m_animation) < model.animations.size();
        const mascot::Animation *animation = animated ? &model.animations[size_t(m_animation)] : nullptr;
        const mascot::Bounds &bounds = animation && animation->bounds.valid() ? animation->bounds : model.restBounds;
        if (!bounds.valid())
            return;

        const float duration = animation ? animation->duration : 0;
        const float time = duration > 0 ? float(std::fmod(m_time, double(duration))) : 0;
        const auto clipTime = [&](int index) {
            const double duration = index >= 0 ? double(model.animations[size_t(index)].duration) : 0;
            return duration > 0 ? float(std::fmod(m_time, duration)) : 0.0f;
        };
        const auto additiveTime = [&](int index) {
            const double duration = index >= 0 ? double(model.animations[size_t(index)].duration) : 0;
            if (duration <= 0)
                return 0.0f;
            if (m_additivePosition >= 0)
                return float(duration * std::clamp(m_additivePosition, 0.0, 1.0));
            return float(std::fmod(m_time, duration));
        };
        mascot::PoseLayer layer{m_animation, time, m_additive, additiveTime(m_additive), m_additiveWeight};
        mascot::PoseLayer blendLayer{m_blend, clipTime(m_blend), m_blendAdditive, additiveTime(m_blendAdditive), m_additiveWeight};
        const float blend = m_blend < 0 ? 0.0f
            : m_blendSweep > 0 ? float(m_blendSweepRange * (0.5 - 0.5 * std::cos(2 * M_PI * m_blendSweep * m_time))) : m_blendWeight;
        const std::vector<QMatrix4x4> world = model.pose(layer, &blendLayer, blend, m_attachments, m_blendScale, m_stabilize);

        QMatrix4x4 scene;
        scene.rotate(m_yaw, 0, 1, 0);
        scene.translate(-(bounds.min + bounds.max) / 2);
        float halfWidth = 0, halfHeight = 0, halfDepth = 0;
        for (int c = 0; c < 8; ++c) {
            const QVector3D corner(c & 1 ? bounds.max.x() : bounds.min.x(), c & 2 ? bounds.max.y() : bounds.min.y(),
                                   c & 4 ? bounds.max.z() : bounds.min.z());
            const QVector3D p = scene.map(corner);
            halfWidth = std::max(halfWidth, std::abs(p.x()));
            halfHeight = std::max(halfHeight, std::abs(p.y()));
            halfDepth = std::max(halfDepth, std::abs(p.z()));
        }
        const float aspect = float(m_size.width()) / float(std::max(1, m_size.height()));
        const float tanHalf = std::tan(qDegreesToRadians(15.0f));
        const float distance = std::max(halfHeight / tanHalf, halfWidth / (tanHalf * aspect)) / m_fill + halfDepth;
        QMatrix4x4 viewProjection;
        viewProjection.perspective(30, aspect, std::max(distance / 100, 1e-4f), distance * 4);
        viewProjection.translate(0, 0, -distance);

        for (size_t s = 0; s < model.skins.size() && s < m_skinBuffers.size(); ++s) {
            const mascot::Skin &skin = model.skins[s];
            m_palette.resize(std::min<size_t>(skin.joints.size(), size_t(m_maxJoints)) * 16);
            for (size_t j = 0; j * 16 < m_palette.size(); ++j) {
                const size_t joint = size_t(skin.joints[j]);
                const QMatrix4x4 m = joint < world.size() ? world[joint] * skin.inverseBinds[j] : QMatrix4x4();
                std::copy(m.constData(), m.constData() + 16, m_palette.begin() + ptrdiff_t(j * 16));
            }
            glBindBuffer(GL_UNIFORM_BUFFER, m_skinBuffers[s]);
            glBufferSubData(GL_UNIFORM_BUFFER, 0, GLsizeiptr(m_palette.size() * sizeof(float)), m_palette.data());
        }

        const bool flame = m_flameBone >= 0 && size_t(m_flameBone) < world.size();
        const QVector3D flamePosition = flame ? scene.map(world[size_t(m_flameBone)].map(m_flameOffset)) : QVector3D();
        const float flicker = 0.85f + 0.1f * std::sin(time * 13.1f) + 0.05f * std::sin(time * 29.7f + 1.3f);

        glUseProgram(m_program);
        glUniformMatrix4fv(m_uViewProjection, 1, GL_FALSE, viewProjection.constData());
        glUniform1i(m_uUnlit, m_unlit);
        glUniform3f(m_uLight, 0.36f, 0.8f, 0.48f);
        glUniform3f(m_uAmbient, m_ambient.x(), m_ambient.y(), m_ambient.z());
        glUniform3f(m_uLightColor, m_lightColor.x(), m_lightColor.y(), m_lightColor.z());
        glUniform4f(m_uFlame, flamePosition.x(), flamePosition.y(), flamePosition.z(), flame ? m_flameRadius : 0.0f);
        const QVector3D flameLight = m_flameColor * m_flameIntensity * flicker;
        glUniform3f(m_uFlameColor, flameLight.x(), flameLight.y(), flameLight.z());
        glUniform1i(m_uTexture, 0);
        glUniform1i(m_uEmissiveTexture, 1);
        glEnable(GL_DEPTH_TEST);
        glDepthFunc(GL_LEQUAL);
        glDisable(GL_BLEND);

        const mascot::Material fallback;
        for (int pass = 0; pass < 2; ++pass) {
            if (pass == 1) {
                glEnable(GL_BLEND);
                glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_ALPHA);
                glDepthMask(GL_FALSE);
            }
            for (size_t n = 0; n < model.nodes.size(); ++n) {
                const mascot::Node &node = model.nodes[n];
                if (node.mesh < 0 || size_t(node.mesh) >= m_meshes.size())
                    continue;
                for (const GpuPrimitive &prim : m_meshes[size_t(node.mesh)]) {
                    const mascot::Material &mat = prim.material >= 0 && size_t(prim.material) < model.materials.size()
                        ? model.materials[size_t(prim.material)] : fallback;
                    if (mat.blend != (pass == 1))
                        continue;
                    const bool skinned = prim.skinned && node.skin >= 0 && size_t(node.skin) < m_skinBuffers.size();
                    const QMatrix4x4 transform = skinned ? scene : scene * world[n];
                    if (mat.doubleSided) {
                        glDisable(GL_CULL_FACE);
                    } else {
                        glEnable(GL_CULL_FACE);
                        glCullFace(GL_BACK);
                        glFrontFace(!skinned && transform.determinant() < 0 ? GL_CW : GL_CCW);
                    }
                    glUniformMatrix4fv(m_uModel, 1, GL_FALSE, transform.constData());
                    glUniform1i(m_uSkinned, skinned);
                    glBindBufferBase(GL_UNIFORM_BUFFER, 0, skinned ? m_skinBuffers[size_t(node.skin)] : m_fallbackBuffer);
                    const bool textured = mat.texture >= 0 && size_t(mat.texture) < m_textures.size();
                    const bool emissiveTextured = mat.emissiveTexture >= 0 && size_t(mat.emissiveTexture) < m_textures.size();
                    glActiveTexture(GL_TEXTURE1);
                    glBindTexture(GL_TEXTURE_2D, emissiveTextured ? m_textures[size_t(mat.emissiveTexture)] : 0);
                    glActiveTexture(GL_TEXTURE0);
                    glBindTexture(GL_TEXTURE_2D, textured ? m_textures[size_t(mat.texture)] : 0);
                    glUniform1i(m_uTextured, textured);
                    glUniform1i(m_uEmissiveTextured, emissiveTextured);
                    glUniform3f(m_uEmissive, mat.emissive.x(), mat.emissive.y(), mat.emissive.z());
                    glUniform4f(m_uColor, mat.color.x(), mat.color.y(), mat.color.z(), mat.color.w());
                    glUniform1i(m_uAlphaMode, mat.blend ? 2 : (mat.cutoff >= 0 ? 1 : 0));
                    glUniform1f(m_uCutoff, mat.cutoff);
                    glUniform1i(m_uUnlit, m_unlit || mat.unlit);
                    glBindVertexArray(prim.vao);
                    glDrawElements(GL_TRIANGLES, prim.count, prim.indexType, nullptr);
                }
            }
        }
        if (flame && m_flameProgram) {
            const QVector3D core = m_flameColor + (QVector3D(1, 1, 1) - m_flameColor) * 0.55f;
            const QVector3D edge = m_flameColor * QVector3D(0.5f, 0.1f, 0.65f);
            glDisable(GL_CULL_FACE);
            glEnable(GL_BLEND);
            glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_ALPHA);
            glDepthMask(GL_FALSE);
            glUseProgram(m_flameProgram);
            glUniformMatrix4fv(m_uFlameViewProjection, 1, GL_FALSE, viewProjection.constData());
            glUniform3f(m_uFlameCenter, flamePosition.x(), flamePosition.y(), flamePosition.z());
            glUniform2f(m_uFlameSize, m_flameSize * 0.5f * flicker, m_flameSize * 1.6f * flicker);
            glUniform1f(m_uFlameTime, time);
            glUniform3f(m_uFlameCore, core.x(), core.y(), core.z());
            glUniform3f(m_uFlameMid, m_flameColor.x(), m_flameColor.y(), m_flameColor.z());
            glUniform3f(m_uFlameEdge, edge.x(), edge.y(), edge.z());
            glBindVertexArray(m_flameVao);
            glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
        }
        glDepthMask(GL_TRUE);
        glDisable(GL_BLEND);
        glDisable(GL_CULL_FACE);
        glDisable(GL_DEPTH_TEST);
        glFrontFace(GL_CCW);
    }

    GLuint compile(GLenum type, const QByteArray &source)
    {
        const GLuint shader = glCreateShader(type);
        const char *text = source.constData();
        glShaderSource(shader, 1, &text, nullptr);
        glCompileShader(shader);
        GLint ok = 0;
        glGetShaderiv(shader, GL_COMPILE_STATUS, &ok);
        if (!ok) {
            char log[1024];
            glGetShaderInfoLog(shader, sizeof(log), nullptr, log);
            qWarning("GltfMascot: shader compile failed: %s", log);
        }
        return shader;
    }

    void upload()
    {
        release();
        m_dirty = false;
        if (!m_model || !m_geometry)
            return;

        GLint maxBlock = 16384;
        glGetIntegerv(GL_MAX_UNIFORM_BLOCK_SIZE, &maxBlock);
        m_maxJoints = std::clamp(std::max(m_model->maxJoints, 256), 1, int(maxBlock / 64));
        const QByteArray vertex = "#version 300 es\n#define MAX_JOINTS " + QByteArray::number(m_maxJoints) + "\n" + vertexSource;
        const QByteArray fragment = "#version 300 es\n" + QByteArray(fragmentSource);
        const GLuint vs = compile(GL_VERTEX_SHADER, vertex);
        const GLuint fs = compile(GL_FRAGMENT_SHADER, fragment);
        m_program = glCreateProgram();
        glAttachShader(m_program, vs);
        glAttachShader(m_program, fs);
        glLinkProgram(m_program);
        glDeleteShader(vs);
        glDeleteShader(fs);
        GLint linked = 0;
        glGetProgramiv(m_program, GL_LINK_STATUS, &linked);
        if (!linked) {
            char log[1024];
            glGetProgramInfoLog(m_program, sizeof(log), nullptr, log);
            qWarning("GltfMascot: program link failed: %s", log);
            glDeleteProgram(m_program);
            m_program = 0;
            return;
        }
        glUniformBlockBinding(m_program, glGetUniformBlockIndex(m_program, "Joints"), 0);
        m_uViewProjection = glGetUniformLocation(m_program, "uViewProjection");
        m_uModel = glGetUniformLocation(m_program, "uModel");
        m_uSkinned = glGetUniformLocation(m_program, "uSkinned");
        m_uTexture = glGetUniformLocation(m_program, "uTexture");
        m_uTextured = glGetUniformLocation(m_program, "uTextured");
        m_uColor = glGetUniformLocation(m_program, "uColor");
        m_uAlphaMode = glGetUniformLocation(m_program, "uAlphaMode");
        m_uCutoff = glGetUniformLocation(m_program, "uCutoff");
        m_uUnlit = glGetUniformLocation(m_program, "uUnlit");
        m_uLight = glGetUniformLocation(m_program, "uLight");
        m_uEmissiveTexture = glGetUniformLocation(m_program, "uEmissiveTexture");
        m_uEmissiveTextured = glGetUniformLocation(m_program, "uEmissiveTextured");
        m_uEmissive = glGetUniformLocation(m_program, "uEmissive");
        m_uAmbient = glGetUniformLocation(m_program, "uAmbient");
        m_uLightColor = glGetUniformLocation(m_program, "uLightColor");
        m_uFlame = glGetUniformLocation(m_program, "uFlame");
        m_uFlameColor = glGetUniformLocation(m_program, "uFlameColor");

        const GLuint flameVs = compile(GL_VERTEX_SHADER, "#version 300 es\n" + QByteArray(flameVertexSource));
        const GLuint flameFs = compile(GL_FRAGMENT_SHADER, "#version 300 es\n" + QByteArray(flameFragmentSource));
        m_flameProgram = glCreateProgram();
        glAttachShader(m_flameProgram, flameVs);
        glAttachShader(m_flameProgram, flameFs);
        glLinkProgram(m_flameProgram);
        glDeleteShader(flameVs);
        glDeleteShader(flameFs);
        m_uFlameViewProjection = glGetUniformLocation(m_flameProgram, "uViewProjection");
        m_uFlameCenter = glGetUniformLocation(m_flameProgram, "uCenter");
        m_uFlameSize = glGetUniformLocation(m_flameProgram, "uSize");
        m_uFlameTime = glGetUniformLocation(m_flameProgram, "uTime");
        m_uFlameCore = glGetUniformLocation(m_flameProgram, "uCore");
        m_uFlameMid = glGetUniformLocation(m_flameProgram, "uMid");
        m_uFlameEdge = glGetUniformLocation(m_flameProgram, "uEdge");
        glGenVertexArrays(1, &m_flameVao);

        glPixelStorei(GL_UNPACK_ALIGNMENT, 4);
        glPixelStorei(GL_UNPACK_ROW_LENGTH, 0);
        for (const mascot::Texture &t : m_geometry->textures) {
            GLuint id = 0;
            glGenTextures(1, &id);
            glBindTexture(GL_TEXTURE_2D, id);
            glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, t.image.width(), t.image.height(), 0, GL_RGBA, GL_UNSIGNED_BYTE, t.image.constBits());
            glGenerateMipmap(GL_TEXTURE_2D);
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR_MIPMAP_LINEAR);
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, t.wrapS);
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, t.wrapT);
            m_textures.push_back(id);
        }
        glBindTexture(GL_TEXTURE_2D, 0);

        for (const auto &mesh : m_geometry->meshes) {
            auto &gpuMesh = m_meshes.emplace_back();
            for (const mascot::Primitive &prim : mesh) {
                GpuPrimitive gpu;
                gpu.count = prim.indexCount;
                gpu.indexType = prim.wideIndices ? GL_UNSIGNED_INT : GL_UNSIGNED_SHORT;
                gpu.skinned = prim.skinned;
                gpu.material = prim.material;
                glGenVertexArrays(1, &gpu.vao);
                glBindVertexArray(gpu.vao);
                glGenBuffers(1, &gpu.vbo);
                glBindBuffer(GL_ARRAY_BUFFER, gpu.vbo);
                glBufferData(GL_ARRAY_BUFFER, GLsizeiptr(prim.vertices.size()), prim.vertices.data(), GL_STATIC_DRAW);
                const auto offset = [](size_t bytes) { return reinterpret_cast<const void *>(bytes); };
                glEnableVertexAttribArray(0);
                glVertexAttribPointer(0, 3, GL_FLOAT, GL_FALSE, prim.stride, offset(0));
                glEnableVertexAttribArray(1);
                glVertexAttribPointer(1, 4, GL_INT_2_10_10_10_REV, GL_TRUE, prim.stride, offset(12));
                glEnableVertexAttribArray(2);
                glVertexAttribPointer(2, 2, GL_FLOAT, GL_FALSE, prim.stride, offset(16));
                if (prim.skinned) {
                    glEnableVertexAttribArray(3);
                    glVertexAttribIPointer(3, 4, prim.wideJoints ? GL_UNSIGNED_SHORT : GL_UNSIGNED_BYTE, prim.stride, offset(24));
                    glEnableVertexAttribArray(4);
                    glVertexAttribPointer(4, 4, GL_UNSIGNED_BYTE, GL_TRUE, prim.stride, offset(prim.wideJoints ? 32 : 28));
                } else {
                    glDisableVertexAttribArray(3);
                    glDisableVertexAttribArray(4);
                }
                glGenBuffers(1, &gpu.ibo);
                glBindBuffer(GL_ELEMENT_ARRAY_BUFFER, gpu.ibo);
                glBufferData(GL_ELEMENT_ARRAY_BUFFER, GLsizeiptr(prim.indices.size()), prim.indices.data(), GL_STATIC_DRAW);
                glBindVertexArray(0);
                gpuMesh.push_back(gpu);
            }
        }

        const GLsizeiptr blockSize = GLsizeiptr(m_maxJoints) * 64;
        for (size_t s = 0; s < m_model->skins.size(); ++s) {
            GLuint id = 0;
            glGenBuffers(1, &id);
            glBindBuffer(GL_UNIFORM_BUFFER, id);
            glBufferData(GL_UNIFORM_BUFFER, blockSize, nullptr, GL_DYNAMIC_DRAW);
            m_skinBuffers.push_back(id);
        }
        glGenBuffers(1, &m_fallbackBuffer);
        glBindBuffer(GL_UNIFORM_BUFFER, m_fallbackBuffer);
        glBufferData(GL_UNIFORM_BUFFER, blockSize, nullptr, GL_STATIC_DRAW);
        glBindBuffer(GL_UNIFORM_BUFFER, 0);

        m_geometry.reset();
    }

    void release()
    {
        for (auto &mesh : m_meshes) {
            for (GpuPrimitive &p : mesh) {
                glDeleteVertexArrays(1, &p.vao);
                glDeleteBuffers(1, &p.vbo);
                glDeleteBuffers(1, &p.ibo);
            }
        }
        m_meshes.clear();
        if (!m_textures.empty())
            glDeleteTextures(GLsizei(m_textures.size()), m_textures.data());
        m_textures.clear();
        if (!m_skinBuffers.empty())
            glDeleteBuffers(GLsizei(m_skinBuffers.size()), m_skinBuffers.data());
        m_skinBuffers.clear();
        if (m_fallbackBuffer)
            glDeleteBuffers(1, &m_fallbackBuffer);
        m_fallbackBuffer = 0;
        if (m_program)
            glDeleteProgram(m_program);
        m_program = 0;
        if (m_flameProgram)
            glDeleteProgram(m_flameProgram);
        m_flameProgram = 0;
        if (m_flameVao)
            glDeleteVertexArrays(1, &m_flameVao);
        m_flameVao = 0;
    }

    QQuickWindow *m_window;
    std::unique_ptr<QSGTexture> m_texture;
    QSize m_size{1, 1};
    QSize m_targetSize;
    GLuint m_msFbo = 0;
    GLuint m_msColor = 0;
    GLuint m_msDepth = 0;
    GLuint m_fbo = 0;
    GLuint m_colorTexture = 0;
    bool m_pending = false;
    bool m_glReady = false;

    std::shared_ptr<const mascot::Model> m_model;
    std::shared_ptr<mascot::Geometry> m_geometry;
    bool m_dirty = false;
    int m_animation = -1;
    int m_additive = -1;
    float m_additiveWeight = 1;
    double m_additivePosition = -1;
    int m_blend = -1;
    int m_blendAdditive = -1;
    float m_blendWeight = 0;
    double m_blendSweep = 0;
    double m_blendSweepRange = 1;
    std::vector<float> m_blendScale;
    std::vector<int> m_stabilize;
    std::vector<std::pair<int, int>> m_attachments;
    double m_time = 0;
    float m_yaw = 0;
    float m_fill = 0.9f;
    bool m_unlit = false;
    QVector3D m_ambient;
    QVector3D m_lightColor;
    QVector3D m_flameColor;
    int m_flameBone = -1;
    QVector3D m_flameOffset;
    float m_flameSize = 0.12f;
    float m_flameRadius = 2.5f;
    float m_flameIntensity = 1;
    int m_maxJoints = 1;

    std::vector<std::vector<GpuPrimitive>> m_meshes;
    std::vector<GLuint> m_textures;
    std::vector<GLuint> m_skinBuffers;
    std::vector<float> m_palette;
    GLuint m_fallbackBuffer = 0;
    GLuint m_program = 0;
    GLint m_uViewProjection = -1;
    GLint m_uModel = -1;
    GLint m_uSkinned = -1;
    GLint m_uTexture = -1;
    GLint m_uTextured = -1;
    GLint m_uColor = -1;
    GLint m_uAlphaMode = -1;
    GLint m_uCutoff = -1;
    GLint m_uUnlit = -1;
    GLint m_uLight = -1;
    GLint m_uEmissiveTexture = -1;
    GLint m_uEmissiveTextured = -1;
    GLint m_uEmissive = -1;
    GLint m_uAmbient = -1;
    GLint m_uLightColor = -1;
    GLint m_uFlame = -1;
    GLint m_uFlameColor = -1;
    GLuint m_flameProgram = 0;
    GLuint m_flameVao = 0;
    GLint m_uFlameViewProjection = -1;
    GLint m_uFlameCenter = -1;
    GLint m_uFlameSize = -1;
    GLint m_uFlameTime = -1;
    GLint m_uFlameCore = -1;
    GLint m_uFlameMid = -1;
    GLint m_uFlameEdge = -1;
};

GltfMascot::GltfMascot(QQuickItem *parent)
    : QQuickItem(parent)
{
    setFlag(ItemHasContents);
    m_timer.setTimerType(Qt::PreciseTimer);
    connect(&m_timer, &QTimer::timeout, this, &GltfMascot::tick);
    connect(this, &GltfMascot::sourceChanged, this, &GltfMascot::reload);
    connect(this, &GltfMascot::playingChanged, this, &GltfMascot::updateTimer);
    connect(this, &QQuickItem::visibleChanged, this, &GltfMascot::updateTimer);
}

void GltfMascot::setSettings(const QVariantMap &settings)
{
    if (settings == m_settingsMap)
        return;
    const int textureSize = m_settings.textureSize;
    m_settingsMap = settings;
    m_settings = mascot::Settings::fromMap(settings);
    emit settingsChanged();
    if (m_model && m_settings.textureSize != textureSize) {
        reload();
        return;
    }
    resolveRig();
    updateTimer();
    update();
}

QSGNode *GltfMascot::updatePaintNode(QSGNode *old, UpdatePaintNodeData *)
{
    if (width() <= 0 || height() <= 0
        || window()->rendererInterface()->graphicsApi() != QSGRendererInterface::OpenGL) {
        delete old;
        return nullptr;
    }
    auto *node = old ? static_cast<GltfNode *>(old) : new GltfNode(window());
    node->sync(this);
    return node;
}

void GltfMascot::geometryChange(const QRectF &newGeometry, const QRectF &oldGeometry)
{
    QQuickItem::geometryChange(newGeometry, oldGeometry);
    update();
}

QStringList GltfMascot::animations() const
{
    return m_model ? m_model->animationNames() : QStringList();
}

void GltfMascot::resolveRig()
{
    m_rig = m_model ? std::make_shared<const mascot::Rig>(mascot::Rig::resolve(m_settings, *m_model)) : nullptr;
}

void GltfMascot::reload()
{
    const quint64 generation = ++m_generation;
    m_model.reset();
    m_geometry.reset();
    m_rig.reset();
    m_error.clear();
    m_time = 0;
    emit modelChanged();
    updateTimer();
    update();
    const QString path = m_source.isLocalFile() ? m_source.toLocalFile() : m_source.toString();
    if (path.isEmpty())
        return;
    QPointer<GltfMascot> self(this);
    const int textureSize = m_settings.textureSize;
    QThreadPool::globalInstance()->start([self, path, textureSize, generation] {
        auto loaded = std::make_shared<mascot::Loaded>(mascot::loadModel(path, textureSize));
        QMetaObject::invokeMethod(QCoreApplication::instance(), [self, loaded, generation] {
            if (!self || self->m_generation != generation)
                return;
            self->m_model = loaded->model;
            self->m_geometry = loaded->geometry;
            self->m_error = loaded->error;
            if (!self->m_error.isEmpty())
                qWarning("GltfMascot: %s", qUtf8Printable(self->m_error));
            self->resolveRig();
            emit self->modelChanged();
            self->updateTimer();
            self->update();
        });
    });
}

void GltfMascot::updateTimer()
{
    const bool run = m_playing && isVisible() && m_settings.fps > 0 && m_model && !m_model->animations.empty();
    if (!run) {
        m_timer.stop();
        return;
    }
    m_timer.setInterval(std::max(1, 1000 / m_settings.fps));
    if (!m_timer.isActive()) {
        m_clock.start();
        m_timer.start();
    }
}

void GltfMascot::tick()
{
    m_time += double(m_clock.restart()) / 1000.0 * m_settings.speed;
    update();
}

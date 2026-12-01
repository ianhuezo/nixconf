#include "GltfMascot.h"

#include <QCoreApplication>
#include <QFile>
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

constexpr int maxLights = 4;

QByteArray builtinShader(const char *name)
{
    QFile file(QStringLiteral(":/mascot3d/shaders/") + QLatin1String(name));
    return file.open(QIODevice::ReadOnly) ? file.readAll() : QByteArray();
}

struct GpuPrimitive {
    GLuint vao = 0;
    GLuint vbo = 0;
    GLuint ibo = 0;
    GLsizei count = 0;
    GLenum indexType = GL_UNSIGNED_SHORT;
    bool skinned = false;
    int material = -1;
};

struct MaterialProgram {
    GLuint id = 0;
    GLint viewProjection = -1;
    GLint model = -1;
    GLint skinned = -1;
    GLint texture = -1;
    GLint textured = -1;
    GLint emissiveTexture = -1;
    GLint emissiveTextured = -1;
    GLint color = -1;
    GLint emissive = -1;
    GLint alphaMode = -1;
    GLint cutoff = -1;
    GLint unlit = -1;
    GLint light = -1;
    GLint ambient = -1;
    GLint lightColor = -1;
    GLint lightCount = -1;
    GLint lights = -1;
    GLint lightColors = -1;
    GLint time = -1;
};

struct EffectProgram {
    GLuint id = 0;
    GLint viewProjection = -1;
    GLint center = -1;
    GLint size = -1;
    GLint time = -1;
    GLint color = -1;
};

QVector3D rgb(const QColor &c)
{
    return QVector3D(c.redF(), c.greenF(), c.blueF());
}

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
        releaseGeometry();
        releasePrograms();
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
        if (mascot->m_shaders.revision != m_shaderRevision) {
            m_shaders = mascot->m_shaders;
            m_shaderRevision = m_shaders.revision;
            m_shadersDirty = true;
        }
        m_rig = mascot->m_rig;
        m_settings = mascot->m_settings;
        m_time = mascot->m_time;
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
        if (m_shadersDirty && m_model)
            compilePrograms();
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
        if (m_material.id && m_model)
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
        static const mascot::Rig noRig;
        const mascot::Rig &rig = m_rig ? *m_rig : noRig;
        const mascot::Settings &s = m_settings;
        const mascot::Model &model = *m_model;
        const bool animated = rig.clip >= 0 && size_t(rig.clip) < model.animations.size();
        const mascot::Animation *animation = animated ? &model.animations[size_t(rig.clip)] : nullptr;
        const mascot::Bounds &bounds = animation && animation->bounds.valid() ? animation->bounds : model.restBounds;
        if (!bounds.valid())
            return;

        const float duration = animation ? animation->duration : 0;
        const float time = duration > 0 ? float(std::fmod(m_time, double(duration))) : 0;
        const float seconds = float(std::fmod(m_time, 3600.0));
        const auto clipTime = [&](int index) {
            const double length = index >= 0 ? double(model.animations[size_t(index)].duration) : 0;
            return length > 0 ? float(std::fmod(m_time, length)) : 0.0f;
        };
        const auto additiveTime = [&](int index) {
            const double length = index >= 0 ? double(model.animations[size_t(index)].duration) : 0;
            if (length <= 0)
                return 0.0f;
            if (s.additivePosition >= 0)
                return float(length * std::clamp(s.additivePosition, 0.0, 1.0));
            return float(std::fmod(m_time, length));
        };
        const mascot::PoseLayer layer{rig.clip, time, rig.additive, additiveTime(rig.additive), float(s.additiveWeight)};
        const mascot::PoseLayer blendLayer{rig.blend, clipTime(rig.blend), rig.blendAdditive, additiveTime(rig.blendAdditive),
                                           float(s.additiveWeight)};
        const float blend = rig.blend < 0 ? 0.0f
            : s.blendRate > 0 ? float(s.blendRange * (0.5 - 0.5 * std::cos(2 * M_PI * s.blendRate * m_time)))
                              : float(s.blendWeight);
        const std::vector<QMatrix4x4> world = model.pose(layer, &blendLayer, blend, rig.attachments, rig.blendScale, rig.stabilize);

        QMatrix4x4 scene;
        scene.rotate(float(s.yaw), 0, 1, 0);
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
        const float fill = float(std::max(0.05, s.fill));
        const float distance = std::max(halfHeight / tanHalf, halfWidth / (tanHalf * aspect)) / fill + halfDepth;
        QMatrix4x4 viewProjection;
        viewProjection.perspective(30, aspect, std::max(distance / 100, 1e-4f), distance * 4);
        viewProjection.translate(0, 0, -distance);

        for (size_t i = 0; i < model.skins.size() && i < m_skinBuffers.size(); ++i) {
            const mascot::Skin &skin = model.skins[i];
            m_palette.resize(std::min<size_t>(skin.joints.size(), size_t(m_maxJoints)) * 16);
            for (size_t j = 0; j * 16 < m_palette.size(); ++j) {
                const size_t joint = size_t(skin.joints[j]);
                const QMatrix4x4 m = joint < world.size() ? world[joint] * skin.inverseBinds[j] : QMatrix4x4();
                std::copy(m.constData(), m.constData() + 16, m_palette.begin() + ptrdiff_t(j * 16));
            }
            glBindBuffer(GL_UNIFORM_BUFFER, m_skinBuffers[i]);
            glBufferSubData(GL_UNIFORM_BUFFER, 0, GLsizeiptr(m_palette.size() * sizeof(float)), m_palette.data());
        }

        const auto boneValid = [&](const std::vector<int> &bones, size_t i) {
            return i < bones.size() && bones[i] >= 0 && size_t(bones[i]) < world.size();
        };
        const auto anchor = [&](int bone, const QVector3D &offset) { return scene.map(world[size_t(bone)].map(offset)); };
        float lightData[maxLights * 4];
        float lightColorData[maxLights * 3];
        int lightCount = 0;
        for (size_t i = 0; i < s.lights.size() && lightCount < maxLights; ++i) {
            if (!boneValid(rig.lightBones, i))
                continue;
            const mascot::Light &light = s.lights[i];
            const QVector3D p = anchor(rig.lightBones[i], light.offset);
            const float flicker = 1.0f + float(light.flicker)
                * (0.667f * std::sin(seconds * 13.1f + float(i)) + 0.333f * std::sin(seconds * 29.7f + 1.3f + float(i)));
            const QVector3D c = rgb(light.color) * float(light.intensity) * flicker;
            const float position[4] = {p.x(), p.y(), p.z(), float(light.radius)};
            const float color[3] = {c.x(), c.y(), c.z()};
            std::copy(position, position + 4, lightData + lightCount * 4);
            std::copy(color, color + 3, lightColorData + lightCount * 3);
            ++lightCount;
        }

        const MaterialProgram &program = m_material;
        glUseProgram(program.id);
        glUniformMatrix4fv(program.viewProjection, 1, GL_FALSE, viewProjection.constData());
        glUniform3f(program.light, 0.36f, 0.8f, 0.48f);
        const QVector3D ambient = rgb(s.ambient);
        const QVector3D key = rgb(s.key);
        glUniform3f(program.ambient, ambient.x(), ambient.y(), ambient.z());
        glUniform3f(program.lightColor, key.x(), key.y(), key.z());
        glUniform1i(program.lightCount, lightCount);
        if (lightCount > 0) {
            glUniform4fv(program.lights, lightCount, lightData);
            glUniform3fv(program.lightColors, lightCount, lightColorData);
        }
        glUniform1f(program.time, seconds);
        glUniform1i(program.texture, 0);
        glUniform1i(program.emissiveTexture, 1);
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
                    glUniformMatrix4fv(program.model, 1, GL_FALSE, transform.constData());
                    glUniform1i(program.skinned, skinned);
                    glBindBufferBase(GL_UNIFORM_BUFFER, 0, skinned ? m_skinBuffers[size_t(node.skin)] : m_fallbackBuffer);
                    const bool textured = mat.texture >= 0 && size_t(mat.texture) < m_textures.size();
                    const bool emissiveTextured = mat.emissiveTexture >= 0 && size_t(mat.emissiveTexture) < m_textures.size();
                    glActiveTexture(GL_TEXTURE1);
                    glBindTexture(GL_TEXTURE_2D, emissiveTextured ? m_textures[size_t(mat.emissiveTexture)] : 0);
                    glActiveTexture(GL_TEXTURE0);
                    glBindTexture(GL_TEXTURE_2D, textured ? m_textures[size_t(mat.texture)] : 0);
                    glUniform1i(program.textured, textured);
                    glUniform1i(program.emissiveTextured, emissiveTextured);
                    glUniform3f(program.emissive, mat.emissive.x(), mat.emissive.y(), mat.emissive.z());
                    glUniform4f(program.color, mat.color.x(), mat.color.y(), mat.color.z(), mat.color.w());
                    glUniform1i(program.alphaMode, mat.blend ? 2 : (mat.cutoff >= 0 ? 1 : 0));
                    glUniform1f(program.cutoff, mat.cutoff);
                    glUniform1i(program.unlit, s.unlit || mat.unlit);
                    glBindVertexArray(prim.vao);
                    glDrawElements(GL_TRIANGLES, prim.count, prim.indexType, nullptr);
                }
            }
        }

        glDisable(GL_CULL_FACE);
        glEnable(GL_BLEND);
        glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_ALPHA);
        glDepthMask(GL_FALSE);
        glBindVertexArray(m_emptyVao);
        for (size_t i = 0; i < s.effects.size() && i < m_effects.size(); ++i) {
            const EffectProgram &effectProgram = m_effects[i];
            if (!effectProgram.id || !boneValid(rig.effectBones, i))
                continue;
            const mascot::Effect &effect = s.effects[i];
            const QVector3D center = anchor(rig.effectBones[i], effect.offset);
            const QVector3D color = rgb(effect.color);
            glUseProgram(effectProgram.id);
            glUniformMatrix4fv(effectProgram.viewProjection, 1, GL_FALSE, viewProjection.constData());
            glUniform3f(effectProgram.center, center.x(), center.y(), center.z());
            glUniform2f(effectProgram.size, float(effect.width) * 0.5f, float(effect.height));
            glUniform1f(effectProgram.time, seconds);
            glUniform3f(effectProgram.color, color.x(), color.y(), color.z());
            glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
        }
        glDepthMask(GL_TRUE);
        glDisable(GL_BLEND);
        glDisable(GL_DEPTH_TEST);
        glFrontFace(GL_CCW);
    }

    GLuint compile(GLenum type, const QByteArray &source, const char *label)
    {
        const GLuint shader = glCreateShader(type);
        const char *text = source.constData();
        glShaderSource(shader, 1, &text, nullptr);
        glCompileShader(shader);
        GLint ok = 0;
        glGetShaderiv(shader, GL_COMPILE_STATUS, &ok);
        if (!ok) {
            char log[2048];
            glGetShaderInfoLog(shader, sizeof(log), nullptr, log);
            qWarning("GltfMascot: %s shader failed to compile:\n%s", label, log);
        }
        return shader;
    }

    GLuint link(const QByteArray &vertex, const QByteArray &fragment, const char *label)
    {
        const GLuint vs = compile(GL_VERTEX_SHADER, vertex, label);
        const GLuint fs = compile(GL_FRAGMENT_SHADER, fragment, label);
        GLuint program = glCreateProgram();
        glAttachShader(program, vs);
        glAttachShader(program, fs);
        glLinkProgram(program);
        glDeleteShader(vs);
        glDeleteShader(fs);
        GLint linked = 0;
        glGetProgramiv(program, GL_LINK_STATUS, &linked);
        if (!linked) {
            char log[2048];
            glGetProgramInfoLog(program, sizeof(log), nullptr, log);
            qWarning("GltfMascot: %s program failed to link:\n%s", label, log);
            glDeleteProgram(program);
            program = 0;
        }
        return program;
    }

    void compilePrograms()
    {
        releasePrograms();
        m_shadersDirty = false;
        const QByteArray header = "#version 300 es\n#define MAX_JOINTS " + QByteArray::number(m_maxJoints)
            + "\n#define MAX_LIGHTS " + QByteArray::number(maxLights) + "\n";
        const QByteArray vertex = header + builtinShader("skin.vert");
        const QByteArray prelude = header + builtinShader("material.glsl");
        if (!m_shaders.material.isEmpty())
            m_material.id = link(vertex, prelude + "#line 1\n" + m_shaders.material, "custom material");
        if (!m_material.id)
            m_material.id = link(vertex, prelude + builtinShader("material.frag"), "built-in material");
        if (m_material.id) {
            const GLuint id = m_material.id;
            glUniformBlockBinding(id, glGetUniformBlockIndex(id, "Joints"), 0);
            m_material.viewProjection = glGetUniformLocation(id, "uViewProjection");
            m_material.model = glGetUniformLocation(id, "uModel");
            m_material.skinned = glGetUniformLocation(id, "uSkinned");
            m_material.texture = glGetUniformLocation(id, "uTexture");
            m_material.textured = glGetUniformLocation(id, "uTextured");
            m_material.emissiveTexture = glGetUniformLocation(id, "uEmissiveTexture");
            m_material.emissiveTextured = glGetUniformLocation(id, "uEmissiveTextured");
            m_material.color = glGetUniformLocation(id, "uColor");
            m_material.emissive = glGetUniformLocation(id, "uEmissive");
            m_material.alphaMode = glGetUniformLocation(id, "uAlphaMode");
            m_material.cutoff = glGetUniformLocation(id, "uCutoff");
            m_material.unlit = glGetUniformLocation(id, "uUnlit");
            m_material.light = glGetUniformLocation(id, "uLight");
            m_material.ambient = glGetUniformLocation(id, "uAmbient");
            m_material.lightColor = glGetUniformLocation(id, "uLightColor");
            m_material.lightCount = glGetUniformLocation(id, "uLightCount");
            m_material.lights = glGetUniformLocation(id, "uLights");
            m_material.lightColors = glGetUniformLocation(id, "uLightColors");
            m_material.time = glGetUniformLocation(id, "uTime");
        }

        const QByteArray billboard = header + builtinShader("billboard.vert");
        const QByteArray effectPrelude = header + builtinShader("effect.glsl");
        for (const QByteArray &source : m_shaders.effects) {
            EffectProgram effect;
            if (!source.isEmpty())
                effect.id = link(billboard, effectPrelude + "#line 1\n" + source, "effect");
            if (effect.id) {
                effect.viewProjection = glGetUniformLocation(effect.id, "uViewProjection");
                effect.center = glGetUniformLocation(effect.id, "uCenter");
                effect.size = glGetUniformLocation(effect.id, "uSize");
                effect.time = glGetUniformLocation(effect.id, "uTime");
                effect.color = glGetUniformLocation(effect.id, "uColor");
            }
            m_effects.push_back(effect);
        }
        glGenVertexArrays(1, &m_emptyVao);
    }

    void upload()
    {
        releaseGeometry();
        m_dirty = false;
        if (!m_model || !m_geometry)
            return;

        GLint maxBlock = 16384;
        glGetIntegerv(GL_MAX_UNIFORM_BLOCK_SIZE, &maxBlock);
        m_maxJoints = std::clamp(std::max(m_model->maxJoints, 256), 1, int(maxBlock / 64));
        m_shadersDirty = true;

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
        for (size_t i = 0; i < m_model->skins.size(); ++i) {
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

    void releaseGeometry()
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
    }

    void releasePrograms()
    {
        if (m_material.id)
            glDeleteProgram(m_material.id);
        m_material = {};
        for (const EffectProgram &effect : m_effects) {
            if (effect.id)
                glDeleteProgram(effect.id);
        }
        m_effects.clear();
        if (m_emptyVao)
            glDeleteVertexArrays(1, &m_emptyVao);
        m_emptyVao = 0;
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
    std::shared_ptr<const mascot::Rig> m_rig;
    mascot::Settings m_settings;
    mascot::ShaderSources m_shaders;
    quint64 m_shaderRevision = 0;
    bool m_shadersDirty = false;
    bool m_dirty = false;
    double m_time = 0;
    int m_maxJoints = 256;

    std::vector<std::vector<GpuPrimitive>> m_meshes;
    std::vector<GLuint> m_textures;
    std::vector<GLuint> m_skinBuffers;
    std::vector<float> m_palette;
    GLuint m_fallbackBuffer = 0;
    MaterialProgram m_material;
    std::vector<EffectProgram> m_effects;
    GLuint m_emptyVao = 0;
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
    connect(&m_watcher, &QFileSystemWatcher::fileChanged, this, [this] {
        refreshShaders();
        update();
    });
}

void GltfMascot::setSettings(const QVariantMap &settings)
{
    if (settings == m_settingsMap)
        return;
    const int textureSize = m_settings.textureSize;
    m_settingsMap = settings;
    m_settings = mascot::Settings::fromMap(settings);
    refreshShaders();
    emit settingsChanged();
    if (m_model && m_settings.textureSize != textureSize) {
        reload();
        return;
    }
    resolveRig();
    updateTimer();
    update();
}

void GltfMascot::refreshShaders()
{
    QStringList paths;
    const auto read = [&paths](const QString &path) {
        if (path.isEmpty())
            return QByteArray();
        paths << path;
        QFile file(path);
        if (!file.open(QIODevice::ReadOnly)) {
            qWarning("GltfMascot: cannot read shader %s", qUtf8Printable(path));
            return QByteArray();
        }
        return file.readAll();
    };
    m_shaders.material = read(m_settings.shader);
    m_shaders.effects.clear();
    for (const mascot::Effect &effect : m_settings.effects)
        m_shaders.effects.push_back(read(effect.shader));
    ++m_shaders.revision;
    if (!m_watcher.files().isEmpty())
        m_watcher.removePaths(m_watcher.files());
    for (const QString &path : paths) {
        if (QFile::exists(path))
            m_watcher.addPath(path);
    }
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

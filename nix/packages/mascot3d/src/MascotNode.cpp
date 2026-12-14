#include "MascotNode.h"
#include "GltfMascot.h"

#include <QFile>
#include <QQuickWindow>
#include <QtMath>

#include <cmath>

QByteArray mascot::builtinShader(const char *name)
{
    QFile file(QStringLiteral(":/mascot3d/shaders/") + QLatin1String(name));
    return file.open(QIODevice::ReadOnly) ? file.readAll() : QByteArray();
}

QVector3D mascot::rgb(const QColor &c)
{
    return QVector3D(c.redF(), c.greenF(), c.blueF());
}

size_t mascot::Frame::palette(const Skin &skin, size_t maxJoints, float *out) const
{
    const size_t count = std::min(skin.joints.size(), maxJoints);
    for (size_t j = 0; j < count; ++j) {
        const size_t joint = size_t(skin.joints[j]);
        const QMatrix4x4 m = joint < world.size() ? world[joint] * skin.inverseBinds[j] : QMatrix4x4();
        std::copy(m.constData(), m.constData() + 16, out + j * 16);
    }
    return count;
}

std::optional<mascot::Frame> mascot::frame(const Model &model, const Rig &rig, const Settings &s, double clock, const QSize &size)
{
    const bool animated = rig.clip >= 0 && size_t(rig.clip) < model.animations.size();
    const Animation *animation = animated ? &model.animations[size_t(rig.clip)] : nullptr;
    const Bounds &bounds = animation && animation->bounds.valid() ? animation->bounds : model.restBounds;
    if (!bounds.valid())
        return std::nullopt;

    Frame f;
    const float duration = animation ? animation->duration : 0;
    const float time = duration > 0 ? float(std::fmod(clock, double(duration))) : 0;
    f.seconds = float(std::fmod(clock, 3600.0));
    const auto clipTime = [&](int index) {
        const double length = index >= 0 ? double(model.animations[size_t(index)].duration) : 0;
        return length > 0 ? float(std::fmod(clock, length)) : 0.0f;
    };
    const auto additiveTime = [&](int index) {
        const double length = index >= 0 ? double(model.animations[size_t(index)].duration) : 0;
        if (length <= 0)
            return 0.0f;
        if (s.additivePosition >= 0)
            return float(length * std::clamp(s.additivePosition, 0.0, 1.0));
        return float(std::fmod(clock, length));
    };
    const PoseLayer layer{rig.clip, time, rig.additive, additiveTime(rig.additive), float(s.additiveWeight)};
    const PoseLayer blendLayer{rig.blend, clipTime(rig.blend), rig.blendAdditive, additiveTime(rig.blendAdditive),
                               float(s.additiveWeight)};
    const float blend = rig.blend < 0 ? 0.0f
        : s.blendRate > 0 ? float(s.blendRange * (0.5 - 0.5 * std::cos(2 * M_PI * s.blendRate * clock)))
                          : float(s.blendWeight);
    f.world = model.pose(layer, &blendLayer, blend, rig.attachments, rig.blendScale, rig.stabilize);

    f.scene.rotate(float(s.yaw), 0, 1, 0);
    f.scene.translate(-(bounds.min + bounds.max) / 2);
    float halfWidth = 0, halfHeight = 0, halfDepth = 0;
    for (int c = 0; c < 8; ++c) {
        const QVector3D corner(c & 1 ? bounds.max.x() : bounds.min.x(), c & 2 ? bounds.max.y() : bounds.min.y(),
                               c & 4 ? bounds.max.z() : bounds.min.z());
        const QVector3D p = f.scene.map(corner);
        halfWidth = std::max(halfWidth, std::abs(p.x()));
        halfHeight = std::max(halfHeight, std::abs(p.y()));
        halfDepth = std::max(halfDepth, std::abs(p.z()));
    }
    const float aspect = float(size.width()) / float(std::max(1, size.height()));
    const float tanHalf = std::tan(qDegreesToRadians(15.0f));
    const float fill = float(std::max(0.05, s.fill));
    const float distance = std::max(halfHeight / tanHalf, halfWidth / (tanHalf * aspect)) / fill + halfDepth;
    f.viewProjection.perspective(30, aspect, std::max(distance / 100, 1e-4f), distance * 4);
    f.viewProjection.translate(0, 0, -distance);

    const auto boneValid = [&](const std::vector<int> &bones, size_t i) {
        return i < bones.size() && bones[i] >= 0 && size_t(bones[i]) < f.world.size();
    };
    const auto anchor = [&](int bone, const QVector3D &offset) { return f.scene.map(f.world[size_t(bone)].map(offset)); };
    for (size_t i = 0; i < s.lights.size() && f.lightCount < maxLights; ++i) {
        if (!boneValid(rig.lightBones, i))
            continue;
        const Light &light = s.lights[i];
        const QVector3D p = anchor(rig.lightBones[i], light.offset);
        const float flicker = 1.0f + float(light.flicker)
            * (0.667f * std::sin(f.seconds * 13.1f + float(i)) + 0.333f * std::sin(f.seconds * 29.7f + 1.3f + float(i)));
        const QVector3D c = rgb(light.color) * float(light.intensity) * flicker;
        const float position[4] = {p.x(), p.y(), p.z(), float(light.radius)};
        const float color[3] = {c.x(), c.y(), c.z()};
        std::copy(position, position + 4, f.lights[f.lightCount]);
        std::copy(color, color + 3, f.lightColors[f.lightCount]);
        ++f.lightCount;
    }
    for (size_t i = 0; i < s.effects.size(); ++i) {
        if (boneValid(rig.effectBones, i))
            f.effects.emplace_back(i, anchor(rig.effectBones[i], s.effects[i].offset));
    }
    return f;
}

MascotNode::MascotNode(QQuickWindow *window)
    : m_window(window)
{
    setFlag(UsePreprocess);
    QImage clear(1, 1, QImage::Format_RGBA8888_Premultiplied);
    clear.fill(Qt::transparent);
    m_texture.reset(window->createTextureFromImage(clear, QQuickWindow::TextureHasAlphaChannel));
    setTexture(m_texture.get());
}

void MascotNode::sync(GltfMascot *mascot)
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

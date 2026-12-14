#pragma once

#include "GltfModel.h"
#include "Settings.h"

#include <QSGSimpleTextureNode>

#include <memory>
#include <optional>

class GltfMascot;
class QQuickWindow;

namespace mascot {

constexpr int maxLights = 4;

struct Frame {
    QMatrix4x4 scene;
    QMatrix4x4 viewProjection;
    std::vector<QMatrix4x4> world;
    float seconds = 0;
    int lightCount = 0;
    float lights[maxLights][4] = {};
    float lightColors[maxLights][3] = {};
    std::vector<std::pair<size_t, QVector3D>> effects;

    size_t palette(const Skin &skin, size_t maxJoints, float *out) const;
};

std::optional<Frame> frame(const Model &model, const Rig &rig, const Settings &settings, double clock, const QSize &size);
QVector3D rgb(const QColor &c);
QByteArray builtinShader(const char *name);

}

class MascotNode : public QSGSimpleTextureNode
{
public:
    explicit MascotNode(QQuickWindow *window);
    void sync(GltfMascot *mascot);

protected:
    QQuickWindow *m_window;
    std::unique_ptr<QSGTexture> m_texture;
    QSize m_size{1, 1};
    bool m_pending = false;

    std::shared_ptr<const mascot::Model> m_model;
    std::shared_ptr<mascot::Geometry> m_geometry;
    std::shared_ptr<const mascot::Rig> m_rig;
    mascot::Settings m_settings;
    mascot::ShaderSources m_shaders;
    quint64 m_shaderRevision = 0;
    bool m_shadersDirty = false;
    bool m_dirty = false;
    double m_time = 0;
};

MascotNode *createVulkanNode(QQuickWindow *window);

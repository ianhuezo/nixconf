#pragma once

#include <QByteArray>
#include <QColor>
#include <QStringList>
#include <QVariantMap>
#include <QVector3D>

#include <utility>
#include <vector>

namespace mascot {

struct Model;

struct Light {
    QString bone;
    QVector3D offset;
    QColor color = QColor(255, 176, 90);
    double radius = 2.5;
    double intensity = 1;
    double flicker = 0;
};

struct Effect {
    QString bone;
    QVector3D offset;
    double width = 0.1;
    double height = 0.16;
    QColor color = QColor(255, 176, 90);
    QString shader;
};

struct Settings {
    int fps = 30;
    double speed = 1;
    int textureSize = 512;
    double yaw = 0;
    double fill = 0.9;
    bool unlit = false;
    QColor ambient = QColor::fromRgbF(0.45f, 0.45f, 0.45f);
    QColor key = QColor::fromRgbF(0.6f, 0.6f, 0.6f);
    QString shader;
    std::vector<Light> lights;
    std::vector<Effect> effects;
    QString clip;
    QString additiveClip;
    double additiveWeight = 1;
    double additivePosition = -1;
    QString blendClip;
    QString blendAdditiveClip;
    double blendWeight = 0;
    double blendRate = 0;
    double blendRange = 1;
    QVariantMap blendBones;
    QStringList stabilize;
    QVariantMap attachments;

    static Settings fromMap(const QVariantMap &map);
};

struct ShaderSources {
    QByteArray material;
    std::vector<QByteArray> effects;
    quint64 revision = 0;
};

struct Rig {
    int clip = -1;
    int additive = -1;
    int blend = -1;
    int blendAdditive = -1;
    std::vector<int> lightBones;
    std::vector<int> effectBones;
    std::vector<float> blendScale;
    std::vector<int> stabilize;
    std::vector<std::pair<int, int>> attachments;

    static Rig resolve(const Settings &settings, const Model &model);
};

}

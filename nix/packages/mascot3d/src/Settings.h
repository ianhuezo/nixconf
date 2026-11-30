#pragma once

#include <QColor>
#include <QStringList>
#include <QVariantMap>
#include <QVector3D>

#include <utility>
#include <vector>

namespace mascot {

struct Model;

struct Settings {
    int fps = 30;
    double speed = 1;
    int textureSize = 512;
    double yaw = 0;
    double fill = 0.9;
    bool unlit = false;
    QColor ambient = QColor::fromRgbF(0.45f, 0.45f, 0.45f);
    QColor key = QColor::fromRgbF(0.6f, 0.6f, 0.6f);
    QString flameBone;
    QVector3D flameOffset;
    QColor flameColor = QColor(84, 199, 228);
    double flameSize = 0.12;
    double flameRadius = 2.5;
    double flameIntensity = 1;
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

struct Rig {
    int clip = -1;
    int additive = -1;
    int blend = -1;
    int blendAdditive = -1;
    int flameBone = -1;
    std::vector<float> blendScale;
    std::vector<int> stabilize;
    std::vector<std::pair<int, int>> attachments;

    static Rig resolve(const Settings &settings, const Model &model);
};

}

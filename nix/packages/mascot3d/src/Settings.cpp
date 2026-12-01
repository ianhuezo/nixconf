#include "Settings.h"

#include "GltfModel.h"

#include <QDir>

namespace mascot {

namespace {

double number(const QVariantMap &map, const char *key, double fallback)
{
    const QVariant value = map.value(QLatin1String(key));
    return value.isValid() ? value.toDouble() : fallback;
}

QColor color(const QVariantMap &map, const char *key, const QColor &fallback)
{
    const QColor value(map.value(QLatin1String(key)).toString());
    return value.isValid() ? value : fallback;
}

QVariantMap section(const QVariantMap &map, const char *key)
{
    return map.value(QLatin1String(key)).toMap();
}

QVector3D vector(const QVariant &value)
{
    const QVariantList list = value.toList();
    return list.size() == 3 ? QVector3D(list[0].toFloat(), list[1].toFloat(), list[2].toFloat()) : QVector3D();
}

QString resolvePath(const QString &directory, const QString &path)
{
    if (path.isEmpty() || QDir::isAbsolutePath(path))
        return path;
    if (path.startsWith(u"~/"))
        return QDir::homePath() + path.mid(1);
    return QDir(directory).filePath(path);
}

int clipIndex(const Model &model, const QString &name)
{
    if (name.isEmpty())
        return -1;
    for (size_t i = 0; i < model.animations.size(); ++i) {
        const QString &candidate = model.animations[i].name;
        if (candidate == name || candidate.endsWith(u'/' + name))
            return int(i);
    }
    return -1;
}

}

Settings Settings::fromMap(const QVariantMap &map)
{
    Settings s;
    s.fps = int(number(map, "fps", s.fps));
    s.speed = number(map, "speed", s.speed);
    s.textureSize = int(number(map, "textureSize", s.textureSize));

    const QVariantMap view = section(map, "view");
    s.yaw = number(view, "yaw", s.yaw);
    s.fill = number(view, "fill", s.fill);

    const QVariantMap lighting = section(map, "lighting");
    s.ambient = color(lighting, "ambient", s.ambient);
    s.key = color(lighting, "key", s.key);
    s.unlit = lighting.value(QStringLiteral("unlit"), s.unlit).toBool();

    const QString directory = map.value(QStringLiteral("directory")).toString();
    s.shader = resolvePath(directory, map.value(QStringLiteral("shader")).toString());
    for (const QVariant &entry : map.value(QStringLiteral("lights")).toList()) {
        const QVariantMap m = entry.toMap();
        Light light;
        light.bone = m.value(QStringLiteral("bone")).toString();
        light.offset = vector(m.value(QStringLiteral("offset")));
        light.color = color(m, "color", light.color);
        light.radius = number(m, "radius", light.radius);
        light.intensity = number(m, "intensity", light.intensity);
        light.flicker = number(m, "flicker", light.flicker);
        s.lights.push_back(light);
    }
    for (const QVariant &entry : map.value(QStringLiteral("effects")).toList()) {
        const QVariantMap m = entry.toMap();
        Effect effect;
        effect.bone = m.value(QStringLiteral("bone")).toString();
        effect.offset = vector(m.value(QStringLiteral("offset")));
        const QVariantList size = m.value(QStringLiteral("size")).toList();
        if (size.size() == 2) {
            effect.width = size[0].toDouble();
            effect.height = size[1].toDouble();
        }
        effect.color = color(m, "color", effect.color);
        effect.shader = resolvePath(directory, m.value(QStringLiteral("shader")).toString());
        s.effects.push_back(effect);
    }

    const QVariantMap animation = section(map, "animation");
    s.clip = animation.value(QStringLiteral("clip")).toString();
    const QVariantMap additive = section(animation, "additive");
    s.additiveClip = additive.value(QStringLiteral("clip")).toString();
    s.additiveWeight = number(additive, "weight", s.additiveWeight);
    s.additivePosition = number(additive, "position", s.additivePosition);
    const QVariantMap blend = section(animation, "blend");
    s.blendClip = blend.value(QStringLiteral("clip")).toString();
    s.blendAdditiveClip = blend.value(QStringLiteral("additive")).toString();
    s.blendWeight = number(blend, "weight", s.blendWeight);
    s.blendRate = number(blend, "rate", s.blendRate);
    s.blendRange = number(blend, "range", s.blendRange);
    s.blendBones = section(blend, "bones");
    s.stabilize = animation.value(QStringLiteral("stabilize")).toStringList();
    s.attachments = section(animation, "attachments");
    return s;
}

Rig Rig::resolve(const Settings &settings, const Model &model)
{
    Rig rig;
    rig.clip = clipIndex(model, settings.clip);
    if (rig.clip < 0 && !model.animations.empty())
        rig.clip = 0;
    rig.additive = clipIndex(model, settings.additiveClip);
    rig.blend = clipIndex(model, settings.blendClip);
    rig.blendAdditive = clipIndex(model, settings.blendAdditiveClip);
    for (const Light &light : settings.lights)
        rig.lightBones.push_back(model.nodeIndex(light.bone));
    for (const Effect &effect : settings.effects)
        rig.effectBones.push_back(model.nodeIndex(effect.bone));

    rig.blendScale.assign(model.nodes.size(), settings.blendBones.isEmpty() ? 1.0f : 0.0f);
    for (size_t i = 0; i < rig.blendScale.size(); ++i) {
        for (int n = int(i); n >= 0; n = model.parents[size_t(n)]) {
            const auto it = settings.blendBones.constFind(model.nodes[size_t(n)].name);
            if (it != settings.blendBones.constEnd()) {
                rig.blendScale[i] = it->toFloat();
                break;
            }
        }
    }

    for (const QString &name : settings.stabilize)
        rig.stabilize.push_back(model.nodeIndex(name));
    for (auto it = settings.attachments.constBegin(); it != settings.attachments.constEnd(); ++it)
        rig.attachments.emplace_back(model.nodeIndex(it.key()), model.nodeIndex(it.value().toString()));
    return rig;
}

}

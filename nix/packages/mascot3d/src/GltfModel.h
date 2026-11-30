#pragma once

#include <QImage>
#include <QMatrix4x4>
#include <QQuaternion>
#include <QString>
#include <QStringList>
#include <QVector3D>
#include <QVector4D>

#include <cstdint>
#include <memory>
#include <vector>

namespace mascot {

struct Bounds {
    QVector3D min{1e30f, 1e30f, 1e30f};
    QVector3D max{-1e30f, -1e30f, -1e30f};

    bool valid() const { return min.x() <= max.x(); }
    void add(const QVector3D &p);
};

struct Node {
    QString name;
    std::vector<int> children;
    QVector3D translation;
    QQuaternion rotation;
    QVector3D scale{1, 1, 1};
    QMatrix4x4 matrix;
    bool hasMatrix = false;
    int mesh = -1;
    int skin = -1;
};

struct Material {
    QVector4D color{1, 1, 1, 1};
    int texture = -1;
    QVector3D emissive;
    int emissiveTexture = -1;
    float cutoff = -1;
    bool blend = false;
    bool doubleSided = false;
    bool unlit = false;
};

struct Texture {
    QImage image;
    int wrapS = 0x2901;
    int wrapT = 0x2901;
};

struct Primitive {
    std::vector<uint8_t> vertices;
    std::vector<uint8_t> indices;
    int vertexCount = 0;
    int indexCount = 0;
    int stride = 0;
    int material = -1;
    bool wideIndices = false;
    bool skinned = false;
    bool wideJoints = false;
};

struct Skin {
    std::vector<int> joints;
    std::vector<QMatrix4x4> inverseBinds;
};

enum class Path { Translation, Rotation, Scale };
enum class Interpolation { Linear, Step, Cubic };

struct Channel {
    int node = -1;
    bool absolute = false;
    Path path = Path::Translation;
    Interpolation interpolation = Interpolation::Linear;
    std::vector<float> times;
    std::vector<float> values;
    int comps = 3;
};

struct Animation {
    QString name;
    std::vector<Channel> channels;
    float duration = 0;
    Bounds bounds;
};

struct PoseLayer {
    int animation = -1;
    float time = 0;
    int additive = -1;
    float additiveTime = 0;
    float additiveWeight = 0;
};

struct Model {
    std::vector<Node> nodes;
    std::vector<int> parents;
    std::vector<int> roots;
    std::vector<Skin> skins;
    std::vector<Material> materials;
    std::vector<Animation> animations;
    Bounds restBounds;
    int maxJoints = 0;

    struct Trs {
        QVector3D t;
        QQuaternion r;
        QVector3D s;
        bool animated = false;
    };

    std::vector<QMatrix4x4> pose(int animation, float time) const;
    std::vector<QMatrix4x4> pose(const PoseLayer &layer, const PoseLayer *blendLayer, float blend,
                                 const std::vector<std::pair<int, int>> &attachments, const std::vector<float> &blendScale = {},
                                 const std::vector<int> &stabilize = {}) const;
    std::vector<Trs> sampleLayer(const PoseLayer &layer) const;
    int nodeIndex(const QString &name) const;
    QStringList animationNames() const;
};

struct Geometry {
    std::vector<std::vector<Primitive>> meshes;
    std::vector<Texture> textures;
};

struct Loaded {
    std::shared_ptr<const Model> model;
    std::shared_ptr<Geometry> geometry;
    QString error;
};

Loaded loadModel(const QString &path, int maxTextureSize);

}

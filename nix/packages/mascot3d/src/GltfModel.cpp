#include "GltfModel.h"

#include "cgltf.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QVector2D>

#include <algorithm>
#include <array>
#include <cmath>
#include <cstring>
#include <map>

namespace mascot {

namespace {

struct BoundsVertex {
    QVector3D position;
    std::array<int, 4> joints{-1, -1, -1, -1};
    std::array<float, 4> weights{};
};

template<typename T>
int indexOf(const T *item, const T *first)
{
    return item ? int(item - first) : -1;
}

QMatrix4x4 columnMajor(const float *values)
{
    return QMatrix4x4(values).transposed();
}

uint32_t packNormal(QVector3D n)
{
    n.normalize();
    auto q = [](float v) { return uint32_t(int(std::lround(std::clamp(v, -1.0f, 1.0f) * 511.0f)) & 0x3ff); };
    return q(n.x()) | (q(n.y()) << 10) | (q(n.z()) << 20);
}

std::array<uint8_t, 4> quantizeWeights(const std::array<float, 4> &w)
{
    const float sum = w[0] + w[1] + w[2] + w[3];
    if (sum <= 0)
        return {255, 0, 0, 0};
    std::array<uint8_t, 4> q{};
    int total = 0;
    int largest = 0;
    for (int i = 0; i < 4; ++i) {
        q[i] = uint8_t(std::lround(std::max(w[i], 0.0f) / sum * 255.0f));
        total += q[i];
        if (w[i] > w[largest])
            largest = i;
    }
    q[largest] = uint8_t(std::clamp(int(q[largest]) + 255 - total, 0, 255));
    return q;
}

template<typename T>
void append(std::vector<uint8_t> &out, const T &value)
{
    const auto *bytes = reinterpret_cast<const uint8_t *>(&value);
    out.insert(out.end(), bytes, bytes + sizeof(T));
}

QImage decodeImage(const cgltf_image *image, const QString &dir, int maxSize)
{
    QByteArray bytes;
    if (image->buffer_view) {
        const auto *data = reinterpret_cast<const char *>(cgltf_buffer_view_data(image->buffer_view));
        bytes = QByteArray(data, qsizetype(image->buffer_view->size));
    } else if (image->uri) {
        QByteArray uri(image->uri);
        if (uri.startsWith("data:")) {
            bytes = QByteArray::fromBase64(uri.mid(uri.indexOf(',') + 1));
        } else {
            uri.resize(qsizetype(cgltf_decode_uri(uri.data())));
            QFile file(QDir(dir).filePath(QString::fromUtf8(uri)));
            if (file.open(QIODevice::ReadOnly))
                bytes = file.readAll();
        }
    }
    QImage decoded = QImage::fromData(bytes);
    if (decoded.isNull())
        return {};
    if (maxSize > 0 && std::max(decoded.width(), decoded.height()) > maxSize)
        decoded = decoded.scaled(maxSize, maxSize, Qt::KeepAspectRatio, Qt::SmoothTransformation);
    return decoded.convertToFormat(QImage::Format_RGBA8888);
}

bool sample(const Channel &c, float t, float *out)
{
    const int n = int(c.times.size());
    const int parts = c.interpolation == Interpolation::Cubic ? 3 : 1;
    if (n == 0 || c.values.size() < size_t(n * parts * c.comps))
        return false;
    auto value = [&](int k, int part) { return &c.values[size_t((k * parts + part) * c.comps)]; };
    const int mid = parts == 3 ? 1 : 0;
    if (n == 1 || t <= c.times[0]) {
        std::memcpy(out, value(0, mid), sizeof(float) * c.comps);
        return true;
    }
    if (t >= c.times[n - 1]) {
        std::memcpy(out, value(n - 1, mid), sizeof(float) * c.comps);
        return true;
    }
    const int k = int(std::upper_bound(c.times.begin(), c.times.end(), t) - c.times.begin()) - 1;
    const float dt = c.times[k + 1] - c.times[k];
    const float u = dt > 0 ? (t - c.times[k]) / dt : 0;
    if (c.interpolation == Interpolation::Step) {
        std::memcpy(out, value(k, 0), sizeof(float) * c.comps);
        return true;
    }
    if (c.interpolation == Interpolation::Cubic) {
        const float u2 = u * u;
        const float u3 = u2 * u;
        const float h00 = 2 * u3 - 3 * u2 + 1;
        const float h10 = u3 - 2 * u2 + u;
        const float h01 = -2 * u3 + 3 * u2;
        const float h11 = u3 - u2;
        const float *v0 = value(k, 1);
        const float *b0 = value(k, 2);
        const float *a1 = value(k + 1, 0);
        const float *v1 = value(k + 1, 1);
        for (int i = 0; i < c.comps; ++i)
            out[i] = h00 * v0[i] + h10 * dt * b0[i] + h01 * v1[i] + h11 * dt * a1[i];
    } else if (c.path == Path::Rotation) {
        const float *a = value(k, 0);
        const float *b = value(k + 1, 0);
        const QQuaternion q = QQuaternion::slerp(QQuaternion(a[3], a[0], a[1], a[2]), QQuaternion(b[3], b[0], b[1], b[2]), u);
        out[0] = q.x();
        out[1] = q.y();
        out[2] = q.z();
        out[3] = q.scalar();
        return true;
    } else {
        const float *a = value(k, 0);
        const float *b = value(k + 1, 0);
        for (int i = 0; i < c.comps; ++i)
            out[i] = a[i] + (b[i] - a[i]) * u;
    }
    if (c.path == Path::Rotation) {
        const float len = std::sqrt(out[0] * out[0] + out[1] * out[1] + out[2] * out[2] + out[3] * out[3]);
        for (int i = 0; i < 4 && len > 0; ++i)
            out[i] /= len;
    }
    return true;
}

void accumulate(const Model &model, const std::vector<std::vector<BoundsVertex>> &meshVertices,
                const std::vector<QMatrix4x4> &world, Bounds &bounds)
{
    std::vector<QMatrix4x4> palette;
    for (size_t n = 0; n < model.nodes.size(); ++n) {
        const Node &node = model.nodes[n];
        if (node.mesh < 0 || size_t(node.mesh) >= meshVertices.size())
            continue;
        palette.clear();
        if (node.skin >= 0) {
            const Skin &skin = model.skins[size_t(node.skin)];
            for (size_t j = 0; j < skin.joints.size(); ++j)
                palette.push_back(size_t(skin.joints[j]) < world.size() ? world[size_t(skin.joints[j])] * skin.inverseBinds[j] : QMatrix4x4());
        }
        for (const BoundsVertex &v : meshVertices[size_t(node.mesh)]) {
            if (v.joints[0] < 0 || palette.empty()) {
                bounds.add(world[n].map(v.position));
                continue;
            }
            QVector3D sum;
            float total = 0;
            for (int k = 0; k < 4; ++k) {
                if (v.weights[k] <= 0 || v.joints[k] < 0 || size_t(v.joints[k]) >= palette.size())
                    continue;
                sum += v.weights[k] * palette[size_t(v.joints[k])].map(v.position);
                total += v.weights[k];
            }
            if (total > 0)
                bounds.add(sum / total);
        }
    }
}

}

void Bounds::add(const QVector3D &p)
{
    min = QVector3D(std::min(min.x(), p.x()), std::min(min.y(), p.y()), std::min(min.z(), p.z()));
    max = QVector3D(std::max(max.x(), p.x()), std::max(max.y(), p.y()), std::max(max.z(), p.z()));
}

std::vector<QMatrix4x4> Model::pose(int animation, float time) const
{
    PoseLayer layer;
    layer.animation = animation;
    layer.time = time;
    return pose(layer, nullptr, 0, {});
}

std::vector<Model::Trs> Model::sampleLayer(const PoseLayer &layer) const
{
    std::vector<Trs> trs(nodes.size());
    for (size_t i = 0; i < nodes.size(); ++i)
        trs[i] = {nodes[i].translation, nodes[i].rotation, nodes[i].scale};
    float v[4];
    if (layer.animation >= 0 && size_t(layer.animation) < animations.size()) {
        for (const Channel &c : animations[size_t(layer.animation)].channels) {
            if (c.node < 0 || size_t(c.node) >= nodes.size() || !sample(c, layer.time, v))
                continue;
            Trs &slot = trs[size_t(c.node)];
            switch (c.path) {
            case Path::Translation: slot.t = QVector3D(v[0], v[1], v[2]); break;
            case Path::Rotation: slot.r = QQuaternion(v[3], v[0], v[1], v[2]); break;
            case Path::Scale: slot.s = QVector3D(v[0], v[1], v[2]); break;
            }
            slot.animated = true;
        }
    }
    if (layer.additive >= 0 && size_t(layer.additive) < animations.size() && layer.additiveWeight > 0) {
        for (const Channel &c : animations[size_t(layer.additive)].channels) {
            if (c.node < 0 || size_t(c.node) >= nodes.size() || c.path != Path::Rotation || c.absolute
                || !sample(c, layer.additiveTime, v))
                continue;
            Trs &slot = trs[size_t(c.node)];
            slot.r = slot.r * QQuaternion::slerp(QQuaternion(), QQuaternion(v[3], v[0], v[1], v[2]), layer.additiveWeight);
            slot.animated = true;
        }
    }
    return trs;
}

std::vector<QMatrix4x4> Model::pose(const PoseLayer &layer, const PoseLayer *blendLayer, float blend,
                                    const std::vector<std::pair<int, int>> &attachments, const std::vector<float> &blendScale,
                                    const std::vector<int> &stabilize) const
{
    auto blended = [&](bool additive) {
        PoseLayer a = layer;
        PoseLayer b = blendLayer ? *blendLayer : PoseLayer{};
        if (!additive)
            a.additiveWeight = b.additiveWeight = 0;
        std::vector<Trs> out = sampleLayer(a);
        if (b.animation >= 0) {
            const std::vector<Trs> other = sampleLayer(b);
            for (size_t i = 0; i < out.size(); ++i) {
                const float w = blend * (i < blendScale.size() ? blendScale[i] : 1.0f);
                out[i].t = out[i].t + (other[i].t - out[i].t) * w;
                out[i].r = w >= 0 ? QQuaternion::slerp(out[i].r, other[i].r, w)
                                  : out[i].r * QQuaternion::slerp(QQuaternion(), (out[i].r.conjugated() * other[i].r).conjugated(), -w);
                out[i].s = out[i].s + (other[i].s - out[i].s) * w;
                out[i].animated = out[i].animated || other[i].animated;
            }
        }
        return out;
    };
    std::vector<Trs> trs = blended(true);
    auto compose = [&](const std::vector<Trs> &trs) {
        std::vector<QMatrix4x4> world(nodes.size());
        std::vector<std::pair<int, QMatrix4x4>> stack;
        for (int r : roots)
            stack.emplace_back(r, QMatrix4x4());
        std::vector<bool> visited(nodes.size());
        while (!stack.empty()) {
            auto [i, parent] = stack.back();
            stack.pop_back();
            if (i < 0 || size_t(i) >= nodes.size() || visited[size_t(i)])
                continue;
            visited[size_t(i)] = true;
            const Node &node = nodes[size_t(i)];
            const Trs &t = trs[size_t(i)];
            QMatrix4x4 local;
            if (node.hasMatrix && !t.animated) {
                local = node.matrix;
            } else {
                local.translate(t.t);
                local.rotate(t.r);
                local.scale(t.s);
            }
            world[size_t(i)] = parent * local;
            for (int c : node.children)
                stack.emplace_back(c, world[size_t(i)]);
        }
        return world;
    };
    std::vector<QMatrix4x4> world = compose(trs);
    const auto rotation = [](const QMatrix4x4 &m) { return QQuaternion::fromRotationMatrix(m.toGenericMatrix<3, 3>()).normalized(); };
    if (!stabilize.empty()) {
        const std::vector<QMatrix4x4> steady = compose(blended(false));
        for (int bone : stabilize) {
            if (bone < 0 || size_t(bone) >= nodes.size())
                continue;
            const int parent = parents[size_t(bone)];
            trs[size_t(bone)].r = (parent >= 0 ? rotation(world[size_t(parent)]).inverted() : QQuaternion()) * rotation(steady[size_t(bone)]);
            trs[size_t(bone)].animated = true;
            world = compose(trs);
        }
    }
    if (attachments.empty())
        return world;
    for (const auto &[bone, target] : attachments) {
        if (bone < 0 || target < 0 || size_t(bone) >= nodes.size() || size_t(target) >= nodes.size())
            continue;
        const int parent = parents[size_t(bone)];
        const QMatrix4x4 local = (parent >= 0 ? world[size_t(parent)].inverted() : QMatrix4x4()) * world[size_t(target)];
        Trs &slot = trs[size_t(bone)];
        slot.t = local.column(3).toVector3D();
        slot.r = rotation(local);
        slot.s = QVector3D(1, 1, 1);
        slot.animated = true;
    }
    return compose(trs);
}

int Model::nodeIndex(const QString &name) const
{
    for (size_t i = 0; i < nodes.size(); ++i) {
        if (nodes[i].name == name)
            return int(i);
    }
    return -1;
}

QStringList Model::animationNames() const
{
    QStringList names;
    for (const Animation &a : animations)
        names << a.name;
    return names;
}

Loaded loadModel(const QString &path, int maxTextureSize)
{
    Loaded result;
    const QByteArray file = QFile::encodeName(path);
    cgltf_options options{};
    cgltf_data *data = nullptr;
    if (cgltf_parse_file(&options, file.constData(), &data) != cgltf_result_success
        || cgltf_load_buffers(&options, data, file.constData()) != cgltf_result_success) {
        cgltf_free(data);
        result.error = QStringLiteral("could not read %1").arg(path);
        return result;
    }
    std::unique_ptr<cgltf_data, decltype(&cgltf_free)> guard(data, cgltf_free);

    auto model = std::make_shared<Model>();
    auto geometry = std::make_shared<Geometry>();
    const QString dir = QFileInfo(path).absolutePath();

    model->nodes.resize(data->nodes_count);
    model->parents.assign(data->nodes_count, -1);
    for (size_t i = 0; i < data->nodes_count; ++i) {
        const cgltf_node &src = data->nodes[i];
        Node &node = model->nodes[i];
        node.name = QString::fromUtf8(src.name ? src.name : "");
        for (size_t c = 0; c < src.children_count; ++c)
            node.children.push_back(indexOf(src.children[c], data->nodes));
        if (src.has_matrix) {
            node.hasMatrix = true;
            node.matrix = columnMajor(src.matrix);
        }
        if (src.has_translation)
            node.translation = QVector3D(src.translation[0], src.translation[1], src.translation[2]);
        if (src.has_rotation)
            node.rotation = QQuaternion(src.rotation[3], src.rotation[0], src.rotation[1], src.rotation[2]);
        if (src.has_scale)
            node.scale = QVector3D(src.scale[0], src.scale[1], src.scale[2]);
        model->parents[i] = indexOf(src.parent, data->nodes);
        node.mesh = indexOf(src.mesh, data->meshes);
        node.skin = indexOf(src.skin, data->skins);
    }

    const cgltf_scene *scene = data->scene ? data->scene : (data->scenes_count > 0 ? data->scenes : nullptr);
    if (scene) {
        for (size_t i = 0; i < scene->nodes_count; ++i)
            model->roots.push_back(indexOf(scene->nodes[i], data->nodes));
    } else {
        for (size_t i = 0; i < data->nodes_count; ++i) {
            if (!data->nodes[i].parent)
                model->roots.push_back(int(i));
        }
    }

    std::map<const cgltf_texture *, int> textureIndex;
    auto textureFor = [&](const cgltf_texture *texture) -> int {
        if (!texture || !texture->image)
            return -1;
        if (auto it = textureIndex.find(texture); it != textureIndex.end())
            return it->second;
        Texture t;
        t.image = decodeImage(texture->image, dir, maxTextureSize);
        if (texture->sampler) {
            t.wrapS = texture->sampler->wrap_s ? texture->sampler->wrap_s : t.wrapS;
            t.wrapT = texture->sampler->wrap_t ? texture->sampler->wrap_t : t.wrapT;
        }
        const int index = t.image.isNull() ? -1 : int(geometry->textures.size());
        if (index >= 0)
            geometry->textures.push_back(std::move(t));
        textureIndex[texture] = index;
        return index;
    };

    for (size_t i = 0; i < data->materials_count; ++i) {
        const cgltf_material &src = data->materials[i];
        Material m;
        if (src.has_pbr_metallic_roughness) {
            const float *f = src.pbr_metallic_roughness.base_color_factor;
            m.color = QVector4D(f[0], f[1], f[2], f[3]);
            m.texture = textureFor(src.pbr_metallic_roughness.base_color_texture.texture);
        }
        const float strength = src.has_emissive_strength ? src.emissive_strength.emissive_strength : 1.0f;
        m.emissive = QVector3D(src.emissive_factor[0], src.emissive_factor[1], src.emissive_factor[2]) * strength;
        m.emissiveTexture = textureFor(src.emissive_texture.texture);
        m.cutoff = src.alpha_mode == cgltf_alpha_mode_mask ? src.alpha_cutoff : -1;
        m.blend = src.alpha_mode == cgltf_alpha_mode_blend;
        m.doubleSided = src.double_sided;
        m.unlit = src.unlit;
        model->materials.push_back(m);
    }

    std::vector<std::vector<BoundsVertex>> meshVertices(data->meshes_count);
    geometry->meshes.resize(data->meshes_count);
    for (size_t mi = 0; mi < data->meshes_count; ++mi) {
        const cgltf_mesh &mesh = data->meshes[mi];
        for (size_t pi = 0; pi < mesh.primitives_count; ++pi) {
            const cgltf_primitive &prim = mesh.primitives[pi];
            if (prim.type != cgltf_primitive_type_triangles)
                continue;
            const cgltf_accessor *position = nullptr;
            const cgltf_accessor *normal = nullptr;
            const cgltf_accessor *texcoord = nullptr;
            const cgltf_accessor *joints = nullptr;
            const cgltf_accessor *weights = nullptr;
            for (size_t a = 0; a < prim.attributes_count; ++a) {
                const cgltf_attribute &attr = prim.attributes[a];
                if (attr.index != 0)
                    continue;
                switch (attr.type) {
                case cgltf_attribute_type_position: position = attr.data; break;
                case cgltf_attribute_type_normal: normal = attr.data; break;
                case cgltf_attribute_type_texcoord: texcoord = attr.data; break;
                case cgltf_attribute_type_joints: joints = attr.data; break;
                case cgltf_attribute_type_weights: weights = attr.data; break;
                default: break;
                }
            }
            if (!position || position->count == 0)
                continue;
            const size_t count = position->count;
            std::vector<QVector3D> pos(count);
            std::vector<QVector3D> nor(count);
            std::vector<QVector2D> uv(count);
            std::vector<std::array<int, 4>> jnt(count, {0, 0, 0, 0});
            std::vector<std::array<float, 4>> wgt(count, {1, 0, 0, 0});
            float v[4];
            cgltf_uint u[4];
            for (size_t i = 0; i < count; ++i) {
                cgltf_accessor_read_float(position, i, v, 3);
                pos[i] = QVector3D(v[0], v[1], v[2]);
                if (normal && cgltf_accessor_read_float(normal, i, v, 3))
                    nor[i] = QVector3D(v[0], v[1], v[2]);
                if (texcoord && cgltf_accessor_read_float(texcoord, i, v, 2))
                    uv[i] = QVector2D(v[0], v[1]);
                if (joints && weights) {
                    cgltf_accessor_read_uint(joints, i, u, 4);
                    cgltf_accessor_read_float(weights, i, v, 4);
                    jnt[i] = {int(u[0]), int(u[1]), int(u[2]), int(u[3])};
                    wgt[i] = {v[0], v[1], v[2], v[3]};
                }
            }
            std::vector<uint32_t> indices;
            if (prim.indices) {
                indices.resize(prim.indices->count);
                for (size_t i = 0; i < indices.size(); ++i)
                    indices[i] = uint32_t(cgltf_accessor_read_index(prim.indices, i));
            } else {
                indices.resize(count);
                for (size_t i = 0; i < count; ++i)
                    indices[i] = uint32_t(i);
            }
            indices.resize(indices.size() / 3 * 3);
            if (!normal) {
                for (size_t i = 0; i + 2 < indices.size(); i += 3) {
                    const uint32_t a = indices[i], b = indices[i + 1], c = indices[i + 2];
                    if (a >= count || b >= count || c >= count)
                        continue;
                    const QVector3D face = QVector3D::crossProduct(pos[b] - pos[a], pos[c] - pos[a]);
                    nor[a] += face;
                    nor[b] += face;
                    nor[c] += face;
                }
            }

            Primitive out;
            out.skinned = joints && weights;
            out.wideJoints = out.skinned && std::any_of(jnt.begin(), jnt.end(), [](const auto &j) {
                return *std::max_element(j.begin(), j.end()) > 255;
            });
            out.stride = 24 + (out.skinned ? (out.wideJoints ? 8 : 4) + 4 : 0);
            out.vertexCount = int(count);
            out.material = indexOf(prim.material, data->materials);
            out.vertices.reserve(count * size_t(out.stride));
            for (size_t i = 0; i < count; ++i) {
                append(out.vertices, pos[i]);
                append(out.vertices, packNormal(nor[i]));
                append(out.vertices, uv[i]);
                if (out.skinned) {
                    for (int k = 0; k < 4; ++k) {
                        if (out.wideJoints)
                            append(out.vertices, uint16_t(jnt[i][k]));
                        else
                            append(out.vertices, uint8_t(jnt[i][k]));
                    }
                    append(out.vertices, quantizeWeights(wgt[i]));
                }
                BoundsVertex bv;
                bv.position = pos[i];
                if (out.skinned) {
                    bv.joints = jnt[i];
                    bv.weights = wgt[i];
                }
                meshVertices[mi].push_back(bv);
            }
            out.wideIndices = count > 65535;
            out.indexCount = int(indices.size());
            for (uint32_t index : indices) {
                if (out.wideIndices)
                    append(out.indices, index);
                else
                    append(out.indices, uint16_t(index));
            }
            geometry->meshes[mi].push_back(std::move(out));
        }
    }

    for (size_t i = 0; i < data->skins_count; ++i) {
        const cgltf_skin &src = data->skins[i];
        Skin skin;
        for (size_t j = 0; j < src.joints_count; ++j) {
            skin.joints.push_back(std::max(0, indexOf(src.joints[j], data->nodes)));
            float m[16];
            if (src.inverse_bind_matrices && cgltf_accessor_read_float(src.inverse_bind_matrices, j, m, 16))
                skin.inverseBinds.push_back(columnMajor(m));
            else
                skin.inverseBinds.emplace_back();
        }
        model->maxJoints = std::max(model->maxJoints, int(skin.joints.size()));
        model->skins.push_back(std::move(skin));
    }

    for (size_t i = 0; i < data->animations_count; ++i) {
        const cgltf_animation &src = data->animations[i];
        Animation anim;
        anim.name = src.name ? QString::fromUtf8(src.name) : QStringLiteral("animation_%1").arg(i);
        for (size_t c = 0; c < src.channels_count; ++c) {
            const cgltf_animation_channel &ch = src.channels[c];
            if (!ch.target_node || !ch.sampler || !ch.sampler->input || !ch.sampler->output)
                continue;
            Channel channel;
            switch (ch.target_path) {
            case cgltf_animation_path_type_translation: channel.path = Path::Translation; break;
            case cgltf_animation_path_type_rotation: channel.path = Path::Rotation; break;
            case cgltf_animation_path_type_scale: channel.path = Path::Scale; break;
            default: continue;
            }
            channel.node = indexOf(ch.target_node, data->nodes);
            channel.comps = channel.path == Path::Rotation ? 4 : 3;
            switch (ch.sampler->interpolation) {
            case cgltf_interpolation_type_step: channel.interpolation = Interpolation::Step; break;
            case cgltf_interpolation_type_cubic_spline: channel.interpolation = Interpolation::Cubic; break;
            default: channel.interpolation = Interpolation::Linear; break;
            }
            channel.times.resize(cgltf_accessor_unpack_floats(ch.sampler->input, nullptr, 0));
            cgltf_accessor_unpack_floats(ch.sampler->input, channel.times.data(), channel.times.size());
            channel.values.resize(cgltf_accessor_unpack_floats(ch.sampler->output, nullptr, 0));
            cgltf_accessor_unpack_floats(ch.sampler->output, channel.values.data(), channel.values.size());
            if (!channel.times.empty())
                anim.duration = std::max(anim.duration, channel.times.back());
            for (size_t k = 3; channel.path == Path::Rotation && k < channel.values.size(); k += 4)
                channel.absolute |= std::abs(channel.values[k]) < 0.7f;
            anim.channels.push_back(std::move(channel));
        }
        model->animations.push_back(std::move(anim));
    }

    accumulate(*model, meshVertices, model->pose(-1, 0), model->restBounds);
    for (size_t a = 0; a < model->animations.size(); ++a) {
        Animation &anim = model->animations[a];
        const int samples = std::clamp(int(std::ceil(anim.duration * 20)), 1, 200);
        for (int s = 0; s <= samples; ++s)
            accumulate(*model, meshVertices, model->pose(int(a), anim.duration * float(s) / float(samples)), anim.bounds);
    }

    result.model = model;
    result.geometry = geometry;
    return result;
}

}

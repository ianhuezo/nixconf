#pragma once

#include "GltfModel.h"
#include "Settings.h"

#include <QElapsedTimer>
#include <QFileSystemWatcher>
#include <QQuickItem>
#include <QTimer>
#include <QUrl>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

class GltfMascot : public QQuickItem
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QUrl source MEMBER m_source NOTIFY sourceChanged)
    Q_PROPERTY(QVariantMap settings READ settings WRITE setSettings NOTIFY settingsChanged)
    Q_PROPERTY(bool playing MEMBER m_playing NOTIFY playingChanged)
    Q_PROPERTY(QStringList animations READ animations NOTIFY modelChanged)
    Q_PROPERTY(QString error READ error NOTIFY modelChanged)

public:
    explicit GltfMascot(QQuickItem *parent = nullptr);

    QVariantMap settings() const { return m_settingsMap; }
    void setSettings(const QVariantMap &settings);
    QStringList animations() const;
    QString error() const { return m_error; }

signals:
    void sourceChanged();
    void settingsChanged();
    void playingChanged();
    void modelChanged();

protected:
    QSGNode *updatePaintNode(QSGNode *node, UpdatePaintNodeData *) override;
    void geometryChange(const QRectF &newGeometry, const QRectF &oldGeometry) override;

private:
    friend class MascotNode;

    Q_INVOKABLE void reload();
    void resolveRig();
    void refreshShaders();
    void updateTimer();
    void tick();

    QUrl m_source;
    QVariantMap m_settingsMap;
    mascot::Settings m_settings;
    mascot::ShaderSources m_shaders;
    QFileSystemWatcher m_watcher;
    bool m_playing = true;

    std::shared_ptr<const mascot::Model> m_model;
    std::shared_ptr<mascot::Geometry> m_geometry;
    std::shared_ptr<const mascot::Rig> m_rig;
    QString m_error;
    quint64 m_generation = 0;
    QTimer m_timer;
    QElapsedTimer m_clock;
    double m_time = 0;
};

// SPDX-License-Identifier: Apache-2.0 OR LGPL-3.0-only OR GPL-2.0-only OR GPL-3.0-only

#include "occlusionwatcher.h"

#include <QGuiApplication>
#include <QLoggingCategory>
#include <QSet>
#include <QString>

#include <cstdint>

Q_DECLARE_LOGGING_CATEGORY(WWP)

class OcclusionWatcher::Handle : public QtWayland::treeland_foreign_toplevel_handle_v2
{
public:
    Handle(OcclusionWatcher *owner, struct ::treeland_foreign_toplevel_handle_v2 *obj)
        : QtWayland::treeland_foreign_toplevel_handle_v2(obj)
        , m_owner(owner)
    {
    }

    ~Handle() override
    {
        if (object())
            destroy();
    }

    bool occludes() const
    {
        if (m_minimized || !(m_maximized || m_fullscreen))
            return false;
        // 兜底排除桌面层自身（正常是 layer-shell，不会出现在 toplevel 里）
        if (m_appId == QLatin1String("dde-desktop") || m_appId == QLatin1String("org.deepin.dde.desktop"))
            return false;
        return true;
    }

    const QSet<struct ::wl_output *> &outputs() const { return m_outputs; }

protected:
    void treeland_foreign_toplevel_handle_v2_app_id(const QString &app_id) override
    {
        m_pendingAppId = app_id;
    }

    void treeland_foreign_toplevel_handle_v2_output_enter(struct ::wl_output *output) override
    {
        if (output)
            m_pendingOutputs.insert(output);
    }

    void treeland_foreign_toplevel_handle_v2_output_leave(struct ::wl_output *output) override
    {
        if (output)
            m_pendingOutputs.remove(output);
    }

    void treeland_foreign_toplevel_handle_v2_state(wl_array *state) override
    {
        m_pendingMaximized = false;
        m_pendingMinimized = false;
        m_pendingFullscreen = false;
        if (!state || !state->data)
            return;
        const auto *begin = static_cast<const uint32_t *>(state->data);
        const auto *end = begin + state->size / sizeof(uint32_t);
        for (const uint32_t *p = begin; p < end; ++p) {
            if (*p == state_maximized)
                m_pendingMaximized = true;
            else if (*p == state_minimized)
                m_pendingMinimized = true;
            else if (*p == state_fullscreen)
                m_pendingFullscreen = true;
        }
    }

    void treeland_foreign_toplevel_handle_v2_done() override
    {
        m_appId = m_pendingAppId;
        m_outputs = m_pendingOutputs;
        m_maximized = m_pendingMaximized;
        m_minimized = m_pendingMinimized;
        m_fullscreen = m_pendingFullscreen;
        if (m_owner)
            m_owner->recompute();
    }

    void treeland_foreign_toplevel_handle_v2_closed() override
    {
        if (m_owner)
            m_owner->removeHandle(this);
        delete this;
    }

private:
    OcclusionWatcher *m_owner = nullptr;
    QString m_appId;
    QString m_pendingAppId;
    QSet<struct ::wl_output *> m_outputs;
    QSet<struct ::wl_output *> m_pendingOutputs;
    bool m_maximized = false;
    bool m_minimized = false;
    bool m_fullscreen = false;
    bool m_pendingMaximized = false;
    bool m_pendingMinimized = false;
    bool m_pendingFullscreen = false;
};

OcclusionWatcher::OcclusionWatcher(QObject *parent)
    : QWaylandClientExtensionTemplate<OcclusionWatcher>(1)
{
    setParent(parent);
    connect(this, &OcclusionWatcher::activeChanged, this, [this]() {
        qCInfo(WWP) << "wwp: 窗口遮挡检测" << (isActive() ? "已启用 (treeland_foreign_toplevel_manager_v2)" : "未启用");
    });
    connect(qApp, &QGuiApplication::screenAdded, this, [this]() { recompute(); });
    connect(qApp, &QGuiApplication::screenRemoved, this, [this]() { recompute(); });
}

OcclusionWatcher::~OcclusionWatcher()
{
    const auto handles = m_handles;
    m_handles.clear();
    for (Handle *h : handles)
        delete h;
    if (object())
        destroy();
}

void OcclusionWatcher::instantiate()
{
    initialize();
}

void OcclusionWatcher::treeland_foreign_toplevel_manager_v2_toplevel(struct ::treeland_foreign_toplevel_handle_v2 *toplevel)
{
    if (!toplevel)
        return;
    m_handles.append(new Handle(this, toplevel));
}

void OcclusionWatcher::treeland_foreign_toplevel_manager_v2_finished()
{
    const auto handles = m_handles;
    m_handles.clear();
    for (Handle *h : handles)
        delete h;
    if (m_occluded) {
        m_occluded = false;
        Q_EMIT occludedChanged(false);
    }
}

void OcclusionWatcher::removeHandle(Handle *handle)
{
    if (m_handles.removeOne(handle))
        recompute();
}

void OcclusionWatcher::recompute()
{
    const int screenCount = qMax(1, QGuiApplication::screens().size());
    bool anyOccluding = false;
    QSet<struct ::wl_output *> covered;

    for (const Handle *h : m_handles) {
        if (!h->occludes())
            continue;
        anyOccluding = true;
        for (struct ::wl_output *out : h->outputs())
            covered.insert(out);
    }

    // 单屏时只要有非最小化的最大化/全屏窗口即视为被遮挡；多屏时需每块屏都被盖住才暂停（所有屏幕共用同一个壁纸视图）
    const bool occ = screenCount <= 1 ? anyOccluding : (covered.size() >= screenCount);
    if (occ == m_occluded)
        return;
    m_occluded = occ;
    qCInfo(WWP) << "wwp:" << (occ ? "桌面被最大化/全屏窗口遮挡，暂停壁纸渲染" : "桌面已露出，恢复壁纸渲染");
    Q_EMIT occludedChanged(occ);
}

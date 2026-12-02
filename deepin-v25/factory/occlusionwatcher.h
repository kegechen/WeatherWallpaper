// SPDX-License-Identifier: Apache-2.0 OR LGPL-3.0-only OR GPL-2.0-only OR GPL-3.0-only
//
// 通过 treeland_foreign_toplevel_manager_v2 监听顶层窗口状态：
// 当所有屏幕都被非最小化的最大化或全屏窗口盖住时，occluded 为 true，
// 供天气壁纸暂停渲染以降低 CPU / GPU 占用。

#pragma once

#include "qwayland-treeland-foreign-toplevel-manager-unstable-v2.h"

#include <QList>
#include <QObject>
#include <QtWaylandClient/QWaylandClientExtension>

class OcclusionWatcher
    : public QWaylandClientExtensionTemplate<OcclusionWatcher>
    , public QtWayland::treeland_foreign_toplevel_manager_v2
{
    Q_OBJECT
    Q_PROPERTY(bool occluded READ occluded NOTIFY occludedChanged)

public:
    explicit OcclusionWatcher(QObject *parent = nullptr);
    ~OcclusionWatcher() override;

    void instantiate();
    bool occluded() const { return m_occluded; }

Q_SIGNALS:
    void occludedChanged(bool occluded);

protected:
    void treeland_foreign_toplevel_manager_v2_toplevel(struct ::treeland_foreign_toplevel_handle_v2 *toplevel) override;
    void treeland_foreign_toplevel_manager_v2_finished() override;

private:
    class Handle;
    void removeHandle(Handle *handle);
    void recompute();

    QList<Handle *> m_handles;
    bool m_occluded = false;
};

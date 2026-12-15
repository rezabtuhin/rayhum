// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QCoreApplication>
#include <QDir>
#include <QFileInfo>
#include <QProcess>
#include <QStandardPaths>
#include <QString>

#ifdef Q_OS_WIN
#include <windows.h>
#endif

namespace RayhumTools {

// Locate external CLI tools (ffmpeg, ffprobe, metaflac, mkvpropedit):
// Checks next to the Rayhum binary first (for Windows / AppImage bundles),
// then falls back to the user's system PATH.
inline QString findTool(const QString &baseName)
{
    const QString appDir = QCoreApplication::applicationDirPath();
    if (!appDir.isEmpty()) {
#ifdef Q_OS_WIN
        const QString exeName = baseName.endsWith(QStringLiteral(".exe"), Qt::CaseInsensitive)
            ? baseName
            : (baseName + QStringLiteral(".exe"));
        const QString bundled = QDir(appDir).filePath(exeName);
        if (QFileInfo::exists(bundled) && QFileInfo(bundled).isFile()) {
            return bundled;
        }
#else
        const QString bundled = QDir(appDir).filePath(baseName);
        if (QFileInfo::exists(bundled) && QFileInfo(bundled).isExecutable()) {
            return bundled;
        }
#endif
    }
    const QString fromPath = QStandardPaths::findExecutable(baseName);
    return fromPath.isEmpty() ? baseName : fromPath;
}

inline bool hasTool(const QString &baseName)
{
    const QString appDir = QCoreApplication::applicationDirPath();
    if (!appDir.isEmpty()) {
#ifdef Q_OS_WIN
        const QString exeName = baseName.endsWith(QStringLiteral(".exe"), Qt::CaseInsensitive)
            ? baseName
            : (baseName + QStringLiteral(".exe"));
        if (QFileInfo::exists(QDir(appDir).filePath(exeName))) return true;
#else
        const QString bundled = QDir(appDir).filePath(baseName);
        if (QFileInfo::exists(bundled) && QFileInfo(bundled).isExecutable()) return true;
#endif
    }
    return !QStandardPaths::findExecutable(baseName).isEmpty();
}

// Prevent flashing console windows when spawning helper CLIs on Windows.
inline void configureSilentProcess(QProcess &proc)
{
#ifdef Q_OS_WIN
    proc.setCreateProcessArgumentsModifier([](QProcess::CreateProcessArguments *args) {
        args->flags |= CREATE_NO_WINDOW;
    });
#else
    Q_UNUSED(proc);
#endif
}

} // namespace RayhumTools

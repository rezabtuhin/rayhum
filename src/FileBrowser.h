#pragma once

#include <QObject>
#include <QString>
#include <QStringList>
#include <QVariantList>

class FileBrowser : public QObject {
    Q_OBJECT

    Q_PROPERTY(QString currentPath READ currentPath NOTIFY currentPathChanged)
    Q_PROPERTY(QString currentDirName READ currentDirName NOTIFY currentPathChanged)
    Q_PROPERTY(QVariantList breadcrumbs READ breadcrumbs NOTIFY currentPathChanged)
    Q_PROPERTY(QVariantList places READ places NOTIFY placesChanged)
    Q_PROPERTY(QVariantList drives READ drives NOTIFY placesChanged)
    Q_PROPERTY(QVariantList entries READ entries NOTIFY entriesChanged)

    Q_PROPERTY(bool canGoBack READ canGoBack NOTIFY historyChanged)
    Q_PROPERTY(bool canGoForward READ canGoForward NOTIFY historyChanged)
    Q_PROPERTY(bool canGoUp READ canGoUp NOTIFY currentPathChanged)

    Q_PROPERTY(bool showHidden READ showHidden WRITE setShowHidden NOTIFY optionsChanged)
    Q_PROPERTY(QString filterMode READ filterMode WRITE setFilterMode NOTIFY optionsChanged)
    Q_PROPERTY(bool onlyMatchingFiles READ onlyMatchingFiles WRITE setOnlyMatchingFiles NOTIFY optionsChanged)
    Q_PROPERTY(QString searchText READ searchText WRITE setSearchText NOTIFY optionsChanged)
    Q_PROPERTY(QString sortBy READ sortBy WRITE setSortBy NOTIFY optionsChanged)
    Q_PROPERTY(bool sortAsc READ sortAsc WRITE setSortAsc NOTIFY optionsChanged)
    Q_PROPERTY(QString errorText READ errorText NOTIFY entriesChanged)

public:
    explicit FileBrowser(QObject *parent = nullptr);

    QString currentPath() const { return m_currentPath; }
    QString currentDirName() const;
    QVariantList breadcrumbs() const { return m_breadcrumbs; }
    QVariantList places() const { return m_places; }
    QVariantList drives() const { return m_drives; }
    QVariantList entries() const { return m_entries; }

    bool canGoBack() const { return m_historyIndex > 0; }
    bool canGoForward() const { return m_historyIndex >= 0 && m_historyIndex + 1 < m_history.size(); }
    bool canGoUp() const;

    bool showHidden() const { return m_showHidden; }
    void setShowHidden(bool show);

    QString filterMode() const { return m_filterMode; }
    void setFilterMode(const QString &mode);

    bool onlyMatchingFiles() const { return m_onlyMatchingFiles; }
    void setOnlyMatchingFiles(bool only);

    QString searchText() const { return m_searchText; }
    void setSearchText(const QString &text);

    QString sortBy() const { return m_sortBy; }
    void setSortBy(const QString &col);

    bool sortAsc() const { return m_sortAsc; }
    void setSortAsc(bool asc);

    QString errorText() const { return m_errorText; }

    Q_INVOKABLE void openIn(const QString &initialPath, const QString &filterMode);
    Q_INVOKABLE bool navigate(const QString &path);
    Q_INVOKABLE void goBack();
    Q_INVOKABLE void goForward();
    Q_INVOKABLE void goUp();
    Q_INVOKABLE void refresh();
    Q_INVOKABLE void toggleSort(const QString &column);
    Q_INVOKABLE QString defaultDirFor(const QString &purpose) const;

signals:
    void currentPathChanged();
    void placesChanged();
    void entriesChanged();
    void historyChanged();
    void optionsChanged();

private:
    void rebuildPlacesAndDrives();
    void rebuildBreadcrumbs();
    void reloadEntries();
    bool navigateInternal(const QString &rawPath, bool recordHistory);
    bool matchesFilter(const QString &extLower) const;
    static QString classifyFile(const QString &extLower);
    static QString formatFileSize(qint64 bytes);
    static QString formatModifiedTime(qint64 msecsSinceEpoch);

    QString m_currentPath;
    QVariantList m_breadcrumbs;
    QVariantList m_places;
    QVariantList m_drives;
    QVariantList m_entries;

    QStringList m_history;
    int m_historyIndex = -1;

    bool m_showHidden = false;
    QString m_filterMode = QStringLiteral("media"); // "media" | "subtitles" | "playlists" | "folders" | "all"
    bool m_onlyMatchingFiles = true;
    QString m_searchText;
    QString m_sortBy = QStringLiteral("name");      // "name" | "size" | "modified"
    bool m_sortAsc = true;
    QString m_errorText;
};

#pragma once

#include <QColor>
#include <QHash>
#include <QMutex>
#include <QObject>
#include <QString>
#include <QStringList>
#include <QVariantList>
#include <QVariantMap>
#include <QSqlDatabase>
#include <atomic>
#include <cstdint>
#include <memory>

class MediaLibrary : public QObject {
    Q_OBJECT

    Q_PROPERTY(bool scanning READ scanning NOTIFY scanningChanged)
    Q_PROPERTY(QString searchQuery READ searchQuery WRITE setSearchQuery NOTIFY searchQueryChanged)
    Q_PROPERTY(QString videoSort READ videoSort WRITE setVideoSort NOTIFY libraryChanged)
    Q_PROPERTY(bool videoSortAsc READ videoSortAsc WRITE setVideoSortAsc NOTIFY libraryChanged)
    Q_PROPERTY(QString musicSort READ musicSort WRITE setMusicSort NOTIFY libraryChanged)
    Q_PROPERTY(bool musicSortAsc READ musicSortAsc WRITE setMusicSortAsc NOTIFY libraryChanged)

    Q_PROPERTY(QVariantList continueWatching READ continueWatching NOTIFY libraryChanged)
    Q_PROPERTY(QVariantList recentItems READ recentItems NOTIFY libraryChanged)
    Q_PROPERTY(QVariantList videoFolders READ videoFolders NOTIFY libraryChanged)
    Q_PROPERTY(QVariantList videoItems READ videoItems NOTIFY libraryChanged)
    Q_PROPERTY(QVariantList musicTracks READ musicTracks NOTIFY libraryChanged)
    Q_PROPERTY(QVariantList likedSongs READ likedSongs NOTIFY libraryChanged)
    Q_PROPERTY(int likedCount READ likedCount NOTIFY libraryChanged)
    Q_PROPERTY(QVariantList musicAlbums READ musicAlbums NOTIFY libraryChanged)
    Q_PROPERTY(QVariantList musicArtists READ musicArtists NOTIFY libraryChanged)
    Q_PROPERTY(int statsRevision READ statsRevision NOTIFY statsRevisionChanged)
    Q_PROPERTY(QVariantList savedPlaylists READ savedPlaylists NOTIFY playlistsChanged)
    Q_PROPERTY(QVariantList userPlaylists READ userPlaylists NOTIFY playlistsChanged)
    Q_PROPERTY(int likedSongsPlaylistId READ likedSongsPlaylistId CONSTANT)
    Q_PROPERTY(QVariantList networkHistory READ networkHistory NOTIFY networkHistoryChanged)
    Q_PROPERTY(QVariantList libraryFolders READ libraryFolders NOTIFY foldersChanged)

    Q_PROPERTY(QColor palettePrimary READ palettePrimary NOTIFY albumPaletteChanged)
    Q_PROPERTY(QColor paletteSecondary READ paletteSecondary NOTIFY albumPaletteChanged)
    Q_PROPERTY(QColor paletteDeep READ paletteDeep NOTIFY albumPaletteChanged)
    Q_PROPERTY(QColor paletteAccent READ paletteAccent NOTIFY albumPaletteChanged)
    Q_PROPERTY(QColor paletteWave2 READ paletteWave2 NOTIFY albumPaletteChanged)
    Q_PROPERTY(QColor paletteWave3 READ paletteWave3 NOTIFY albumPaletteChanged)

public:
    static constexpr int kLikedSongsPlaylistId = -100;

    explicit MediaLibrary(QObject *parent = nullptr);
    ~MediaLibrary() override;

    bool scanning() const { return m_scanning.load(); }
    QString searchQuery() const { return m_searchQuery; }
    void setSearchQuery(const QString &q);

    QString videoSort() const { return m_videoSort; }
    void setVideoSort(const QString &sort);
    bool videoSortAsc() const { return m_videoSortAsc; }
    void setVideoSortAsc(bool asc);
    Q_INVOKABLE void toggleVideoSort(const QString &column);

    QString musicSort() const { return m_musicSort; }
    void setMusicSort(const QString &sort);
    bool musicSortAsc() const { return m_musicSortAsc; }
    void setMusicSortAsc(bool asc);
    Q_INVOKABLE void toggleMusicSort(const QString &column);
    void restoreSortPreferences(const QString &videoSort, bool videoAsc,
                                const QString &musicSort, bool musicAsc);

    QVariantList continueWatching() const { return m_continueWatching; }
    QVariantList recentItems() const { return m_recentItems; }
    QVariantList videoFolders() const { return m_videoFolders; }
    QVariantList videoItems() const { return m_videoItems; }
    QVariantList musicTracks() const { return m_musicTracks; }
    QVariantList likedSongs() const { return m_likedSongs; }
    int likedCount() const { return m_likedSongs.size(); }
    QVariantList musicAlbums() const { return m_musicAlbums; }
    QVariantList musicArtists() const { return m_musicArtists; }
    int statsRevision() const { return m_statsRevision; }
    QVariantList savedPlaylists() const { return m_savedPlaylists; }
    QVariantList userPlaylists() const { return m_userPlaylists; }
    int likedSongsPlaylistId() const { return kLikedSongsPlaylistId; }
    QVariantList networkHistory() const { return m_networkHistory; }
    QVariantList libraryFolders() const { return m_libraryFolders; }

    QColor palettePrimary() const { return m_palettePrimary; }
    QColor paletteSecondary() const { return m_paletteSecondary; }
    QColor paletteDeep() const { return m_paletteDeep; }
    QColor paletteAccent() const { return m_paletteAccent; }
    QColor paletteWave2() const { return m_paletteWave2; }
    QColor paletteWave3() const { return m_paletteWave3; }

    Q_INVOKABLE void addFolder(const QString &path, const QString &kind);
    Q_INVOKABLE void removeFolder(const QString &path);
    Q_INVOKABLE void rescan();

    Q_INVOKABLE void recordProgress(const QString &path, const QString &title,
                                    double position, double duration, bool isVideo);
    Q_INVOKABLE void saveProgressCheckpointAsync(const QString &path, const QString &title,
                                                 double position, double duration, bool isVideo,
                                                 const QVariantMap &state);
    Q_INVOKABLE void refreshLibraryModelsIfDirty();
    Q_INVOKABLE void incrementPlayCount(const QString &path);
    Q_INVOKABLE bool toggleLike(const QString &path);
    Q_INVOKABLE bool isLiked(const QString &path) const;
    Q_INVOKABLE int playCountFor(const QString &path) const;
    Q_INVOKABLE void savePlaybackState(const QString &path, const QVariantMap &state);
    Q_INVOKABLE QVariantMap playbackStateFor(const QString &path) const;
    Q_INVOKABLE void saveSessionQueue(const QStringList &paths, int currentIndex, bool shuffled, const QString &loopMode);
    Q_INVOKABLE QVariantMap savedSessionQueue() const;
    Q_INVOKABLE double savedPositionFor(const QString &path) const;
    Q_INVOKABLE void removeFromRecent(const QString &path);
    Q_INVOKABLE void resetProgress(const QString &path);
    Q_INVOKABLE QVariantMap deleteMediaFile(const QString &path, bool permanent = false);
    Q_INVOKABLE void revealInFileManager(const QString &path) const;
    Q_INVOKABLE void copyTextToClipboard(const QString &text) const;
    Q_INVOKABLE void clearHistory();

    Q_INVOKABLE void recordNetworkStream(const QString &url, const QString &title = QString());
    Q_INVOKABLE void removeNetworkStream(const QString &url);

    Q_INVOKABLE int createPlaylist(const QString &name);
    Q_INVOKABLE void deletePlaylist(int playlistId);
    Q_INVOKABLE void addToPlaylist(int playlistId, const QString &path, const QString &title);
    Q_INVOKABLE void removeFromPlaylist(int entryId);
    Q_INVOKABLE QVariantList getPlaylistEntries(int playlistId) const;
    Q_INVOKABLE int importM3uPlaylist(const QString &filePath);

    Q_INVOKABLE QVariantList getVideosInFolder(const QString &dirPath) const;
    Q_INVOKABLE QVariantList getTracksForAlbum(const QString &album) const;
    Q_INVOKABLE QVariantList getTracksForArtist(const QString &artist) const;
    Q_INVOKABLE QStringList allMusicPaths() const;
    Q_INVOKABLE QVariantMap mediaInfoFor(const QString &path) const;
    Q_INVOKABLE QVariantMap quickFileProperties(const QString &path) const;
    Q_INVOKABLE void requestFullProperties(const QString &path);
    Q_INVOKABLE void saveFileProperties(const QString &path, const QVariantMap &edits);
    Q_INVOKABLE QVariantList quickSearch(const QString &query, int limit = 24) const;
    Q_INVOKABLE void updateAlbumPalette(const QString &path);

    Q_INVOKABLE static QString thumbUrl(const QString &path);
    Q_INVOKABLE static QString previewUrl(const QString &path, int seconds);
    Q_INVOKABLE static bool isVideoFile(const QString &path);
    Q_INVOKABLE static bool isAudioFile(const QString &path);

signals:
    void scanningChanged();
    void searchQueryChanged();
    void libraryChanged();
    void sortChanged();
    void playlistsChanged();
    void networkHistoryChanged();
    void foldersChanged();
    void albumPaletteChanged();
    void statsRevisionChanged();
    void fullPropertiesReady(const QString &path, const QVariantMap &properties);
    void filePropertiesSaved(const QVariantMap &result);

private:
    bool initDatabase();
    void seedDefaultFolders();
    void reloadAllModels();
    void reloadFoldersModel();
    void reloadPlaylistsModel();
    void reloadNetworkModel();

    struct ProbeResult {
        QString path;
        QString title;
        QString artist;
        QString album;
        QString genre;
        double duration = 0.0;
        int width = 0;
        int height = 0;
    };
    static ProbeResult probeFileMetadata(const QString &path);
    static QString cleanTitleFromFilename(const QString &fileName);

    QString m_dbPath;
    QSqlDatabase m_db;
    std::shared_ptr<std::atomic<bool>> m_alive;
    std::shared_ptr<std::atomic<uint64_t>> m_persistSeq;
    std::shared_ptr<QMutex> m_writeMutex;
    bool m_modelsDirty = false;
    std::atomic<bool> m_scanning{false};
    std::atomic<bool> m_cancelScan{false};

    QString m_searchQuery;
    QString m_videoSort = QStringLiteral("title");
    bool m_videoSortAsc = true;
    QString m_musicSort = QStringLiteral("title");
    bool m_musicSortAsc = true;

    QVariantList m_continueWatching;
    QVariantList m_recentItems;
    QVariantList m_videoFolders;
    QVariantList m_videoItems;
    QVariantList m_musicTracks;
    QVariantList m_likedSongs;
    QVariantList m_musicAlbums;
    QVariantList m_musicArtists;
    int m_statsRevision = 0;
    QVariantList m_savedPlaylists;
    QVariantList m_userPlaylists;
    struct AdaptivePalette {
        QColor primary{QStringLiteral("#252230")};
        QColor secondary{QStringLiteral("#3B2C42")};
        QColor deep{QStringLiteral("#101116")};
        QColor accent{QStringLiteral("#E5383B")};
        QColor wave2{QStringLiteral("#6C7CFF")};
        QColor wave3{QStringLiteral("#F08CFF")};
    };
    static AdaptivePalette extractAdaptivePalette(const QImage &src);

    QVariantList m_networkHistory;
    QVariantList m_libraryFolders;
    QHash<QString, QVariantMap> m_mediaIndex;
    QHash<QString, AdaptivePalette> m_paletteCache;

    QColor m_palettePrimary{QStringLiteral("#252230")};
    QColor m_paletteSecondary{QStringLiteral("#3B2C42")};
    QColor m_paletteDeep{QStringLiteral("#101116")};
    QColor m_paletteAccent{QStringLiteral("#E5383B")};
    QColor m_paletteWave2{QStringLiteral("#6C7CFF")};
    QColor m_paletteWave3{QStringLiteral("#F08CFF")};
    std::atomic<uint64_t> m_paletteSeq{0};
    QString m_lastPalettePath;
};

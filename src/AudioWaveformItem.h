#pragma once

#include <QColor>
#include <QElapsedTimer>
#include <QHash>
#include <QMutex>
#include <QQuickPaintedItem>
#include <QString>
#include <QTimer>
#include <QVector>
#include <QtQml/qqmlregistration.h>
#include <atomic>
#include <cstdint>
#include <memory>

class AudioWaveformItem : public QQuickPaintedItem {
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(QString mediaPath READ mediaPath WRITE setMediaPath NOTIFY mediaPathChanged)
    Q_PROPERTY(double position READ position WRITE setPosition NOTIFY positionChanged)
    Q_PROPERTY(double duration READ duration WRITE setDuration NOTIFY durationChanged)
    Q_PROPERTY(qreal progress READ progress WRITE setProgress NOTIFY progressChanged)
    Q_PROPERTY(bool playing READ playing WRITE setPlaying NOTIFY playingChanged)
    Q_PROPERTY(QColor color1 READ color1 WRITE setColor1 NOTIFY colorsChanged)
    Q_PROPERTY(QColor color2 READ color2 WRITE setColor2 NOTIFY colorsChanged)
    Q_PROPERTY(QColor color3 READ color3 WRITE setColor3 NOTIFY colorsChanged)
    Q_PROPERTY(qreal baselineY READ baselineY WRITE setBaselineY NOTIFY layoutChanged)
    Q_PROPERTY(qreal maxWaveHeight READ maxWaveHeight WRITE setMaxWaveHeight NOTIFY layoutChanged)
    Q_PROPERTY(qreal liveEnergy READ liveEnergy NOTIFY liveEnergyChanged)

public:
    explicit AudioWaveformItem(QQuickItem *parent = nullptr);
    ~AudioWaveformItem() override;

    QString mediaPath() const { return m_mediaPath; }
    void setMediaPath(const QString &path);

    double position() const { return m_position; }
    void setPosition(double pos);

    double duration() const { return m_duration; }
    void setDuration(double dur);

    qreal progress() const { return m_progress; }
    void setProgress(qreal p);

    bool playing() const { return m_playing; }
    void setPlaying(bool playing);

    QColor color1() const { return m_color1; }
    void setColor1(const QColor &c);

    QColor color2() const { return m_color2; }
    void setColor2(const QColor &c);

    QColor color3() const { return m_color3; }
    void setColor3(const QColor &c);

    qreal baselineY() const { return m_baselineY; }
    void setBaselineY(qreal y);

    qreal maxWaveHeight() const { return m_maxWaveHeight; }
    void setMaxWaveHeight(qreal h);

    qreal liveEnergy() const { return m_liveEnergy; }

    void paint(QPainter *painter) override;

signals:
    void mediaPathChanged();
    void positionChanged();
    void durationChanged();
    void progressChanged();
    void playingChanged();
    void colorsChanged();
    void layoutChanged();
    void liveEnergyChanged();

protected:
    void itemChange(ItemChange change, const ItemChangeData &value) override;

private slots:
    void onFrameTick();

private:
    struct EnergyFrame {
        float bass = 0.0f;
        float mid = 0.0f;
        float high = 0.0f;
    };

    void updateTimerState();
    void startAnalysisForPath(const QString &path);
    void sampleAudioBands(double posSec, float &bass, float &mid, float &high) const;

    static QVector<EnergyFrame> analyzeTrackEnergy(const QString &filePath,
                                                   const std::shared_ptr<std::atomic<bool>> &alive,
                                                   std::atomic<uint64_t> *seqPtr,
                                                   uint64_t mySeq);

    QString m_mediaPath;
    double m_position = 0.0;
    double m_duration = 0.0;
    qreal m_progress = 0.0;
    bool m_playing = false;

    QColor m_color1{QStringLiteral("#E5383B")};
    QColor m_color2{QStringLiteral("#6C7CFF")};
    QColor m_color3{QStringLiteral("#F08CFF")};
    qreal m_baselineY = 33.0;
    qreal m_maxWaveHeight = 30.0;

    QTimer m_frameTimer;
    QElapsedTimer m_clock;
    double m_phaseTime = 0.0;

    float m_playGain = 0.0f;
    float m_smoothBass = 0.25f;
    float m_smoothMid = 0.25f;
    float m_smoothHigh = 0.20f;
    qreal m_liveEnergy = 0.0;

    mutable QMutex m_energyMutex;
    QVector<EnergyFrame> m_currentEnergy;
    bool m_hasEnergy = false;
    QHash<QString, QVector<EnergyFrame>> m_energyCache;
    std::atomic<uint64_t> m_decodeSeq{0};
    std::shared_ptr<std::atomic<bool>> m_alive;
};

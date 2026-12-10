#pragma once

#include <QQuickImageProvider>
#include <memory>

class QNetworkAccessManager;
class CoverStore;

class CoverCache final : public QQuickAsyncImageProvider {
public:
    explicit CoverCache(const QString &directory, QNetworkAccessManager *network = nullptr);
    ~CoverCache() override;
    void prune(int days);

    QQuickImageResponse *requestImageResponse(const QString &id, const QSize &requestedSize) override;

private:
    std::unique_ptr<CoverStore> store_;
};

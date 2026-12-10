#pragma once

#include <QByteArray>
#include <QDate>
#include <QJsonObject>
#include <QString>
#include <QVariantList>
#include <QVariantMap>

QVariantList decodeDiscoveryCards(const QByteArray &data, bool calendar);
QVariantMap discoveryMetadata(const QJsonObject &subject);
QVariantMap normalizedDiscoveryFilters(const QVariantMap &filters);
QVariantList arrangeDiscovery(QVariantList cards, const QString &mode, const QString &sort,
                              const QVariantMap &filters, QString *filterError,
                              QDate today = QDate::currentDate());
bool usesDiscoveryMetadata(const QVariantMap &filters);

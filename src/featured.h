#pragma once

#include <QByteArray>
#include <QVariantList>
#include <QVariantMap>

QVariantList parseFeaturedAnime(const QByteArray &html);
QVariantMap localizeFeaturedCard(QVariantMap card, const QVariantMap &metadata);

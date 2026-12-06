# Mimi als Container: Programm, LibreOffice (The Document Foundation), veraPDF und Schriften.
#
#   docker compose up -d
#   docker compose run --rm mimi mimi benutzer-anlegen chef --admin
#
# Siehe INSTALL.md, Abschnitt „Docker“.

# ---- Programm bauen ----
FROM rust:1-trixie AS build
WORKDIR /src
COPY Cargo.toml Cargo.lock ./
COPY src ./src
COPY static ./static
RUN cargo build --release --locked && strip target/release/mimi

# ---- veraPDF installieren (braucht nur zum Installieren ein JDK) ----
FROM ubuntu:26.04 AS verapdf
# Feste Version aus dem Release-Verzeichnis von veraPDF, dort bleiben alle Versionen liegen.
# Neue Version: VERAPDF_VERSION und VERAPDF_SHA256 anpassen (sha256sum der ZIP-Datei).
ARG VERAPDF_VERSION=1.30.4
ARG VERAPDF_SHA256=04415ef3f149526a3048b9889723e81320ddf013bd891bcc7f0f297f3eadcc23
RUN apt-get update \
 && apt-get install -y --no-install-recommends default-jre-headless curl unzip ca-certificates \
 && rm -rf /var/lib/apt/lists/*
COPY deploy/verapdf-auto-install.xml /tmp/verapdf-auto-install.xml
RUN cd /tmp \
 && series="${VERAPDF_VERSION%.*}" \
 && curl -fsSLo verapdf.zip "https://software.verapdf.org/releases/${series}/verapdf-greenfield-${VERAPDF_VERSION}-installer.zip" \
 && echo "${VERAPDF_SHA256}  verapdf.zip" | sha256sum -c - \
 && unzip -q verapdf.zip \
 && java -jar /tmp/verapdf-greenfield-${VERAPDF_VERSION}/verapdf-izpack-installer-${VERAPDF_VERSION}.jar /tmp/verapdf-auto-install.xml \
 && /opt/verapdf/verapdf --version

# ---- Laufzeit ----
FROM ubuntu:26.04

# Das LibreOffice 26.2 aus Ubuntu lässt beim PDF-Export die Links der Verzeichnisse weg,
# deshalb kommt LibreOffice von The Document Foundation nach /opt (siehe INSTALL.md).
# Das Ubuntu-Paket liefert die Abhängigkeiten.
# Geladen wird aus dem Archiv der Document Foundation: Dort bleibt jede Version dauerhaft liegen,
# unter „stable/“ dagegen nur die jeweils aktuellen. Die Prüfsumme stellt sicher, dass immer
# genau diese Datei verwendet wird.
# Neue Version: LO_VERSION (vierstellig, siehe downloadarchive.documentfoundation.org/libreoffice/old/),
# LO_SERIES und LO_SHA256 (steht in der .mirrorlist-Seite zur Datei) anpassen.
ARG LO_VERSION=26.8.3.1
ARG LO_SERIES=26.8
ARG LO_SHA256=e7cd3538e85818ff9dd9bb65386769fde927011242aace5a144989f4000dcabf

RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      libreoffice-writer-nogui default-jre-headless curl ca-certificates tini \
      fonts-crosextra-carlito fonts-crosextra-caladea \
      fonts-liberation fonts-liberation2 fonts-dejavu fonts-opensymbol \
      libxinerama1 libcups2t64 libsm6 libice6 libx11-xcb1 libxrandr2 \
 && cd /tmp \
 && curl -fsSLo lo.tar.gz "https://downloadarchive.documentfoundation.org/libreoffice/old/${LO_VERSION}/deb/x86_64/LibreOffice_${LO_VERSION}_Linux_x86-64_deb.tar.gz" \
 && echo "${LO_SHA256}  lo.tar.gz" | sha256sum -c - \
 && tar xzf lo.tar.gz \
 && apt-get install -y --no-install-recommends ./LibreOffice_*_deb/DEBS/*.deb \
 && /opt/libreoffice${LO_SERIES}/program/soffice --version \
 && rm -rf /tmp/lo.tar.gz /tmp/LibreOffice_* /var/lib/apt/lists/*

COPY --from=verapdf /opt/verapdf /opt/verapdf
COPY --from=build /src/target/release/mimi /usr/local/bin/mimi

RUN useradd --system --home-dir /var/lib/mimi --create-home --shell /usr/sbin/nologin mimi \
 && install -d -o mimi -g mimi -m 700 /var/lib/mimi/data

ENV HOME=/var/lib/mimi \
    ADDR=0.0.0.0:8080 \
    USERS_FILE=/var/lib/mimi/users.txt \
    DATA_DIR=/var/lib/mimi/data \
    VERAPDF=/opt/verapdf/verapdf \
    SOFFICE=/opt/libreoffice${LO_SERIES}/program/soffice

USER mimi
WORKDIR /var/lib/mimi
VOLUME /var/lib/mimi
EXPOSE 8080

# tini beendet übrig gebliebene LibreOffice-Prozesse sauber
ENTRYPOINT ["/usr/bin/tini", "--"]
CMD ["mimi"]

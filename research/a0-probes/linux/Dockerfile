# A0 probe image (linux-x64): Xvfb + openbox + xdotool + ImageMagick + Electron's runtime libraries.
FROM ubuntu:24.04
ENV DEBIAN_FRONTEND=noninteractive LANG=C.UTF-8 LC_ALL=C.UTF-8
RUN apt-get update && apt-get install -y --no-install-recommends \
      ca-certificates xvfb xauth x11-utils openbox xdotool dbus dbus-x11 imagemagick procps \
      libnss3 libatk1.0-0t64 libatk-bridge2.0-0t64 libcups2t64 libdrm2 libgbm1 \
      libgtk-3-0t64 libasound2t64 libxss1 libxtst6 libxkbcommon0 libx11-xcb1 \
      libxcomposite1 libxdamage1 libxrandr2 libxfixes3 libpango-1.0-0 libcairo2 \
      libglib2.0-0t64 libsecret-1-0 libnotify4 fonts-liberation fonts-dejavu-core \
    && rm -rf /var/lib/apt/lists/* && mkdir -p /tmp/home && chmod -R a+rwX /tmp/home

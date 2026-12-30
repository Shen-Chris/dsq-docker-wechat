# 基础镜像：LinuxServer Selkies + Debian Trixie + XFCE4
FROM ghcr.io/linuxserver/webtop:debian-xfce

ARG WECHAT_URL="https://dldir1v6.qq.com/weixin/Universal/Linux/WeChatLinux_x86_64.deb"
ARG RIME_ICE_URL="https://github.com/iDvel/rime-ice/archive/refs/heads/main.zip"
ARG USE_CN_MIRROR="false"

# ----------------------------------
LABEL org.opencontainers.image.description="dsq-docker-wechat v1.3 版本更新\n\
- 迁移至 LinuxServer Selkies + XFCE4（浏览器/Nginx HTTPS 原生双向音频与麦克风、UTF-8 中文与图片剪贴板）\n\
- 预装并预编译雾凇拼音（Fcitx5 + Rime-ice），启动即用\n\
- 采用 PUID/PGID 与 s6 启动权限修复，兼容 /config 及子目录直接挂载\n\
有问题请提交 issue: https://github.com/Shen-Chris/dsq-docker-wechat"
# ----------------------------------

ENV TITLE="dsq-docker-wechat" \
    PIXELFLUX_WAYLAND="false" \
    LC_ALL="zh_CN.UTF-8" \
    LANG="zh_CN.UTF-8" \
    LANGUAGE="zh_CN:zh" \
    TZ="Asia/Shanghai" \
    GTK_IM_MODULE="fcitx" \
    QT_IM_MODULE="fcitx" \
    QT_IM_MODULES="fcitx;ibus" \
    XMODIFIERS="@im=fcitx" \
    SDL_IM_MODULE="fcitx" \
    INPUT_METHOD="fcitx" \
    AUTO_START_WECHAT="true"

# 可选切换国内 Debian 镜像源
RUN if [ "${USE_CN_MIRROR}" = "true" ]; then \
      [ -f /etc/apt/sources.list ] && sed -i 's/deb.debian.org/mirrors.aliyun.com/g; s/security.debian.org/mirrors.aliyun.com/g' /etc/apt/sources.list; \
      [ -f /etc/apt/sources.list.d/debian.sources ] && sed -i 's/deb.debian.org/mirrors.aliyun.com/g; s/security.debian.org/mirrors.aliyun.com/g' /etc/apt/sources.list.d/debian.sources; \
    fi

# 安装中文字体、微信运行时依赖、Fcitx5 与 Rime 输入法
RUN apt-get update && \
    DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      # --- 基础工具 ---
      wget curl unzip ca-certificates \
      # --- 字体与中文环境 ---
      fonts-wqy-zenhei fonts-noto-cjk fonts-noto-color-emoji locales \
      # --- 微信运行时库 ---
      libatomic1 libxkbcommon-x11-0 libxcb-xkb1 libxcb-icccm4 \
      libxcb-image0 libxcb-render-util0 libxcb-keysyms1 \
      # --- Fcitx5 + Rime (雾凇拼音) ---
      im-config \
      fcitx5 fcitx5-rime fcitx5-chinese-addons fcitx5-material-color \
      fcitx5-frontend-gtk3 fcitx5-frontend-gtk4 \
      fcitx5-frontend-qt5 fcitx5-frontend-qt6 \
      fcitx5-config-qt librime-bin \
    && \
    # 生成中文 locale
    sed -i -e 's/# zh_CN.UTF-8 UTF-8/zh_CN.UTF-8 UTF-8/' /etc/locale.gen && \
    locale-gen && \
    # 写入系统级输入法环境变量
    printf '\nGTK_IM_MODULE=fcitx\nQT_IM_MODULE=fcitx\nQT_IM_MODULES=fcitx;ibus\nXMODIFIERS=@im=fcitx\nSDL_IM_MODULE=fcitx\nINPUT_METHOD=fcitx\n' >> /etc/environment && \
    # 清理缓存
    apt-get clean && rm -rf /var/lib/apt/lists/* /var/tmp/* /tmp/*

# 下载并安装官方 Linux x86_64 微信
RUN echo "Downloading WeChat from: ${WECHAT_URL}" && \
    wget -O /tmp/weixin.deb "${WECHAT_URL}" && \
    apt-get update && \
    DEBIAN_FRONTEND=noninteractive apt-get install -y /tmp/weixin.deb && \
    rm -f /tmp/weixin.deb && \
    # 为容器环境中的内嵌浏览器/小程序进程添加 --no-sandbox 包装脚本
    appex="$(find /opt -maxdepth 5 -type f -name WeChatAppEx 2>/dev/null | head -n 1)" && \
    if [ -n "${appex}" ]; then \
      echo "Wrapping WeChatAppEx at: ${appex}"; \
      mv "${appex}" "${appex}-real"; \
      printf '#!/bin/bash\nexec "%s-real" --no-sandbox "$@"\n' "${appex}" > "${appex}"; \
      chmod +x "${appex}"; \
    fi && \
    apt-get clean && rm -rf /var/lib/apt/lists/* /var/tmp/* /tmp/*

# 预装并预编译雾凇拼音 (rime-ice) 到 /defaults/rime-ice
RUN echo "Downloading rime-ice from: ${RIME_ICE_URL}" && \
    mkdir -p /defaults/rime-ice/build && \
    wget -qO /tmp/rime-ice.zip "${RIME_ICE_URL}" && \
    unzip -q /tmp/rime-ice.zip -d /tmp/rime-ice-extract && \
    cp -r /tmp/rime-ice-extract/rime-ice-main/. /defaults/rime-ice/ && \
    rm -rf /tmp/rime-ice.zip /tmp/rime-ice-extract && \
    rime_deployer --build /defaults/rime-ice /usr/share/rime-data /defaults/rime-ice/build && \
    test -n "$(ls -A /defaults/rime-ice/build)" && \
    echo "Rime-ice pre-compile finished. Built files:" && \
    ls -la /defaults/rime-ice/build | head -n 30

# 复制 LinuxServer overlay 配置与启动脚本
COPY root/ /
RUN chmod +x \
      /defaults/startwm.sh \
      /usr/local/bin/wechat-launch \
      /etc/s6-overlay/s6-rc.d/init-wechat-perms/run

# 3000: HTTP (供 Nginx 反向代理), 3001: HTTPS (自签名直连)
EXPOSE 3000 3001

VOLUME /config
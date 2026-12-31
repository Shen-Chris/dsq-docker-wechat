# 基础镜像：LinuxServer Selkies + Debian Trixie + XFCE4
FROM ghcr.io/linuxserver/webtop:debian-xfce

SHELL ["/bin/bash", "-o", "pipefail", "-c"]

ARG WECHAT_URL="https://dldir1v6.qq.com/weixin/Universal/Linux/WeChatLinux_x86_64.deb"
# 锁定 rime-ice 具体 commit，避免浮动 main 分支引入 Lua 脚本供应链风险
ARG RIME_ICE_REF="1b6b7d8f02889df9a7fb17e6597bcb4b3835c8f9"
ARG RIME_ICE_URL="https://github.com/iDvel/rime-ice/archive/${RIME_ICE_REF}.zip"
ARG USE_CN_MIRROR="false"

# ----------------------------------
LABEL org.opencontainers.image.description="dsq-docker-wechat v1.3 版本更新\n\
- 迁移至 LinuxServer Selkies + XFCE4（默认开启双向音频与按需麦克风、UTF-8 中文与图片剪贴板）\n\
- 默认顶部悬浮工具栏与控制台一键屏幕适配预设按钮（PC 自适应 / 手机Pad 宽屏 / 小屏微信预览 / 大屏幕，支持 DISPLAY_PRESETS 自定义）\n\
- 优化默认光标尺寸与安全 DPI 范围，支持 DISPLAY_PRESET=pad 大图标大顶栏外观预设\n\
- 预装并预编译雾凇拼音（Fcitx5 + Rime-ice，锁定 commit 避免供应链漂移），启动即用\n\
- 支持可选 D-Bus 微信通知转发（浏览器弹窗与标签页闪烁默认开启，支持 Bark / Webhook 外部推送）\n\
- 默认启用严格同源 WebSocket 校验、关闭远程命令通道，并修复 SELKIES_BASIC_AUTH_PASSWORD_FILE 自动启用认证\n\
- 支持 SUDO_PASSWORD / SUDO_PASSWORD_FILE / SUDO_PASSWORD_HASH 自定义 sudo 密码与 DISABLE_SUDO 禁用\n\
- 采用 PUID/PGID 与防符号链接的 s6 启动权限修复，兼容 /config 及子目录直接挂载\n\
有问题请提交 issue: https://github.com/Shen-Chris/dsq-docker-wechat"
# ----------------------------------

ENV TITLE="dsq-docker-wechat" \
    PIXELFLUX_WAYLAND="false" \
    SELKIES_ALLOWED_ORIGINS="" \
    SELKIES_COMMAND_ENABLED="false" \
    SELKIES_MICROPHONE_ENABLED="true" \
    SELKIES_MICROPHONE_ON_START="demand" \
    SELKIES_UI_LAYOUT="wish,default,edge" \
    SELKIES_CURSOR_SIZE="20" \
    SELKIES_USE_BROWSER_CURSORS="false" \
    SELKIES_SCALING_DPI="96,120,144" \
    NOTIFY_ENABLED="true" \
    NOTIFY_BROWSER="true" \
    NOTIFY_APPS="wechat,微信" \
    NOTIFY_HIDE_CONTENT="false" \
    NOTIFY_COOLDOWN="2" \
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

# 禁用无用的 deb-src 源；可选切换国内 Debian 镜像源；安装依赖与微信
RUN if [ -f /etc/apt/sources.list ]; then \
      sed -i 's/^deb-src /# deb-src /' /etc/apt/sources.list; \
    fi && \
    if [ "${USE_CN_MIRROR}" = "true" ]; then \
      [ -f /etc/apt/sources.list ] && sed -i 's/deb.debian.org/mirrors.aliyun.com/g; s/security.debian.org/mirrors.aliyun.com/g' /etc/apt/sources.list; \
      [ -f /etc/apt/sources.list.d/debian.sources ] && sed -i 's/deb.debian.org/mirrors.aliyun.com/g; s/security.debian.org/mirrors.aliyun.com/g' /etc/apt/sources.list.d/debian.sources; \
    fi && \
    apt-get update && \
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
    # 移除 im-launch 自启动，避免与 XFCE autostart 的 fcitx5 产生竞态
    rm -f /etc/xdg/autostart/im-launch.desktop && \
    # 下载并安装官方 Linux x86_64 微信（复用同一份 apt 索引）
    echo "Downloading WeChat from: ${WECHAT_URL}" && \
    wget -qO /tmp/weixin.deb "${WECHAT_URL}" && \
    DEBIAN_FRONTEND=noninteractive apt-get install -y /tmp/weixin.deb && \
    rm -f /tmp/weixin.deb && \
    # 为容器环境中的内嵌浏览器/小程序进程添加 --no-sandbox 包装脚本
    appex="$(find /opt -maxdepth 5 -type f -name WeChatAppEx 2>/dev/null | head -n 1 || true)" && \
    if [ -n "${appex}" ]; then \
      echo "Wrapping WeChatAppEx at: ${appex}"; \
      mv "${appex}" "${appex}-real"; \
      printf '#!/bin/bash\nexec "%s-real" --no-sandbox "$@"\n' "${appex}" > "${appex}"; \
      chmod +x "${appex}"; \
    fi && \
    # 统一系统菜单中的微信入口，使其同样经过 wechat-launch
    if [ -f /usr/share/applications/wechat.desktop ]; then \
      sed -i 's#^Exec=.*#Exec=/usr/local/bin/wechat-launch %U#' /usr/share/applications/wechat.desktop; \
    fi && \
    # 替换 Selkies 网页标题栏/标签页与 PWA 图标为微信图标
    if [ -f /usr/share/icons/hicolor/256x256/apps/wechat.png ]; then \
      cp /usr/share/icons/hicolor/256x256/apps/wechat.png /usr/share/selkies/www/icon.png; \
      if [ -d /usr/share/selkies/web ]; then \
        cp /usr/share/icons/hicolor/256x256/apps/wechat.png /usr/share/selkies/web/icon.png; \
        cp /usr/share/icons/hicolor/256x256/apps/wechat.png /usr/share/selkies/web/icon-512.png; \
      fi; \
    fi && \
    # 清理缓存
    apt-get clean && rm -rf /var/lib/apt/lists/* /var/tmp/* /tmp/*

# 预装并预编译雾凇拼音 (rime-ice) 到 /defaults/rime-ice（兼容任意 branch/tag/commit 压缩包）
RUN echo "Downloading rime-ice from: ${RIME_ICE_URL}" && \
    mkdir -p /defaults/rime-ice/build /tmp/rime-ice-extract && \
    wget -qO /tmp/rime-ice.zip "${RIME_ICE_URL}" && \
    unzip -q /tmp/rime-ice.zip -d /tmp/rime-ice-extract && \
    src_dir="$(find /tmp/rime-ice-extract -mindepth 1 -maxdepth 1 -type d | head -n 1)" && \
    test -n "${src_dir}" && \
    cp -r "${src_dir}/." /defaults/rime-ice/ && \
    rm -rf /tmp/rime-ice.zip /tmp/rime-ice-extract && \
    rime_deployer --build /defaults/rime-ice /usr/share/rime-data /defaults/rime-ice/build && \
    test -n "$(ls -A /defaults/rime-ice/build)" && \
    # 确保 build/* 时间戳严格晚于源文件并写入匹配版本的 user.yaml / installation.yaml，避免首次启动重复编译
    sleep 1 && \
    find /defaults/rime-ice/build -type f -exec touch {} + && \
    fcitx_rime_ver="$(dpkg-query -W -f='${Version}' fcitx5-rime | cut -d- -f1)" && \
    librime_ver="$(dpkg-query -W -f='${Version}' librime-bin | cut -d+ -f1 | cut -d- -f1)" && \
    build_ts="$(date +%s)" && \
    printf 'var:\n  last_build_time: %s\n' "${build_ts}" > /defaults/rime-ice/user.yaml && \
    printf 'distribution_code_name: "fcitx-rime"\ndistribution_name: Rime\ndistribution_version: %s\ninstall_time: "%s"\ninstallation_id: "dsq-docker-wechat-default"\nrime_version: %s\n' \
      "${fcitx_rime_ver}" "$(date -u '+%a %b %e %H:%M:%S %Y')" "${librime_ver}" > /defaults/rime-ice/installation.yaml && \
    chmod -R a+rX /defaults/rime-ice && \
    echo "Rime-ice pre-compile finished (fcitx5-rime=${fcitx_rime_ver}, librime=${librime_ver}). Built files:" && \
    ls -la /defaults/rime-ice/build | head -n 30

# 通知桥接附加被动检测信号（置于 COPY 前以复用上层构建缓存）
ENV NOTIFY_AUDIO_TRIGGER="true" \
    NOTIFY_TRAY_FLASH="true"

# 复制 LinuxServer overlay 配置与启动脚本
COPY root/ /
RUN chmod +x \
      /defaults/startwm.sh \
      /usr/local/bin/wechat-launch \
      /usr/local/bin/dsq-notify-bridge \
      /etc/s6-overlay/s6-rc.d/init-wechat-perms/run && \
    if [ -f /usr/share/selkies/web/dsq-presets.js ]; then \
      chmod a+r /usr/share/selkies/web/dsq-presets.js; \
    fi && \
    if [ -f /usr/share/selkies/web/dsq-notify.js ]; then \
      chmod a+r /usr/share/selkies/web/dsq-notify.js; \
    fi && \
    if [ -f /usr/share/selkies/web/index.html ] && ! grep -q "dsq-presets.js" /usr/share/selkies/web/index.html; then \
      sed -i 's#</body>#<script defer src="./dsq-presets.js"></script></body>#' /usr/share/selkies/web/index.html; \
    fi && \
    if [ -f /usr/share/selkies/web/index.html ] && ! grep -q "dsq-notify.js" /usr/share/selkies/web/index.html; then \
      sed -i 's#</body>#<script defer src="./dsq-notify.js"></script></body>#' /usr/share/selkies/web/index.html; \
    fi

# 3000: HTTP (供 Nginx 反向代理), 3001: HTTPS (自签名直连)
EXPOSE 3000 3001

VOLUME /config
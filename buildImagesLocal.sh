#!/bin/sh
set -e

IMAGE_NAME="${IMAGE_NAME:-dsq-docker-wechat}"
IMAGE_TAG="${IMAGE_TAG:-v1.3}"
USE_CN_MIRROR="${USE_CN_MIRROR:-false}"

# 微信安装包下载地址（rime-ice 默认使用 Dockerfile 锁定的 commit，如需覆盖请显式设置 RIME_ICE_URL）
WECHAT_DOWNLOAD_URL="${WECHAT_URL:-https://dldir1v6.qq.com/weixin/Universal/Linux/WeChatLinux_x86_64.deb}"

echo "================================================="
echo "Starting Docker build for ${IMAGE_NAME}:${IMAGE_TAG}"
echo "USE_CN_MIRROR=${USE_CN_MIRROR}"
echo "================================================="

set -- \
  -t "${IMAGE_NAME}:${IMAGE_TAG}" \
  --build-arg "WECHAT_URL=${WECHAT_DOWNLOAD_URL}" \
  --build-arg "USE_CN_MIRROR=${USE_CN_MIRROR}"

if [ -n "${RIME_ICE_URL:-}" ]; then
  set -- "$@" --build-arg "RIME_ICE_URL=${RIME_ICE_URL}"
fi

docker build "$@" .

echo "================================================="
echo "Build complete. Image: ${IMAGE_NAME}:${IMAGE_TAG}"
echo "================================================="

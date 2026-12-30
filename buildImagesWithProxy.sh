#!/bin/sh
set -e

IMAGE_NAME="${IMAGE_NAME:-dsq-docker-wechat}"
IMAGE_TAG="${IMAGE_TAG:-v1.3}"
PROXY_URL="${PROXY_URL:-http://192.168.1.254:7890}"
USE_CN_MIRROR="${USE_CN_MIRROR:-true}"

WECHAT_DOWNLOAD_URL="${WECHAT_URL:-https://dldir1v6.qq.com/weixin/Universal/Linux/WeChatLinux_x86_64.deb}"
RIME_ICE_DOWNLOAD_URL="${RIME_ICE_URL:-https://github.com/iDvel/rime-ice/archive/refs/heads/main.zip}"

echo "================================================="
echo "Starting Docker build for ${IMAGE_NAME}:${IMAGE_TAG} via proxy ${PROXY_URL}"
echo "================================================="

docker build \
  -t "${IMAGE_NAME}:${IMAGE_TAG}" \
  --build-arg "HTTP_PROXY=${PROXY_URL}" \
  --build-arg "HTTPS_PROXY=${PROXY_URL}" \
  --build-arg "http_proxy=${PROXY_URL}" \
  --build-arg "https_proxy=${PROXY_URL}" \
  --build-arg "WECHAT_URL=${WECHAT_DOWNLOAD_URL}" \
  --build-arg "RIME_ICE_URL=${RIME_ICE_DOWNLOAD_URL}" \
  --build-arg "USE_CN_MIRROR=${USE_CN_MIRROR}" \
  .

echo "================================================="
echo "Build complete. Image: ${IMAGE_NAME}:${IMAGE_TAG}"
echo "================================================="

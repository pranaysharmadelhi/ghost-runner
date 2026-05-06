# Stage 1: Install production dependencies
FROM node:20-slim AS deps

WORKDIR /build
COPY package.json package-lock.json* ./
RUN npm ci --production --ignore-scripts 2>/dev/null || npm install --production --ignore-scripts

# Stage 2: Production image with Playwright Chromium
FROM node:20-slim

# Install Playwright system dependencies for Chromium only
RUN apt-get update && \
    apt-get install -y --no-install-recommends \
      libnss3 libatk1.0-0 libatk-bridge2.0-0 libcups2 libdrm2 \
      libxkbcommon0 libxcomposite1 libxdamage1 libxrandr2 libgbm1 \
      libpango-1.0-0 libcairo2 libasound2 libxshmfence1 \
      libx11-xcb1 libxcb1 fonts-liberation fonts-noto-color-emoji \
      ca-certificates && \
    rm -rf /var/lib/apt/lists/*

# Create non-root user
RUN groupadd -r worker && useradd -r -g worker -m -d /home/worker worker

# Create screenshot directory
RUN mkdir -p /screenshots && chown worker:worker /screenshots

WORKDIR /app

# Copy dependencies from build stage
COPY --from=deps /build/node_modules ./node_modules

# Copy application code
COPY worker.js ./
COPY lib/ ./lib/

# Install Playwright Chromium browser (as root, then fix perms)
RUN npx playwright install --with-deps chromium && \
    chown -R worker:worker /home/worker

# Switch to non-root user
USER worker

# Environment
ENV NODE_ENV=production \
    NODE_OPTIONS="--max-old-space-size=512" \
    PLAYWRIGHT_BROWSERS_PATH=/home/worker/.cache/ms-playwright \
    SCREENSHOT_DIR=/screenshots

ENTRYPOINT ["node", "worker.js"]

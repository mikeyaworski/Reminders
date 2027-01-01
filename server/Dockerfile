# Pinned by digest, so that the image can't change without notice.
FROM node:22.24.0-alpine@sha256:83d923b3c7447fd998cbada9d918d67f64efc7375a104f4ce681f0e8cd496400 AS base
WORKDIR /app
ENV NPM_CONFIG_UPDATE_NOTIFIER=false
COPY server/package.json server/package-lock.json server/.npmrc ./

# For type checks and tests
FROM base AS test
RUN npm ci
COPY server/tsconfig.json ./
COPY server/src src
COPY server/test test
USER node
CMD ["sh", "-c", "npm run check && npm test"]

FROM base AS server
RUN npm ci --omit=dev
COPY server/src src
# The brackets make this optional: without a web build there is no website.
COPY client/build/we[b] web/
# Only this container's own network; docker-compose decides what is reachable.
ENV NODE_ENV=production HOST=0.0.0.0 WEB_DIR=/app/web
USER node
CMD ["node", "src/index.ts"]

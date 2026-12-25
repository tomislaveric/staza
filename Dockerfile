FROM node:22-bookworm-slim AS build

WORKDIR /app

COPY package*.json ./
RUN npm ci

COPY tsconfig.json ./
COPY src ./src

RUN npm run build


FROM node:22-bookworm-slim

WORKDIR /app

ENV NODE_ENV=production \
    PORT=3000

COPY package*.json ./

RUN npm ci

COPY --from=build /app/dist ./dist

# Cache of the place imports; see ops/app/README.md.
VOLUME ["/data"]

EXPOSE 3000

CMD ["node", "dist/server.js"]

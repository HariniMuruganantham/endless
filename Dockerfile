FROM node:22-alpine AS deps
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci

FROM deps AS build
COPY . .
ENV NEXT_TELEMETRY_DISABLED=1
# no DATABASE_URL at build time, so the migration step skips itself
RUN npm run build

FROM node:22-alpine
WORKDIR /app
ENV NODE_ENV=production NEXT_TELEMETRY_DISABLED=1 HOSTNAME=0.0.0.0 PORT=3000
COPY --from=build /app/.next/standalone ./
COPY --from=build /app/.next/static ./.next/static
COPY --from=build /app/public ./public
# needed by the migration job
COPY --from=build /app/scripts/migrate.mjs ./scripts/
COPY --from=build /app/db ./db
COPY --from=deps /app/node_modules/@neondatabase ./node_modules/@neondatabase
USER 1000
EXPOSE 3000
CMD ["node", "server.js"]

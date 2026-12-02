FROM node:22-alpine AS deps
WORKDIR /app
COPY package.json yarn.lock ./
RUN yarn install --frozen-lockfile --non-interactive

FROM node:22-alpine AS builder
WORKDIR /app
COPY --from=deps /app/node_modules ./node_modules
COPY . .
# Route modules need these values while compiling. Production values are
# supplied by Compose at runtime and excluded from the build context.
RUN MONGODB_URI=mongodb://127.0.0.1:27017/build \
    OPENAI_API_KEY=build-only \
    NEXTAUTH_SECRET=build-only \
    yarn build

FROM node:22-alpine AS runner
WORKDIR /app
ENV NODE_ENV=production
ENV PORT=5179
ENV HOSTNAME=0.0.0.0
COPY --from=builder --chown=node:node /app/.next/standalone ./
COPY --from=builder --chown=node:node /app/.next/static ./.next/static
COPY --from=builder --chown=node:node /app/public ./public

USER node
EXPOSE 5179
CMD ["node", "server.js"]

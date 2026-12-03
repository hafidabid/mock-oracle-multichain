FROM node:22-bookworm-slim
WORKDIR /app
COPY package.json ./
RUN npm install --omit=dev --no-audit --no-fund
COPY backend ./backend
COPY contracts ./contracts
COPY seeds ./seeds
RUN mkdir -p /app/data && chown -R node:node /app
USER node
ENV HOST=0.0.0.0 DATABASE_PATH=/app/data/oracle.db PORT=3000
EXPOSE 3000
VOLUME ["/app/data"]
CMD ["npm","start"]

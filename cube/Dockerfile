FROM node:20-bookworm-slim

ENV NODE_ENV=production
WORKDIR /cube_conf

COPY package.json ./
RUN npm install --omit=dev

COPY . .

EXPOSE 4000

CMD ["npm", "start"]
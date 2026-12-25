FROM node:24-alpine
WORKDIR /manager
COPY commands.mjs manager.mjs seed.sql verify.sql ./
EXPOSE 9000
CMD ["node", "manager.mjs"]

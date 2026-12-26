FROM node:26-alpine
WORKDIR /manager/lab-manager
COPY lab-manager/checkpoints.ts lab-manager/checkout.sql lab-manager/commands.mjs lab-manager/evidence.mjs lab-manager/manager.mjs lab-manager/rehearse.mjs lab-manager/seed.sql lab-manager/verify.sql ./
COPY manual/postgres-image.sh ../manual/
COPY shared/rehearsals.ts ../shared/
COPY fieldwork/cluster.sh fieldwork/backup-stage.sh fieldwork/corruption.sh fieldwork/rollout.sh fieldwork/connections.sh fieldwork/monitoring.sh fieldwork/availability.sh fieldwork/upgrade.sh fieldwork/physical.sh fieldwork/logical.sh fieldwork/compare.sh ../fieldwork/
EXPOSE 9000
CMD ["node", "manager.mjs"]

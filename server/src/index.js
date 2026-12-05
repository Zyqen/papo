#!/usr/bin/env node
// Ponto de entrada do servidor Papo.
import os from 'node:os';
import { loadConfig } from './config.js';
import { createApp, makeLogger } from './app.js';

const log = makeLogger();
const cfg = loadConfig();
const app = createApp(cfg, { log });

function lanAddresses() {
  const out = [];
  for (const list of Object.values(os.networkInterfaces())) {
    for (const a of list ?? []) if (a.family === 'IPv4' && !a.internal) out.push(a.address);
  }
  return out;
}

app
  .listen()
  .then(() => {
    log.info(`💬 Servidor Papo rodando na porta ${cfg.port}`);
    log.info(`   Neste computador: http://localhost:${cfg.port}`);
    for (const ip of lanAddresses()) log.info(`   Na sua rede (Wi-Fi): http://${ip}:${cfg.port}`);
    log.info(`   Dados em: ${cfg.dataDir}`);
  })
  .catch((e) => {
    log.error('Não foi possível iniciar o servidor:', e.message);
    process.exit(1);
  });

const shutdown = async () => {
  log.info('Encerrando...');
  await app.close().catch(() => {});
  process.exit(0);
};
process.on('SIGINT', shutdown);
process.on('SIGTERM', shutdown);

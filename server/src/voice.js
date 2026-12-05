// Tokens de chamada do LiveKit (servidor de mídia que faz o áudio, o vídeo e a tela).
import { AccessToken } from 'livekit-server-sdk';

export async function createVoiceToken(cfg, { user, room }) {
  const at = new AccessToken(cfg.livekit.apiKey, cfg.livekit.apiSecret, {
    identity: user.id,
    name: user.display_name,
    metadata: JSON.stringify({ avatarUrl: user.avatar_url ?? null, accent: user.accent ?? 0, username: user.username }),
    ttl: '12h',
  });
  at.addGrant({
    roomJoin: true,
    room,
    canPublish: true,
    canSubscribe: true,
    canPublishData: true,
  });
  return at.toJwt();
}

/**
 * URL que o app deve usar para conectar no LiveKit. Sem URL pública configurada, é o
 * próprio endereço do servidor Papo (que repassa a sinalização /rtc para o LiveKit).
 * origin = { proto: 'http' | 'https', host: 'exemplo.com:8080' }
 */
export function publicLivekitUrl(cfg, origin) {
  if (cfg.livekit.publicUrl) return cfg.livekit.publicUrl;
  return `${origin.proto === 'https' ? 'wss' : 'ws'}://${origin.host}`;
}

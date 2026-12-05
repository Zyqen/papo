/// Servidor que já vem configurado no app: quem instala só cria a conta (ou entra) e pronto.
///
/// Para usar outro servidor por padrão, troque o endereço abaixo ou compile com
/// --dart-define=PAPO_SERVER=endereço (o build automático do GitHub usa a variável PAPO_SERVER).
const _envServer = String.fromEnvironment('PAPO_SERVER');
const defaultServerUrl = _envServer != '' ? _envServer : 'https://papo.yagop2709.workers.dev';

/// Versão deste app (igual à de pubspec.yaml; um teste confere).
const appVersion = '1.5.0';

/// Repositório do GitHub de onde o app baixa as versões novas (página de Releases).
/// Vazio = sem atualização automática.
const updateRepo = 'Zyqen/papo';

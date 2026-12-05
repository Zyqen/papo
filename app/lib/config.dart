/// Servidor que já vem configurado no app: quem instala só cria a conta (ou entra) e pronto.
///
/// Para usar outro servidor por padrão, troque o endereço abaixo ou compile com
/// --dart-define=PAPO_SERVER=endereço (o build automático do GitHub usa a variável PAPO_SERVER).
/// Mesmo assim, dá para escolher outro servidor no app em "Trocar servidor".
const _envServer = String.fromEnvironment('PAPO_SERVER');
const defaultServerUrl = _envServer != '' ? _envServer : 'https://papo.yagop2709.workers.dev';

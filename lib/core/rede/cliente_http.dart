import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Um cliente HTTP só para o app inteiro (docs/CARGA_DO_APP.md, item 2.1).
//
// O problema que isto resolve, medido em 16/12/2026 no log de acesso do
// servidor (só o user-agent do app, `Dart/3.13`, de 1 a 16 de dezembro):
// 133.586 pedidos para 5.944 aberturas, ou seja **22,5 pedidos por abertura**.
// Cada um deles abria a própria conexão, por dois motivos:
//
//  - 18 lugares criavam o próprio `ApiClient()`, e cada `ApiClient` criava o
//    próprio `http.Client()` — logo o próprio pool de conexões;
//  - 43 chamadas soltas usam as funções de topo do pacote (`http.get`,
//    `http.post`), e o `_withClient` do pacote cria um cliente por chamada e
//    o **fecha** no fim: uma conexão TCP+TLS por pedido, sem reuso nenhum.
//
// Isso é o que o APRENDIZADOS §59 mediu do outro lado: conexão aberta ocupa
// um dos 150 atendimentos do Apache, e o que derruba o servidor não é volume,
// é conexão demais presa.
//
// A correção não reescreve as 43 chamadas: o `main` passa a rodar o app
// dentro de `http.runWithClient`, e aí **todo** `http.Client()` do app — o do
// `ApiClient` e o que o `http.get` cria por baixo — vem desta fábrica e
// aponta para o mesmo `HttpClient`, que reusa a conexão.
//
// Por que um embrulho em vez de devolver o cliente direto: o `_withClient` do
// pacote chama `close()` ao terminar o pedido. Devolvendo a instância
// compartilhada, o primeiro `http.get` fecharia o cliente de todo mundo, e o
// pedido seguinte morreria com "Client is already closed". O
// [_ClienteDaZona] delega o `send` e ignora o `close`: só
// [ClienteHttpApp.fechar] encerra de verdade, e isso só os testes usam.
//
// Os números do servidor que mandam na configuração abaixo, medidos no
// httpd.conf em 16/12/2026: `KeepAliveTimeout 5`, `MaxKeepAliveRequests 100`,
// `Timeout 300`, `MaxRequestWorkers 150`, sem `mod_reqtimeout`.
// ─────────────────────────────────────────────────────────────────────────────

/// O `http.Client` compartilhado do app.
///
/// Nada aqui guarda sessão nem credencial: é só a camada de conexão. Quem
/// monta o pedido continua sendo o `ApiClient`.
class ClienteHttpApp {
  ClienteHttpApp._();

  static HttpClient? _io;
  static http.Client? _real;

  /// Quantas conexões ao mesmo tempo com o mesmo servidor.
  ///
  /// Sem limite (o padrão do `dart:io`), a rajada da abertura abre uma
  /// conexão por pedido. Com 6, os 22 pedidos de uma abertura cabem em até 6
  /// conexões, e cada uma aguenta 100 pedidos (`MaxKeepAliveRequests`), então
  /// nenhum pedido fica esperando conexão por muito tempo.
  static const conexoesPorHostPadrao = 6;

  /// Quanto tempo a conexão ociosa fica guardada para o próximo pedido.
  ///
  /// Tem de ser **menor que o `KeepAliveTimeout` do servidor** (5 s, medido):
  /// guardar por mais tempo que isso é guardar uma conexão que o outro lado
  /// já fechou, e o pedido seguinte falha ou gasta um ida e volta para
  /// descobrir. O padrão do `dart:io` é 15 s, três vezes o do servidor.
  static const ociosoPadrao = Duration(seconds: 4);

  /// Prazo só para abrir a conexão (o prazo da resposta é do `ApiClient`).
  static const conexaoPadrao = Duration(seconds: 10);

  /// A fábrica que vai para o `http.runWithClient`: devolve um embrulho novo
  /// (barato) a cada `http.Client()`, todos apontando para o mesmo pool.
  static http.Client novo() => _ClienteDaZona(_garantir());

  static http.Client _garantir() {
    final pronto = _real;
    if (pronto != null) return pronto;
    final io = HttpClient()
      ..maxConnectionsPerHost = conexoesPorHostPadrao
      ..idleTimeout = ociosoPadrao
      ..connectionTimeout = conexaoPadrao;
    _io = io;
    return _real = IOClient(io);
  }

  /// Ajusta o pool com o que o painel mandar (`rede.conexoes`,
  /// `rede.ocioso_s`), sem versão nova do app. Valor fora da faixa é
  /// ignorado: configuração errada no painel não pode travar o app.
  static void ajustar({int? conexoesPorHost, Duration? ocioso}) {
    _garantir();
    final io = _io;
    if (io == null) return;
    if (conexoesPorHost != null &&
        conexoesPorHost >= 2 &&
        conexoesPorHost <= 16) {
      io.maxConnectionsPerHost = conexoesPorHost;
    }
    if (ocioso != null &&
        ocioso >= const Duration(seconds: 1) &&
        ocioso <= const Duration(seconds: 60)) {
      io.idleTimeout = ocioso;
    }
  }

  /// Cabeçalho com que o `ApiClient` marca o POST que pode ser repetido sem
  /// risco (um pedido de leitura). Ele não chega a sair do aparelho: é lido e
  /// tirado antes do envio.
  static const cabecalhoRepetir = 'X-SouPM-Repetir';

  /// Quantas conexões o pool permite agora (para teste e para o log).
  static int? get conexoesPorHost => _io?.maxConnectionsPerHost;
  static Duration? get ocioso => _io?.idleTimeout;

  // ── Contagem de pedidos (só em debug) ──────────────────────────────────
  //
  // O instrumento que mede o alvo do plano ("menos de 8 pedidos por
  // abertura"): como toda chamada do app passa por aqui, inclusive as 43
  // soltas, basta contar na saída. Antes disso o único jeito era dividir o
  // log de acesso do servidor pelas aberturas no banco — que foi como se
  // mediu o antes, e que mistura o tráfego do app com o da sonda e dos
  // robôs. Fica fora do binário da loja: em release o contador não roda.

  static final Map<String, int> _contagem = {};

  /// Quantos pedidos por caminho desde a abertura (vazio em release).
  static Map<String, int> get contagem => Map.unmodifiable(_contagem);

  /// Quantos pedidos no total desde a abertura (zero em release).
  static int get pedidos => _contagem.values.fold(0, (a, b) => a + b);

  static void _contar(Uri url) {
    if (!kDebugMode) return;
    final caminho = url.path.split('/').last;
    _contagem[caminho.isEmpty ? url.host : caminho] =
        (_contagem[caminho.isEmpty ? url.host : caminho] ?? 0) + 1;
  }

  /// Imprime o resumo no console, do mais chamado para o menos.
  static void resumo([String titulo = 'pedidos desta abertura']) {
    if (!kDebugMode) return;
    final itens = _contagem.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    debugPrint('[REDE] $titulo: $pedidos '
        '(limite de ${conexoesPorHost ?? '?'} conexões)');
    for (final e in itens) {
      debugPrint('[REDE]   ${e.value.toString().padLeft(3)}  ${e.key}');
    }
  }

  static void zerarContagem() => _contagem.clear();

  /// Fecha de verdade. Só os testes chamam: em produção o cliente vive
  /// enquanto o app viver.
  static void fechar() {
    _real?.close();
    _real = null;
    _io = null;
    _contagem.clear();
  }
}

/// Embrulho que delega tudo ao cliente compartilhado e **ignora o `close`**.
///
/// É o que permite que as chamadas de topo do pacote (`http.get`, que fecha o
/// cliente que criou) convivam com um pool compartilhado. Também é aqui que
/// mora a repetição da conexão morta — e tem de ser aqui, porque metade do
/// app ainda chama `http.get`/`http.post` direto, sem passar pelo `ApiClient`
/// (25 arquivos, 43 chamadas), e foi exatamente numa dessas que a falha
/// apareceu em produção.
class _ClienteDaZona extends http.BaseClient {
  _ClienteDaZona(this._dono);

  final http.Client _dono;

  static const cabecalhoRepetir = ClienteHttpApp.cabecalhoRepetir;

  /// A conexão reusada que o servidor já tinha fechado quebra o pedido sem
  /// devolver um byte de resposta. É a corrida do keep-alive, e ela só existe
  /// porque agora a conexão é reusada: com uma conexão por pedido não havia o
  /// que reusar. Em produção apareceu assim, com o contracheque em branco:
  ///
  ///   ClientException: Connection closed before full header was received
  ///
  /// O `HttpClient` do Dart reabre sozinho quando percebe a conexão fechada
  /// antes de escrever (conferido em teste, com um servidor que fecha em
  /// 300 ms); o que sobra é a janela em que ele escreve no mesmo instante em
  /// que o outro lado fecha. Todo cliente HTTP maduro repete uma vez nesse
  /// caso — a resposta não começou, então o servidor não chegou a processar.
  static bool _conexaoMorreuAntesDaResposta(Object e) =>
      e is http.ClientException &&
      (e.message.contains('Connection closed before full header') ||
          e.message.contains('Connection reset by peer') ||
          e.message.contains('Connection closed while receiving data'));

  @override
  Future<http.StreamedResponse> send(http.BaseRequest pedido) async {
    ClienteHttpApp._contar(pedido.url);

    final marcado = pedido.headers.remove(cabecalhoRepetir) != null;
    // GET e HEAD não mudam nada no servidor, então repetir é sempre seguro.
    // Os demais só repetem com a marca de quem os montou: emitir uma certidão
    // ou mandar um feedback duas vezes é pior que falhar uma.
    final metodo = pedido.method.toUpperCase();
    final podeRepetir = (metodo == 'GET' || metodo == 'HEAD' || marcado) &&
        pedido is http.Request;

    try {
      return await _dono.send(pedido);
    } on http.ClientException catch (e) {
      if (!podeRepetir || !_conexaoMorreuAntesDaResposta(e)) rethrow;
    }
    // Segunda e última. O pedido é copiado porque um `http.Request` já
    // enviado não pode ser reenviado.
    ClienteHttpApp._contar(pedido.url);
    return _dono.send(_copia(pedido));
  }

  static http.Request _copia(http.Request r) => http.Request(r.method, r.url)
    ..headers.addAll(r.headers)
    ..bodyBytes = r.bodyBytes
    ..followRedirects = r.followRedirects
    ..maxRedirects = r.maxRedirects
    ..persistentConnection = r.persistentConnection;

  @override
  void close() {
    // De propósito: quem fecha é o ClienteHttpApp.
  }
}
